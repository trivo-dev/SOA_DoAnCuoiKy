from django.db import models


class ScanJob(models.Model):
    class Status(models.TextChoices):
        QUEUED = 'queued', 'Đang chờ'
        PROCESSING = 'processing', 'Đang đọc hóa đơn'
        COMPLETED = 'completed', 'Đã đọc xong'
        FAILED = 'failed', 'Đọc thất bại'

    user_id = models.PositiveBigIntegerField(db_index=True)
    receipt_id = models.PositiveBigIntegerField(db_index=True)
    # False on pre-tracking jobs whose historical expense link cannot be inferred safely.
    save_tracking = models.BooleanField(default=False)
    # Relative path within the read-only receipt-media volume, e.g. receipts/42/a.jpg.
    image_key = models.CharField(max_length=512)
    status = models.CharField(max_length=16, choices=Status.choices, default=Status.QUEUED, db_index=True)
    merchant = models.CharField(max_length=160, blank=True)
    total_amount = models.PositiveBigIntegerField(null=True, blank=True)
    spent_at = models.DateField(null=True, blank=True)
    category_slug = models.SlugField(max_length=40, blank=True)
    confidence = models.JSONField(default=dict, blank=True)
    needs_review = models.JSONField(default=list, blank=True)
    raw_text = models.JSONField(default=list, blank=True)
    error = models.CharField(max_length=500, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at', '-id']
        indexes = [models.Index(fields=['status', 'created_at'], name='scan_status_created_idx')]

    def __str__(self):
        return f'Scan #{self.pk} ({self.status}) - user {self.user_id}'


class MerchantCategory(models.Model):
    """Per-user category preference learned from OCR feedback."""

    user_id = models.PositiveBigIntegerField(db_index=True)
    merchant_key = models.CharField(max_length=180)
    merchant_name = models.CharField(max_length=160)
    category_slug = models.SlugField(max_length=40)
    usage_count = models.PositiveIntegerField(default=1)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-usage_count', 'merchant_key']
        constraints = [
            models.UniqueConstraint(fields=['user_id', 'merchant_key'], name='scan_user_merchant_unique'),
        ]

    def __str__(self):
        return f'{self.merchant_name} → {self.category_slug} (user {self.user_id})'
