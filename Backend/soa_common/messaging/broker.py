"""Kết nối RabbitMQ và khai báo exchange dùng chung."""

import pika
from django.conf import settings

PERSISTENT = pika.DeliveryMode.Persistent


def connect():
    params = pika.URLParameters(settings.RABBITMQ_URL)
    params.heartbeat = 60
    params.blocked_connection_timeout = 30
    params.client_properties = {'connection_name': settings.SERVICE_NAME}
    return pika.BlockingConnection(params)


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