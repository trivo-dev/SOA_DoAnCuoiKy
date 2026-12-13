from django.core.serializers.json import DjangoJSONEncoder
from django.db import models


class OutboxEvent(models.Model):
    """Sự kiện chờ gửi lên RabbitMQ, ghi cùng giao dịch với dữ liệu nghiệp vụ (transactional outbox)."""

    event_id = models.UUIDField(unique=True)
    event_type = models.CharField(max_length=100)
    body = models.JSONField(encoder=DjangoJSONEncoder)
    created_at = models.DateTimeField(auto_now_add=True)
    sent_at = models.DateTimeField(null=True, blank=True)
    attempts = models.PositiveIntegerField(default=0)
    last_error = models.TextField(blank=True)

    class Meta:
        ordering = ['id']
        indexes = [models.Index(fields=['sent_at', 'id'], name='outbox_pending_idx')]

    def __str__(self):
        state = 'đã gửi' if self.sent_at else 'chờ gửi'
        return f'{self.event_type} {self.event_id} ({state})'


class ProcessedEvent(models.Model):
    """Sự kiện service này đã xử lý xong, dùng để bỏ qua bản gửi lặp."""

    event_id = models.UUIDField(unique=True)
    event_type = models.CharField(max_length=100)
    processed_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-processed_at']

    def __str__(self):
        return f'{self.event_type} {self.event_id}'