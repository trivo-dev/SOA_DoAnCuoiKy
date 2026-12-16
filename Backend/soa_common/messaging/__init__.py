"""Giao tiếp bất đồng bộ giữa các service qua RabbitMQ (FR-12, FR-13).

Hướng dẫn chi tiết: soa_common/messaging/README.md
"""

from soa_common.messaging.consumer import EventConsumer
from soa_common.messaging.outbox import publish

__all__ = ['EventConsumer', 'publish']
