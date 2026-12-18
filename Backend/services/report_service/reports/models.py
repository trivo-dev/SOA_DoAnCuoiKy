from django.db import models


class DailyTotal(models.Model):
    """Idempotent daily spending aggregate, separated by user and category."""

    user_id = models.PositiveBigIntegerField(db_index=True)
    day = models.DateField(db_index=True)
    category_id = models.CharField(max_length=64, default='uncategorized')
    category_name = models.CharField(max_length=100, default='Chưa phân loại')
    amount = models.DecimalField(max_digits=14, decimal_places=2, default=0)
    expense_count = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ['day', 'category_name']
        constraints = [models.UniqueConstraint(fields=['user_id', 'day', 'category_id'], name='uniq_daily_user_cat')]

    def __str__(self):
        return f'{self.day} {self.category_name}: {self.amount}'


class ExpenseContribution(models.Model):
    """Latest known state of an expense, used to reverse updates and deletions safely."""

    user_id = models.PositiveBigIntegerField(db_index=True)
    expense_id = models.CharField(max_length=64)
    day = models.DateField()
    category_id = models.CharField(max_length=64, default='uncategorized')
    category_name = models.CharField(max_length=100, default='Chưa phân loại')
    amount = models.DecimalField(max_digits=14, decimal_places=2)
    active = models.BooleanField(default=True)
    last_event_at = models.DateTimeField()

    class Meta:
        ordering = ['expense_id']
        constraints = [models.UniqueConstraint(fields=['user_id', 'expense_id'], name='uniq_expense_contribution')]


class Budget(models.Model):
    """Monthly user budget, optionally scoped to one category."""

    user_id = models.PositiveBigIntegerField(db_index=True)
    month = models.DateField(help_text='First day of the budget month')
    category_id = models.CharField(max_length=64, blank=True, default='')
    category_name = models.CharField(max_length=100, blank=True, default='')
    limit_amount = models.DecimalField(max_digits=14, decimal_places=2)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['month', 'category_name']
        constraints = [models.UniqueConstraint(fields=['user_id', 'month', 'category_id'], name='uniq_user_month_budget')]

    def __str__(self):
        return f'{self.month:%Y-%m} {self.category_name or "Tổng chi"}: {self.limit_amount}'


class BudgetAlertSent(models.Model):
    budget = models.ForeignKey(Budget, on_delete=models.CASCADE, related_name='alerts')
    month = models.DateField()
    threshold = models.PositiveSmallIntegerField()
    sent_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=['budget', 'month', 'threshold'], name='uniq_budget_alert')]
