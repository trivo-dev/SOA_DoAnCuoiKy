"""Nhận sự kiện từ RabbitMQ (FR-13): chống xử lý lặp, thử lại có độ trễ và dead-letter queue."""

import json
import logging
import time
import uuid

from django.conf import settings
from django.db import close_old_connections, transaction
from pika.exceptions import AMQPError

from soa_common.messaging.broker import connect, declare_exchanges, message_properties
from soa_common.messaging.context import request_id_var

logger = logging.getLogger(__name__)

RETRY_HEADER = 'x-retries'
RECONNECT_DELAY_SECONDS = 5


class InvalidEvent(Exception):
    """Message không đúng hợp đồng sự kiện, thử lại cũng không xử lý được."""


def parse_envelope(body):
    """Đọc envelope từ body của message. user_id và request_id được phép vắng (sự kiện hệ thống)."""
    try:
        envelope = json.loads(body)
    except ValueError as error:
        raise InvalidEvent(f'JSON hỏng: {error}') from error
    if not isinstance(envelope, dict):
        raise InvalidEvent('envelope không phải object JSON')

    for field, expected_type in [('event_id', str), ('type', str), ('version', int), ('occurred_at', str), ('data', dict)]:
        if not isinstance(envelope.get(field), expected_type):
            raise InvalidEvent(f'thiếu hoặc sai kiểu trường {field}')
    try:
        uuid.UUID(envelope['event_id'])
    except ValueError as error:
        raise InvalidEvent('event_id không phải UUID') from error
    return envelope


class EventConsumer:
    """Lớp nền cho consumer của một service. Subclass khai báo `handlers` và viết các method tương ứng.

    Mỗi method nhận nguyên envelope (dict) của sự kiện, chạy trong transaction.atomic().
    """

    handlers = {}  # routing key -> tên method, ví dụ {'expense.created': 'on_expense_created'}
    max_version = 1
    prefetch_count = 10

    def __init__(self):
        self.events_queue = f'{settings.SERVICE_NAME}.events'
        self.retry_queue = f'{settings.SERVICE_NAME}.retry'
        self.dead_queue = f'{settings.SERVICE_NAME}.dead'

    def declare(self, channel):
        """Khai báo exchange và ba queue của service: events (chính), retry (chờ thử lại), dead (hỏng hẳn)."""
        declare_exchanges(channel)
        channel.queue_declare(
            self.events_queue,
            durable=True,
            arguments={
                'x-dead-letter-exchange': settings.DEAD_LETTER_EXCHANGE,
                'x-dead-letter-routing-key': settings.SERVICE_NAME,
            },
        )
        for routing_key in self.handlers:
            channel.queue_bind(self.events_queue, settings.EVENT_EXCHANGE, routing_key)

        # Không có consumer: message nằm đến hết TTL rồi được broker đưa về lại queue chính
        channel.queue_declare(
            self.retry_queue,
            durable=True,
            arguments={
                'x-message-ttl': settings.EVENT_RETRY_DELAY_MS,
                'x-dead-letter-exchange': '',
                'x-dead-letter-routing-key': self.events_queue,
            },
        )

        channel.queue_declare(self.dead_queue, durable=True)
        channel.queue_bind(self.dead_queue, settings.DEAD_LETTER_EXCHANGE, settings.SERVICE_NAME)

    def handle_message(self, channel, method, properties, body):
        """Callback của basic_consume: luôn kết thúc bằng đúng một ack hoặc nack."""
        close_old_connections()
        try:
            envelope = parse_envelope(body)
        except InvalidEvent as error:
            logger.error('[%s] message hỏng, chuyển vào %s: %s', settings.SERVICE_NAME, self.dead_queue, error)
            channel.basic_nack(method.delivery_tag, requeue=False)
            return

        token = request_id_var.set(envelope.get('request_id'))
        try:
            if self._is_supported(envelope):
                try:
                    self._process(envelope)
                except Exception as error:  # noqa: BLE001 - mọi lỗi của handler đều đi qua cơ chế thử lại
                    self._retry_or_reject(channel, method, properties, body, envelope, error)
                    return
            channel.basic_ack(method.delivery_tag)
        finally:
            request_id_var.reset(token)

    def _is_supported(self, envelope):
        if envelope['type'] not in self.handlers:
            logger.warning('[%s] bỏ qua sự kiện không có handler: %s', settings.SERVICE_NAME, envelope['type'])
            return False
        if envelope['version'] > self.max_version:
            logger.warning(
                '[%s] bỏ qua %s version %s (chỉ hỗ trợ đến %s)',
                settings.SERVICE_NAME, envelope['type'], envelope['version'], self.max_version,
            )
            return False
        return True

    def _process(self, envelope):
        from soa_common.messaging.models import ProcessedEvent

        # Đánh dấu đã xử lý cùng giao dịch với handler: handler lỗi thì dấu này cũng bị rollback
        with transaction.atomic():
            _, created = ProcessedEvent.objects.get_or_create(
                event_id=envelope['event_id'], defaults={'event_type': envelope['type']}
            )
            if not created:
                logger.info('[%s] bỏ qua sự kiện đã xử lý %s', settings.SERVICE_NAME, envelope['event_id'])
                return
            getattr(self, self.handlers[envelope['type']])(envelope)

    def _retry_or_reject(self, channel, method, properties, body, envelope, error):
        headers = dict(properties.headers or {})
        retries = int(headers.get(RETRY_HEADER, 0))
        if retries >= settings.EVENT_MAX_RETRIES:
            logger.error(
                '[%s] %s %s vẫn lỗi sau %s lần thử lại, chuyển vào %s',
                settings.SERVICE_NAME, envelope['type'], envelope['event_id'], retries, self.dead_queue, exc_info=error,
            )
            channel.basic_nack(method.delivery_tag, requeue=False)
            return

        logger.warning(
            '[%s] %s %s lỗi (%r), thử lại lần %s/%s', settings.SERVICE_NAME, envelope['type'], envelope['event_id'],
            error, retries + 1, settings.EVENT_MAX_RETRIES,
        )
        # Broker xác nhận đã nhận bản thử lại (confirm_delivery) rồi mới ack bản gốc, nên không mất sự kiện
        channel.basic_publish(
            exchange='',
            routing_key=self.retry_queue,
            body=body,
            properties=message_properties(envelope, headers={**headers, RETRY_HEADER: retries + 1}),
            mandatory=True,
        )
        channel.basic_ack(method.delivery_tag)

    def subscribe(self, connection):
        """Mở channel, khai báo queue và đăng ký nhận message. Trả về channel."""
        channel = connection.channel()
        channel.confirm_delivery()
        self.declare(channel)
        channel.basic_qos(prefetch_count=self.prefetch_count)
        channel.basic_consume(self.events_queue, self.handle_message)
        return channel

    def run(self):
        """Vòng lặp nhận sự kiện, tự kết nối lại khi RabbitMQ gián đoạn."""
        while True:
            connection = None
            try:
                connection = connect()
                channel = self.subscribe(connection)
                logger.warning('[%s] consumer đang nghe queue %s', settings.SERVICE_NAME, self.events_queue)
                channel.start_consuming()
            except AMQPError as error:
                logger.warning(
                    '[%s] mất kết nối RabbitMQ (%r), thử lại sau %s giây',
                    settings.SERVICE_NAME, error, RECONNECT_DELAY_SECONDS,
                )
                time.sleep(RECONNECT_DELAY_SECONDS)
            finally:
                if connection is not None and connection.is_open:
                    connection.close()
