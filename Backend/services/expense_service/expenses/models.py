import uuid

from django.db import models
from django.db.models import Q


class Category(models.Model):
    name = models.CharField(max_length=80, unique=True)
    slug = models.SlugField(max_length=90, unique=True)
    icon = models.CharField(max_length=40, blank=True)
    color = models.CharField(max_length=7, default='#8A8178')
    is_default = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['id']
        verbose_name_plural = 'categories'

    def __str__(self):
        return self.name


class Expense(models.Model):
    class Status(models.TextChoices):
        PENDING = 'pending', 'Đang xử lý'
        COMPLETED = 'completed', 'Đã ghi nhận'
        REJECTED = 'rejected', 'Bị từ chối'
        CANCEL_PENDING = 'cancel_pending', 'Đang hủy'
        CANCELLED = 'cancelled', 'Đã hủy'

    class PendingAction(models.TextChoices):
        CREATE = 'create', 'Đang tạo'
        UPDATE = 'update', 'Đang sửa'
        DELETE = 'delete', 'Đang xóa'

    user_id = models.PositiveBigIntegerField(db_index=True)
    wallet_id = models.PositiveBigIntegerField(db_index=True)
    category = models.ForeignKey(Category, on_delete=models.PROTECT, related_name='expenses')
    amount = models.PositiveBigIntegerField()
    spent_at = models.DateField(db_index=True)
    merchant = models.CharField(max_length=160, blank=True)
    note = models.CharField(max_length=500, blank=True)
    # Firebase Storage object path; the image itself remains owned by Firebase.
    receipt_image_path = models.CharField(max_length=512, blank=True)
    # External Scan Service identifier; kept locally to link saved expenses to OCR jobs.
    scan_job_id = models.PositiveBigIntegerField(null=True, blank=True, db_index=True)
    client_request_id = models.CharField(max_length=64, null=True, blank=True, db_index=True)
    status = models.CharField(max_length=16, choices=Status.choices, default=Status.PENDING, db_index=True)
    pending_action = models.CharField(max_length=12, choices=PendingAction.choices, blank=True, default='')
    rejection_reason = models.CharField(max_length=500, blank=True)
    cancel_requested = models.BooleanField(default=False)
    last_operation_error = models.CharField(max_length=500, blank=True)
    is_deleted = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-spent_at', '-created_at', '-id']
        indexes = [
            models.Index(fields=['user_id', '-spent_at', '-id'], name='expense_user_date_idx'),
            models.Index(fields=['user_id', 'status', '-spent_at'], name='expense_user_status_idx'),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=['user_id', 'scan_job_id'],
                condition=Q(scan_job_id__isnull=False),
                name='expense_user_scan_unique',
            ),
            models.UniqueConstraint(
                fields=['user_id', 'client_request_id'],
                condition=Q(client_request_id__isnull=False),
                name='expense_user_request_unique',
            ),
        ]

    def __str__(self):
        return f'Expense #{self.pk} ({self.status}) - user {self.user_id}'


class ExpenseOperation(models.Model):
    class Action(models.TextChoices):
        CREATE = 'create', 'Tạo'
        UPDATE = 'update', 'Sửa'
        DELETE = 'delete', 'Xóa'

    class Status(models.TextChoices):
        PENDING = 'pending', 'Đang xử lý'
        CONFIRMED = 'confirmed', 'Hoàn tất'
        REJECTED = 'rejected', 'Bị từ chối'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    expense = models.ForeignKey(Expense, on_delete=models.CASCADE, related_name='operations')
    user_id = models.PositiveBigIntegerField(db_index=True)
    action = models.CharField(max_length=8, choices=Action.choices)
    status = models.CharField(max_length=12, choices=Status.choices, default=Status.PENDING, db_index=True)
    previous_data = models.JSONField(default=dict, blank=True)
    requested_data = models.JSONField(default=dict, blank=True)
    reason = models.CharField(max_length=500, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    resolved_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']
        constraints = [
            models.UniqueConstraint(
                fields=['expense'],
                condition=Q(status='pending'),
                name='one_pending_expense_operation',
            ),
        ]

    def __str__(self):
        return f'{self.action} expense #{self.expense_id} ({self.status})'
