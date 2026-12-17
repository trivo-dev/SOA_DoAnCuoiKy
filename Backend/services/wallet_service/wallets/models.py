import uuid
from django.db import models
from django.core.exceptions import ValidationError


class ImmutableLedgerQuerySet(models.QuerySet):
    def update(self, **kwargs):
        raise ValidationError('Ledger entries are immutable.')

    def delete(self):
        raise ValidationError('Ledger entries are immutable.')


class Wallet(models.Model):
    user_id = models.PositiveBigIntegerField(db_index=True)
    name = models.CharField(max_length=100)
    type = models.CharField(max_length=32, default='Khác')
    balance = models.BigIntegerField(default=0)
    note = models.CharField(max_length=500, blank=True)
    connection_provider = models.CharField(max_length=40, blank=True)
    connection_identifier = models.CharField(max_length=80, blank=True)
    is_demo_connection = models.BooleanField(default=False)
    is_default = models.BooleanField(default=False)
    archived = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['created_at', 'id']
        constraints = [models.UniqueConstraint(fields=['user_id'], condition=models.Q(is_default=True), name='wallet_one_default_per_user')]


class Income(models.Model):
    user_id = models.PositiveBigIntegerField(db_index=True)
    wallet = models.ForeignKey(Wallet, on_delete=models.PROTECT, related_name='incomes')
    amount = models.PositiveBigIntegerField()
    description = models.CharField(max_length=240, blank=True)
    idempotency_key = models.CharField(max_length=100)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']
        constraints = [models.UniqueConstraint(fields=['user_id', 'idempotency_key'], name='wallet_income_idempotency')]


class LedgerEntry(models.Model):
    INCOME = 'INCOME'
    OPENING = 'OPENING'
    TRANSFER_IN = 'TRANSFER_IN'
    TRANSFER_OUT = 'TRANSFER_OUT'
    ADJUSTMENT = 'ADJUSTMENT'
    EXPENSE = 'EXPENSE'
    REFUND = 'REFUND'
    EXPENSE_REVERSAL = 'EXPENSE_REVERSAL'
    RECONCILIATION = 'RECONCILIATION'
    KIND_CHOICES = [(k, k) for k in (INCOME, OPENING, TRANSFER_IN, TRANSFER_OUT, ADJUSTMENT,
                                      EXPENSE, REFUND, EXPENSE_REVERSAL, RECONCILIATION)]

    wallet = models.ForeignKey(Wallet, on_delete=models.PROTECT, related_name='ledger_entries')
    user_id = models.PositiveBigIntegerField(db_index=True)
    kind = models.CharField(max_length=20, choices=KIND_CHOICES)
    amount = models.BigIntegerField()
    balance_after = models.BigIntegerField()
    description = models.CharField(max_length=240, blank=True)
    transfer_id = models.UUIDField(null=True, blank=True, db_index=True)
    source_key = models.CharField(max_length=140, unique=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    objects = models.Manager.from_queryset(ImmutableLedgerQuerySet)()

    class Meta:
        ordering = ['-created_at', '-id']

    def save(self, *args, **kwargs):
        if not self._state.adding:
            raise ValidationError('Ledger entries are immutable.')
        return super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise ValidationError('Ledger entries are immutable.')


class Transfer(models.Model):
    COMPLETED = 'COMPLETED'
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user_id = models.PositiveBigIntegerField(db_index=True)
    recipient_user_id = models.PositiveBigIntegerField(db_index=True)
    source = models.ForeignKey(Wallet, on_delete=models.PROTECT, related_name='outgoing_transfers')
    destination = models.ForeignKey(Wallet, on_delete=models.PROTECT, related_name='incoming_transfers')
    amount = models.PositiveBigIntegerField()
    note = models.CharField(max_length=240, blank=True)
    status = models.CharField(max_length=16, default=COMPLETED)
    idempotency_key = models.CharField(max_length=100)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=['user_id', 'idempotency_key'], name='wallet_transfer_idempotency')]
        ordering = ['-created_at']


class ExpenseDebit(models.Model):
    user_id = models.PositiveBigIntegerField(db_index=True)
    expense_id = models.PositiveBigIntegerField()
    wallet = models.ForeignKey(Wallet, on_delete=models.PROTECT, related_name='expense_debits', null=True, blank=True)
    amount = models.PositiveBigIntegerField(default=0)
    status = models.CharField(max_length=16, default='DEBITED')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=['user_id', 'expense_id'], name='wallet_expense_debit_unique')]
