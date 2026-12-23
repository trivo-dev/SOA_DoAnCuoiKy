from datetime import time, timedelta

from django.conf import settings
from django.db import models
from django.utils import timezone


class NotificationKind(models.TextChoices):
    BUDGET_THRESHOLD = 'budget_threshold', 'Cảnh báo ngân sách'
    SCAN_COMPLETED = 'scan_completed', 'Đọc hóa đơn xong'
    SCAN_FAILED = 'scan_failed', 'Đọc hóa đơn thất bại'
    EXPENSE_REJECTED = 'expense_rejected', 'Khoản chi bị từ chối'
    WALLET_NEGATIVE = 'wallet_negative', 'Ví bị âm'
    WALLET_TRANSFER = 'wallet_transfer', 'Chuyển tiền'
    REMINDER = 'reminder', 'Nhắc ghi chép'


# Nhắc ghi chép bật/tắt bằng ReminderSetting.enabled, không nằm trong danh sách loại bị tắt
MUTABLE_KINDS = [kind for kind in NotificationKind if kind != NotificationKind.REMINDER]


class Device(models.Model):
    """Thiết bị nhận thông báo đẩy. Một người dùng có nhiều thiết bị, một token chỉ thuộc một người dùng."""

    class Platform(models.TextChoices):
        ANDROID = 'android', 'Android'
        IOS = 'ios', 'iOS'
        WEB = 'web', 'Web'

    # Mọi bảng chỉ lưu id người dùng lấy từ JWT hoặc sự kiện, không khóa ngoại sang auth-service (Loose Coupling)
    user_id = models.PositiveBigIntegerField(db_index=True)
    fcm_token = models.CharField(max_length=512, unique=True)
    platform = models.CharField(max_length=10, choices=Platform.choices)
    last_seen = models.DateTimeField(default=timezone.now)

    class Meta:
        ordering = ['-last_seen']

    def __str__(self):
        return f'{self.platform} - user {self.user_id}'


class NotificationQuerySet(models.QuerySet):
    def recent(self):
        return self.filter(created_at__gte=self._oldest_kept())

    def expired(self):
        return self.filter(created_at__lt=self._oldest_kept())

    @staticmethod
    def _oldest_kept():
        return timezone.now() - timedelta(days=settings.NOTIFICATION_RETENTION_DAYS)


class Notification(models.Model):
    """Một thông báo trong hộp thư của người dùng."""

    user_id = models.PositiveBigIntegerField()
    kind = models.CharField(max_length=30, choices=NotificationKind.choices)
    title = models.CharField(max_length=200)
    body = models.TextField()
    # Màn hình cần mở khi chạm vào thông báo và id của đối tượng, ví dụ {"screen": "scan", "scan_id": 5}
    data = models.JSONField(default=dict)
    read_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(default=timezone.now, db_index=True)

    objects = NotificationQuerySet.as_manager()

    class Meta:
        ordering = ['-created_at', '-id']
        indexes = [models.Index(fields=['user_id', '-created_at'], name='notification_inbox_idx')]

    def __str__(self):
        return f'{self.kind} - user {self.user_id}'


class ReminderSetting(models.Model):
    """Cài đặt thông báo của một người dùng. Chưa có bản ghi nghĩa là dùng giá trị mặc định."""

    user_id = models.PositiveBigIntegerField(unique=True)
    enabled = models.BooleanField(default=True)
    remind_at = models.TimeField(default=time(21, 0))
    disabled_kinds = models.JSONField(default=list, blank=True)

    class Meta:
        ordering = ['user_id']

    def __str__(self):
        return f'user {self.user_id}: {self.remind_at:%H:%M} ({"bật" if self.enabled else "tắt"})'


class SentMarker(models.Model):
    """Dấu đã báo một sự việc, để cùng một sự việc không báo hai lần dù nhận nhiều sự kiện khác nhau."""

    user_id = models.PositiveBigIntegerField()
    kind = models.CharField(max_length=30, choices=NotificationKind.choices)
    key = models.CharField(max_length=200)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']
        constraints = [models.UniqueConstraint(fields=['user_id', 'kind', 'key'], name='unique_sent_marker')]

    def __str__(self):
        return f'{self.kind}:{self.key} - user {self.user_id}'


class LastExpenseDay(models.Model):
    """Ngày có khoản chi gần nhất, dựng từ sự kiện expense.created để khỏi phải hỏi expense-service."""

    user_id = models.PositiveBigIntegerField(unique=True)
    day = models.DateField()

    class Meta:
        ordering = ['user_id']

    def __str__(self):
        return f'user {self.user_id}: {self.day}'
