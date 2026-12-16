"""Kết nối RabbitMQ và khai báo exchange dùng chung."""

import pika
from django.conf import settings
from pika.exceptions import AMQPConnectionError

PERSISTENT = pika.DeliveryMode.Persistent


def connect():
    params = pika.URLParameters(settings.RABBITMQ_URL)
    params.heartbeat = 60
    params.blocked_connection_timeout = 30
    params.client_properties = {'connection_name': settings.SERVICE_NAME}
    try:
        return pika.BlockingConnection(params)
    except OSError as error:
        # Không phân giải được tên host (vd container rabbitmq đang tắt): pika ném lỗi socket thay vì AMQPError,
        # đổi về AMQPError để relay và consumer vào nhánh kết nối lại thay vì dừng hẳn
        raise AMQPConnectionError(error) from error


def declare_exchanges(channel):
    channel.exchange_declare(settings.EVENT_EXCHANGE, exchange_type='topic', durable=True)
    channel.exchange_declare(settings.DEAD_LETTER_EXCHANGE, exchange_type='topic', durable=True)


def message_properties(envelope, headers=None):
    return pika.BasicProperties(
        content_type='application/json',
        delivery_mode=PERSISTENT,
        message_id=str(envelope['event_id']),
        type=envelope['type'],
        headers=headers or {},
    )
