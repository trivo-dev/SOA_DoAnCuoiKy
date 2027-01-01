from datetime import date, datetime, timedelta
from decimal import Decimal

from django.db.models import Sum
from django.utils import timezone

from reports.models import Budget, BudgetAlertSent, DailyTotal, ExpenseContribution
from soa_common.messaging import publish

ZERO = Decimal('0.00')


def parse_day(value, fallback):
    if not value:
        return fallback
    parsed = date.fromisoformat(value[:10])
    return parsed


def parse_event_time(event):
    value = datetime.fromisoformat(event['occurred_at'].replace('Z', '+00:00'))
    return timezone.make_aware(value) if timezone.is_naive(value) else value


def _bucket(user_id, day, category_id, category_name):
    row, _ = DailyTotal.objects.get_or_create(
        user_id=user_id, day=day, category_id=category_id,
        defaults={'category_name': category_name},
    )
    return row


def _change_bucket(contribution, sign):
    row = DailyTotal.objects.select_for_update().filter(
        user_id=contribution.user_id, day=contribution.day, category_id=contribution.category_id,
    ).first()
    if row is None:
        if sign < 0:
            return
        row = _bucket(contribution.user_id, contribution.day, contribution.category_id, contribution.category_name)
    row.amount = max(ZERO, row.amount + sign * contribution.amount)
    row.expense_count = max(0, row.expense_count + sign)
    row.category_name = contribution.category_name
    row.save(update_fields=['amount', 'expense_count', 'category_name'])
    if row.expense_count == 0 and row.amount == ZERO:
        row.delete()


def update_contribution(event, *, deleted=False):
    """Apply a confirmed/updated/deleted expense event and recheck affected budgets."""
    deleted = deleted or event['type'] == 'expense.deleted'
    data = event['data']
    user_id = event['user_id']
    expense_id = str(data['expense_id'])
    event_at = parse_event_time(event)
    contribution = ExpenseContribution.objects.select_for_update().filter(
        user_id=user_id, expense_id=expense_id,
    ).first()
    if contribution is not None and contribution.last_event_at > event_at:
        return
    was_active = contribution is not None and contribution.active

    old = None
    if contribution is not None and contribution.active:
        old = {
            'day': contribution.day,
            'category_id': contribution.category_id,
            'category_name': contribution.category_name,
            'amount': contribution.amount,
        }
        _change_bucket(contribution, -1)

    if not deleted:
        snapshot = data.get('new') or data.get('current') or data
        amount = Decimal(str(snapshot.get('amount', data.get('amount', 0))))
        day = parse_day(snapshot.get('spent_at') or snapshot.get('date'), timezone.localdate(event_at))
        category_id = str(snapshot.get('category_id') or snapshot.get('category') or 'uncategorized')
        category_name = str(snapshot.get('category_name') or 'Chưa phân loại')
        if amount > ZERO:
            if contribution is None:
                contribution = ExpenseContribution(user_id=user_id, expense_id=expense_id)
            contribution.day = day
            contribution.category_id = category_id
            contribution.category_name = category_name
            contribution.amount = amount
            contribution.active = True
            contribution.last_event_at = event_at
            contribution.save()
            _change_bucket(contribution, 1)
        elif contribution is not None:
            contribution.active = False
            contribution.last_event_at = event_at
            contribution.save(update_fields=['active', 'last_event_at'])
    elif contribution is not None:
        contribution.active = False
        contribution.last_event_at = event_at
        contribution.save(update_fields=['active', 'last_event_at'])
    else:
        contribution = ExpenseContribution.objects.create(
            user_id=user_id,
            expense_id=expense_id,
            day=parse_day(data.get('spent_at') or data.get('date'), timezone.localdate(event_at)),
            category_id=str(data.get('category_id') or 'uncategorized'),
            category_name=str(data.get('category_name') or 'Chưa phân loại'),
            amount=ZERO,
            active=False,
            last_event_at=event_at,
        )

    new = None
    if contribution is not None and contribution.active:
        new = {'day': contribution.day, 'category_id': contribution.category_id}
    check_budget_alerts(user_id, old, new, new_expense=new is not None and not was_active)


def budget_spent(budget):
    start = budget.month
    end = (start.replace(day=28) + timedelta(days=4)).replace(day=1)
    rows = DailyTotal.objects.filter(user_id=budget.user_id, day__gte=start, day__lt=end)
    if budget.category_id:
        rows = rows.filter(category_id=budget.category_id)
    return rows.aggregate(total=Sum('amount'))['total'] or ZERO


