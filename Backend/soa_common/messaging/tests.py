import json
import time
import uuid
from datetime import date
from decimal import Decimal
from types import SimpleNamespace
from unittest import mock

import pika
from django.conf import settings
from django.core.management import call_command
from django.core.management.base import CommandError
from django.db import transaction
from django.test import SimpleTestCase, TestCase, TransactionTestCase, override_settings
from pika.exceptions import AMQPConnectionError, AMQPError, NackError

from soa_common.messaging import EventConsumer, publish
from soa_common.messaging.broker import connect
from soa_common.messaging.context import request_id_var
from soa_common.messaging.models import OutboxEvent, ProcessedEvent
from soa_common.messaging.outbox import build_envelope, relay_pending, run_relay


class FakeChannel:
    """Ghi lại các lệnh AMQP để kiểm tra mà không cần broker."""

    def __init__(self, publish_error=None):
        self.publish_error = publish_error
        self.published = []
        self.acked = []
        self.nacked = []

    def basic_publish(self, exchange, routing_key, body, properties=None, mandatory=False):
        if self.publish_error:
            raise self.publish_error
        self.published.append(
            SimpleNamespace(exchange=exchange, routing_key=routing_key, body=body, properties=properties)
        )

    def basic_ack(self, delivery_tag):
        self.acked.append(delivery_tag)

    def basic_nack(self, delivery_tag, requeue=True):
        self.nacked.append((delivery_tag, requeue))


class RecordingConsumer(EventConsumer):
    handlers = {'expense.created': 'on_expense_created'}

    def __init__(self, error=None):
        super().__init__()
        self.error = error
        self.seen = []

    def on_expense_created(self, event):
        self.seen.append((event['data'], request_id_var.get()))
        # Ghi dữ liệu trước khi lỗi để kiểm tra rollback
        publish('expense.confirmed', event['data'])
        if self.error:
            raise self.error


def deliver(consumer, body, headers=None, channel=None):
    channel = channel or FakeChannel()
    if isinstance(body, dict):
        body = json.dumps(body).encode()
    consumer.handle_message(
        channel, SimpleNamespace(delivery_tag=1), pika.BasicProperties(headers=headers), body
    )
    return channel


class PublishTests(TestCase):
    def test_writes_full_envelope_with_json_types(self):
        publish('expense.created', {'spent_at': date(2026, 12, 16), 'amount': Decimal('45000.50')}, user_id=7)

        event = OutboxEvent.objects.get()
        self.assertEqual(
            set(event.body), {'event_id', 'type', 'version', 'occurred_at', 'user_id', 'request_id', 'data'}
        )
        self.assertEqual(event.body['event_id'], str(event.event_id))
        self.assertEqual((event.body['type'], event.body['version'], event.body['user_id']), ('expense.created', 1, 7))
        self.assertEqual(event.body['data'], {'spent_at': '2026-12-16', 'amount': '45000.50'})

    def test_uses_request_id_of_current_context(self):
        token = request_id_var.set('req-1')
        self.addCleanup(request_id_var.reset, token)

        self.assertEqual(publish('expense.created', {})['request_id'], 'req-1')

    def test_rolled_back_transaction_leaves_no_event(self):
        with self.assertRaises(ZeroDivisionError), transaction.atomic():
            publish('expense.created', {})
            raise ZeroDivisionError

        self.assertFalse(OutboxEvent.objects.exists())


