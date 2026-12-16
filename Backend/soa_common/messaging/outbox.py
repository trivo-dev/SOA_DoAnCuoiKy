"""Phát sự kiện qua transactional outbox (FR-12)."""

import json
import logging
import time
import uuid

from django.conf import settings
from django.core.serializers.json import DjangoJSONEncoder
from django.db import close_old_connections, connection, transaction
from django.utils import timezone

from soa_common.messaging.context import request_id_var

logger = logging.getLogger(__name__)


def build_envelope(event_type, data, *, user_id=None, request_id=None, version=1):
    """Envelope theo hợp đồng sự kiện (SRS mục 5.4)."""
    return {
        'event_id': str(uuid.uuid4()),
        'type': event_type,
        'version': version,
        'occurred_at': timezone.localtime().isoformat(timespec='seconds'),
        'user_id': user_id,
        'request_id': request_id if request_id is not None else request_id_var.get(),
        'data': data,
    }


def publish(event_type, data, *, user_id=None, request_id=None, version=1):
    """Ghi sự kiện vào outbox. Gọi trong cùng transaction.atomic() với thao tác ghi dữ liệu nghiệp vụ.

    Sự kiện chỉ thực sự lên RabbitMQ khi giao dịch commit và relay_outbox đang chạy.
    Trả về envelope đã ghi.
    """
    from soa_common.messaging.models import OutboxEvent

    if not connection.in_atomic_block:
        logger.warning('publish(%s) gọi ngoài transaction.atomic(): sự kiện không gắn với giao dịch nghiệp vụ', event_type)
    envelope = build_envelope(event_type, data, user_id=user_id, request_id=request_id, version=version)
    envelope = json.loads(json.dumps(envelope, cls=DjangoJSONEncoder))  # date, Decimal -> kiểu JSON
    OutboxEvent.objects.create(event_id=envelope['event_id'], event_type=event_type, body=envelope)
    return envelope


def relay_pending(channel, batch_size=100):
    """Gửi một lô sự kiện chưa gửi. Channel phải bật confirm_delivery(). Trả về số sự kiện đã gửi."""
    from pika.exceptions import NackError, UnroutableError

    from soa_common.messaging.broker import message_properties
    from soa_common.messaging.models import OutboxEvent

    sent = 0
    with transaction.atomic():
        pending = list(
            OutboxEvent.objects.select_for_update(skip_locked=True)
            .filter(sent_at__isnull=True)
            .order_by('id')[:batch_size]
        )
        for event in pending:
            event.attempts += 1
            try:
                channel.basic_publish(
                    exchange=settings.EVENT_EXCHANGE,
                    routing_key=event.event_type,
                    body=json.dumps(event.body, ensure_ascii=False).encode(),
                    properties=message_properties(event.body),
                )
            except (NackError, UnroutableError) as error:
                event.last_error = repr(error)
                event.save(update_fields=['attempts', 'last_error'])
                logger.warning('Broker từ chối sự kiện %s: %s', event.event_id, error)
                continue
            # Broker đã xác nhận (publisher confirm) mới đánh dấu đã gửi
            event.sent_at = timezone.now()
            event.last_error = ''
            event.save(update_fields=['attempts', 'sent_at', 'last_error'])
            sent += 1
    return sent


def run_relay(*, batch_size=100, poll_seconds=None, once=False):
    """Vòng lặp relay: gửi outbox lên RabbitMQ, tự kết nối lại khi broker gián đoạn."""
    from pika.exceptions import AMQPError

    from soa_common.messaging.broker import connect, declare_exchanges

    poll_seconds = poll_seconds if poll_seconds is not None else settings.OUTBOX_POLL_SECONDS
    while True:
        try:
            conn = connect()
            channel = conn.channel()
            channel.confirm_delivery()
            declare_exchanges(channel)
            logger.warning('[%s] relay_outbox đã kết nối RabbitMQ', settings.SERVICE_NAME)
            while True:
                close_old_connections()
                sent = relay_pending(channel, batch_size)
                if once and sent < batch_size:
                    conn.close()
                    return
                if sent < batch_size:
                    conn.sleep(poll_seconds)  # vẫn xử lý heartbeat trong lúc chờ
        except AMQPError as error:
            if once:
                raise
            logger.warning('[%s] mất kết nối RabbitMQ (%r), thử lại sau 5 giây', settings.SERVICE_NAME, error)
            time.sleep(5)