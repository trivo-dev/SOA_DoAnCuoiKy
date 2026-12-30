from datetime import date
from decimal import Decimal
from io import StringIO

from django.core.management import call_command
from django.test import TestCase

from reports.aggregation import summary_for, update_contribution
from reports.consumers import ReportConsumer
from reports.models import Budget, BudgetAlertSent, DailyTotal
from soa_common.messaging.models import OutboxEvent


def make_event(event_type, expense_id, amount, *, occurred_at='2026-12-17T10:00:00+07:00',
               day='2026-12-17', category='food', category_name='Ăn uống', user_id=73):
    return {
        'event_id': f'{event_type}-{expense_id}-{occurred_at}',
        'type': event_type,
        'version': 1,
        'occurred_at': occurred_at,
        'user_id': user_id,
        'data': {
            'expense_id': expense_id,
            'amount': str(amount),
            'spent_at': day,
            'category_id': category,
            'category_name': category_name,
        },
    }


class ReportAggregationTests(TestCase):
    def test_confirmed_expense_updates_daily_and_category_totals(self):
        update_contribution(make_event('expense.confirmed', 1, '125000.50'))

        row = DailyTotal.objects.get(user_id=73)
        self.assertEqual(row.amount, Decimal('125000.50'))
        self.assertEqual(row.expense_count, 1)
        result = summary_for(73, 'month', date(2026, 12, 17))
        self.assertEqual(result['total'], Decimal('125000.50'))
        self.assertEqual(result['by_category'][0]['category_name'], 'Ăn uống')

    def test_updated_expense_reverses_old_bucket_and_adds_new_bucket(self):
        update_contribution(make_event('expense.confirmed', 2, '100', category='food'))
        event = make_event(
            'expense.updated', 2, '250', occurred_at='2026-12-18T10:00:00+07:00',
            day='2026-12-18', category='travel', category_name='Đi lại',
        )
        update_contribution(event)

        self.assertFalse(DailyTotal.objects.filter(day=date(2026, 12, 17)).exists())
        row = DailyTotal.objects.get(day=date(2026, 12, 18))
        self.assertEqual(row.amount, Decimal('250'))
        self.assertEqual(row.category_id, 'travel')

    def test_deleted_expense_is_removed_and_replayed_delete_is_safe(self):
        update_contribution(make_event('expense.confirmed', 3, '500'))
        deleted = make_event('expense.deleted', 3, '500', occurred_at='2026-12-18T10:00:00+07:00')
        update_contribution(deleted, deleted=True)
        update_contribution(deleted, deleted=True)

        self.assertFalse(DailyTotal.objects.exists())

    def test_out_of_order_event_does_not_restore_stale_expense(self):
        update_contribution(make_event('expense.deleted', 4, '0', occurred_at='2026-12-18T10:00:00+07:00'))
        stale = make_event('expense.confirmed', 4, '100', occurred_at='2026-12-17T10:00:00+07:00')
        update_contribution(stale)

        self.assertFalse(DailyTotal.objects.exists())

    def test_budget_emits_each_threshold_once(self):
        Budget.objects.create(
            user_id=73, month=date(2026, 12, 1), category_id='', category_name='',
            limit_amount=Decimal('1000'),
        )
        update_contribution(make_event('expense.confirmed', 5, '850'))
        update_contribution(make_event(
            'expense.updated', 5, '1100', occurred_at='2026-12-18T10:00:00+07:00', day='2026-12-17',
        ))

        self.assertEqual(set(BudgetAlertSent.objects.values_list('threshold', flat=True)), {50, 80, 90})
        self.assertEqual(OutboxEvent.objects.filter(event_type='budget.threshold_reached').count(), 3)

    def test_budget_realerts_after_spending_falls_below_and_crosses_again(self):
        Budget.objects.create(
            user_id=73, month=date(2026, 12, 1), category_id='', category_name='',
            limit_amount=Decimal('1000'),
        )
        update_contribution(make_event('expense.confirmed', 51, '950'))
        update_contribution(
            make_event('expense.deleted', 51, '0', occurred_at='2026-12-18T10:00:00+07:00'),
            deleted=True,
        )
        self.assertFalse(BudgetAlertSent.objects.exists())

        update_contribution(make_event('expense.confirmed', 52, '950', occurred_at='2026-12-19T10:00:00+07:00'))

        self.assertEqual(set(BudgetAlertSent.objects.values_list('threshold', flat=True)), {50, 80, 90})
        self.assertEqual(OutboxEvent.objects.filter(event_type='budget.threshold_reached').count(), 6)

    def test_every_new_expense_over_budget_emits_an_over_limit_alert(self):
        Budget.objects.create(
            user_id=73, month=date(2026, 12, 1), category_id='', category_name='',
            limit_amount=Decimal('1000'),
        )
        update_contribution(make_event('expense.confirmed', 61, '1000'))
        update_contribution(make_event('expense.confirmed', 62, '100', occurred_at='2026-12-18T10:00:00+07:00'))
        update_contribution(make_event('expense.confirmed', 63, '50', occurred_at='2026-12-19T10:00:00+07:00'))

        over_limit_events = OutboxEvent.objects.filter(
            event_type='budget.threshold_reached', body__data__threshold=100,
        )
        self.assertEqual(over_limit_events.count(), 3)
        self.assertEqual(list(over_limit_events.order_by('id').values_list('body__data__spent', flat=True)), [
            Decimal('1000'), Decimal('1100'), Decimal('1150'),
        ])

    def test_summary_does_not_leak_other_users(self):
        update_contribution(make_event('expense.confirmed', 6, '25', user_id=73))
        update_contribution(make_event('expense.confirmed', 7, '900', user_id=74))

        self.assertEqual(summary_for(73, 'day', date(2026, 12, 17))['total'], Decimal('25'))

    def test_year_summary_compares_with_previous_calendar_year(self):
        update_contribution(make_event('expense.confirmed', 10, '400', day='2025-12-17'))
        update_contribution(make_event('expense.confirmed', 11, '650', day='2026-12-17'))

        result = summary_for(73, 'year', date(2026, 12, 17))

        self.assertEqual(result['total'], Decimal('650'))
        self.assertEqual(result['previous_total'], Decimal('400'))
        self.assertEqual(result['start_date'], date(2026, 1, 1))
        self.assertEqual(result['end_date'], date(2026, 12, 31))

    def test_consumer_handles_confirm_update_and_delete_event_types(self):
        consumer = ReportConsumer()
        consumer.on_expense_confirmed(make_event('expense.confirmed', 8, '40'))
        consumer.on_expense_updated(make_event(
            'expense.updated', 8, '60', occurred_at='2026-12-18T10:00:00+07:00',
        ))
        consumer.on_expense_deleted(make_event(
            'expense.deleted', 8, '0', occurred_at='2026-12-19T10:00:00+07:00',
        ))

        self.assertFalse(DailyTotal.objects.exists())

    def test_rebuild_totals_repairs_aggregate_from_contributions(self):
        update_contribution(make_event('expense.confirmed', 9, '321'))
        DailyTotal.objects.update(amount=Decimal('999'))
        output = StringIO()

        call_command('rebuild_totals', stdout=output)

        self.assertEqual(DailyTotal.objects.get(user_id=73).amount, Decimal('321'))
        self.assertIn('1 expenses', output.getvalue())