class RelayTests(TestCase):
    def test_sends_in_order_and_marks_sent(self):
        for number in range(3):
            publish('expense.created', {'number': number})
        channel = FakeChannel()

        self.assertEqual(relay_pending(channel), 3)

        self.assertEqual([json.loads(message.body)['data']['number'] for message in channel.published], [0, 1, 2])
        self.assertEqual(
            {(message.exchange, message.routing_key) for message in channel.published},
            {(settings.EVENT_EXCHANGE, 'expense.created')},
        )
        self.assertFalse(OutboxEvent.objects.filter(sent_at__isnull=True).exists())
        self.assertEqual(relay_pending(channel), 0)

    def test_nacked_event_stays_pending_with_error(self):
        publish('expense.created', {})

        self.assertEqual(relay_pending(FakeChannel(publish_error=NackError([]))), 0)

        event = OutboxEvent.objects.get()
        self.assertIsNone(event.sent_at)
        self.assertEqual(event.attempts, 1)
        self.assertIn('NackError', event.last_error)


class BrokerTests(SimpleTestCase):
    @override_settings(RABBITMQ_URL='amqp://guest:guest@khong-ton-tai.invalid:5672/%2F')
    def test_unknown_host_is_reported_as_amqp_error(self):
        """Tên host chưa phân giải được phải thành AMQPError để vòng lặp relay/consumer kết nối lại."""
        with self.assertRaises(AMQPConnectionError):
            connect()


class ConsumerTests(TestCase):
    def test_runs_handler_once_per_event_id(self):
        consumer = RecordingConsumer()
        event = build_envelope('expense.created', {'id': 1}, request_id='req-9')

        first = deliver(consumer, event)
        second = deliver(consumer, event)

        self.assertEqual(consumer.seen, [({'id': 1}, 'req-9')])
        self.assertEqual((first.acked, second.acked), ([1], [1]))
        self.assertEqual(ProcessedEvent.objects.count(), 1)

    def test_events_published_by_handler_keep_request_id(self):
        deliver(RecordingConsumer(), build_envelope('expense.created', {}, request_id='req-9'))

        self.assertEqual(OutboxEvent.objects.get().body['request_id'], 'req-9')
        self.assertIsNone(request_id_var.get())

    def test_handler_error_rolls_back_and_schedules_retry(self):
        consumer = RecordingConsumer(error=RuntimeError('lỗi tạm thời'))
        event = build_envelope('expense.created', {'id': 1})

        channel = deliver(consumer, event, headers={'x-retries': 1})

        message = channel.published[0]
        self.assertEqual((message.exchange, message.routing_key), ('', consumer.retry_queue))
        self.assertEqual(message.properties.headers['x-retries'], 2)
        self.assertEqual(json.loads(message.body), event)
        self.assertEqual((channel.acked, channel.nacked), ([1], []))
        self.assertFalse(ProcessedEvent.objects.exists())
        self.assertFalse(OutboxEvent.objects.exists())

    def test_original_is_not_acked_when_retry_cannot_be_published(self):
        channel = FakeChannel(publish_error=NackError([]))

        with self.assertRaises(AMQPError):
            deliver(RecordingConsumer(error=RuntimeError()), build_envelope('expense.created', {}), channel=channel)

        self.assertEqual((channel.acked, channel.nacked), ([], []))

    def test_exhausted_retries_go_to_dead_letter(self):
        channel = deliver(
            RecordingConsumer(error=RuntimeError()),
            build_envelope('expense.created', {}),
            headers={'x-retries': settings.EVENT_MAX_RETRIES},
        )

        self.assertEqual((channel.published, channel.acked, channel.nacked), ([], [], [(1, False)]))

    def test_malformed_messages_go_to_dead_letter(self):
        valid = build_envelope('expense.created', {})
        without_type = {key: value for key, value in valid.items() if key != 'type'}
        for body in (b'{hong', b'[]', b'\xff', without_type, {**valid, 'event_id': 'abc'}, {**valid, 'data': None}):
            with self.subTest(body=body):
                consumer = RecordingConsumer()
                channel = deliver(consumer, body)

                self.assertEqual((channel.acked, channel.nacked), ([], [(1, False)]))
                self.assertEqual(consumer.seen, [])

    def test_unknown_type_and_newer_version_are_acked(self):
        for event in (build_envelope('wallet.created', {}), build_envelope('expense.created', {}, version=2)):
            with self.subTest(event=event['type']):
                consumer = RecordingConsumer()
                channel = deliver(consumer, event)

                self.assertEqual((channel.acked, channel.nacked), ([1], []))
                self.assertEqual(consumer.seen, [])

    def test_run_reconnects_after_connection_loss(self):
        with (
            mock.patch('soa_common.messaging.consumer.connect', side_effect=[AMQPConnectionError(), KeyboardInterrupt]),
            mock.patch('soa_common.messaging.consumer.time.sleep') as sleep,
            self.assertRaises(KeyboardInterrupt),
        ):
            RecordingConsumer().run()

        sleep.assert_called_once()