def carry_forward_total_budget(user_id, month):
    """Create this month's total budget from the latest earlier total budget."""
    month = month.replace(day=1)
    current = Budget.objects.filter(user_id=user_id, month=month, category_id='').first()
    if current is not None:
        return current, False

    previous = Budget.objects.filter(
        user_id=user_id,
        month__lt=month,
        category_id='',
    ).order_by('-month').first()
    if previous is None:
        return None, False

    return Budget.objects.get_or_create(
        user_id=user_id,
        month=month,
        category_id='',
        defaults={
            'category_name': previous.category_name,
            'limit_amount': previous.limit_amount,
        },
    )


def check_budget_alerts(user_id, old=None, new=None, *, new_expense=False):
    affected = set()
    for item in (old, new):
        if item:
            month = item['day'].replace(day=1)
            # Keep the monthly budget active even when the user has not opened
            # the budget screen yet in the new month.
            carry_forward_total_budget(user_id, month)
            affected.update(Budget.objects.filter(user_id=user_id, month=month).values_list('id', flat=True))
    for budget in Budget.objects.select_for_update().filter(id__in=affected):
        spent = budget_spent(budget)
        percentage = int((spent * 100) / budget.limit_amount)
        for threshold in (50, 80, 90):
            if percentage >= threshold:
                _, created = BudgetAlertSent.objects.get_or_create(
                    budget=budget, month=budget.month, threshold=threshold,
                )
                if created:
                    publish(
                        'budget.threshold_reached',
                        {
                            'budget_id': budget.pk,
                            'month': budget.month.strftime('%Y-%m'),
                            'threshold': threshold,
                            'spent': spent,
                            'limit': budget.limit_amount,
                            'category_name': budget.category_name,
                        },
                        user_id=user_id,
                    )
            else:
                # Keep the alert marker only while spending is at or above this
                # threshold. Dropping below and crossing again can notify again.
                BudgetAlertSent.objects.filter(
                    budget=budget, month=budget.month, threshold=threshold,
                ).delete()
        if new_expense and spent >= budget.limit_amount:
            publish(
                'budget.threshold_reached',
                {
                    'budget_id': budget.pk,
                    'month': budget.month.strftime('%Y-%m'),
                    'threshold': 100,
                    'spent': spent,
                    'limit': budget.limit_amount,
                    'category_name': budget.category_name,
                },
                user_id=user_id,
            )


def summary_for(user_id, period, selected_day):
    if period == 'day':
        start = selected_day
        end = start + timedelta(days=1)
    elif period == 'week':
        start = selected_day - timedelta(days=selected_day.weekday())
        end = start + timedelta(days=7)
    elif period == 'year':
        start = date(selected_day.year, 1, 1)
        end = date(selected_day.year + 1, 1, 1)
    else:
        start = selected_day.replace(day=1)
        end = (start.replace(day=28) + timedelta(days=4)).replace(day=1)

    if period == 'day':
        previous_start = start - timedelta(days=1)
    elif period == 'week':
        previous_start = start - timedelta(days=7)
    elif period == 'year':
        previous_start = date(selected_day.year - 1, 1, 1)
    else:
        previous_start = (start - timedelta(days=1)).replace(day=1)
    previous_rows = DailyTotal.objects.filter(user_id=user_id, day__gte=previous_start, day__lt=start)

    rows = DailyTotal.objects.filter(user_id=user_id, day__gte=start, day__lt=end)
    category_rows = rows.values('category_id', 'category_name').annotate(amount=Sum('amount')).order_by('-amount')
    day_rows = rows.values('day').annotate(amount=Sum('amount')).order_by('day')
    total = sum((item['amount'] for item in category_rows), ZERO)
    previous_total = previous_rows.aggregate(total=Sum('amount'))['total'] or ZERO
    return {
        'period': period,
        'start_date': start,
        'end_date': end - timedelta(days=1),
        'total': total,
        'previous_total': previous_total,
        'by_category': [
            {'category_id': item['category_id'], 'category_name': item['category_name'], 'amount': item['amount']}
            for item in category_rows
        ],
        'daily': [{'date': item['day'], 'amount': item['amount']} for item in day_rows],
    }
