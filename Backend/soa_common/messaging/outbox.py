"""Phát sự kiện qua transactional outbox (FR-12)."""

import json
import logging
import uuid

from django.core.serializers.json import DjangoJSONEncoder
from django.db import connection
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