class ConsumeEventsCommandTests(SimpleTestCase):
    def test_requires_event_consumer_setting(self):
        with self.assertRaisesMessage(CommandError, 'chưa khai báo EVENT_CONSUMER'):
            call_command('consume_events')

    @override_settings(EVENT_CONSUMER='khong.ton.tai')
    def test_reports_wrong_dotted_path(self):
        with self.assertRaisesMessage(CommandError, 'Không import được EVENT_CONSUMER'):
            call_command('consume_events')

    @override_settings(EVENT_CONSUMER='soa_common.messaging.tests.RecordingConsumer')
    def test_runs_configured_consumer(self):
        with mock.patch.object(RecordingConsumer, 'run') as run:
            call_command('consume_events')

        run.assert_called_once_with()


class RabbitMQIntegrationTests(TransactionTestCase):
    """Chạy trên RabbitMQ thật, tự bỏ qua khi không kết nối được. Queue tạm được xóa sau mỗi test."""

    def setUp(self):
        try:
            self.connection = connect()
        except AMQPError:
            self.skipTest('Không kết nối được RabbitMQ')
        suffix = uuid.uuid4().hex[:8]
        self.event_type = f'test.{suffix}'
        override = override_settings(SERVICE_NAME=f'test-{suffix}')
        override.enable()
        self.addCleanup(override.disable)

        self.consumer = RecordingConsumer()
        self.consumer.handlers = {self.event_type: 'on_expense_created'}
        self.channel = self.consumer.subscribe(self.connection)
        self.addCleanup(self.remove_queues)

    def remove_queues(self):
        for queue in (self.consumer.events_queue, self.consumer.retry_queue, self.consumer.dead_queue):
            self.channel.queue_delete(queue)
        self.connection.close()

    def process_until(self, condition, timeout=10):
        deadline = time.monotonic() + timeout
        while not condition() and time.monotonic() < deadline:
            self.connection.process_data_events(time_limit=0.1)
        self.assertTrue(condition(), 'Hết thời gian chờ RabbitMQ')

    def test_outbox_reaches_consumer(self):
        with transaction.atomic():
            publish(self.event_type, {'note': 'cà phê'}, user_id=7, request_id='req-1')
        run_relay(once=True)

        self.process_until(lambda: self.consumer.seen)

        self.assertEqual(self.consumer.seen, [({'note': 'cà phê'}, 'req-1')])
        self.assertEqual(ProcessedEvent.objects.get().event_type, self.event_type)

    def test_failing_event_is_retried_then_dead_lettered(self):
        self.consumer.error = RuntimeError('luôn lỗi')
        with transaction.atomic():
            event = publish(self.event_type, {})
        run_relay(once=True)

        dead = []

        def dead_letter_arrived():
            method, _properties, body = self.channel.basic_get(self.consumer.dead_queue, auto_ack=True)
            if method:
                dead.append(json.loads(body))
            return bool(dead)

        self.process_until(dead_letter_arrived)

        self.assertEqual(dead[0]['event_id'], event['event_id'])
        self.assertEqual(len(self.consumer.seen), settings.EVENT_MAX_RETRIES + 1)
        self.assertFalse(ProcessedEvent.objects.exists())
