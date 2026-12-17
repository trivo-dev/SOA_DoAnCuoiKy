import uuid
from datetime import date

from django.urls import reverse
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APITestCase
from rest_framework_simplejwt.tokens import AccessToken

from expenses.consumers import ExpenseConsumer
from expenses.models import Category, Expense, ExpenseOperation
from soa_common.messaging.models import OutboxEvent, ProcessedEvent

USER_ID = 41


def make_access_token(user_id):
    token = AccessToken()
    token['user_id'] = user_id
    return str(token)


def make_event(event_type, data):
    return {
        'event_id': str(uuid.uuid4()), 'type': event_type, 'version': 1,
        'occurred_at': '2026-12-17T12:00:00+07:00', 'user_id': USER_ID,
        'request_id': 'req-test', 'data': data,
    }


class ExpenseApiTests(APITestCase):
    def setUp(self):
        self.category = Category.objects.get(slug='food')
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {make_access_token(USER_ID)}')
        self.list_url = reverse('expense-list')
        self.data = {
            'wallet_id': 9, 'category': self.category.pk, 'amount': 45000,
            'spent_at': date.today().isoformat(), 'merchant': 'Market', 'note': 'Food',
        }

    def create_expense(self, **kwargs):
        return Expense.objects.create(
            user_id=USER_ID, wallet_id=9, category=self.category, amount=45000,
            spent_at=date.today(), **kwargs,
        )

    def test_create_requires_auth_and_integer_vnd(self):
        self.client.credentials()
        self.assertEqual(self.client.get(self.list_url).status_code, status.HTTP_401_UNAUTHORIZED)
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {make_access_token(USER_ID)}')
        self.assertEqual(self.client.post(self.list_url, {**self.data, 'amount': 1.5}, format='json').status_code, 400)
        response = self.client.post(self.list_url, self.data, format='json')
        self.assertEqual(response.status_code, 201)
        self.assertEqual(Expense.objects.get(pk=response.data['id']).status, Expense.Status.PENDING)
        event = OutboxEvent.objects.get(event_type='expense.created').body['data']
        self.assertEqual(event, {
            'expense_id': response.data['id'], 'wallet_id': 9, 'amount': 45000,
            'spent_at': date.today().isoformat(),
        })

    def test_filters_and_owner_isolation(self):
        expense = self.create_expense(status=Expense.Status.COMPLETED, merchant='Bakery')
        response = self.client.get(self.list_url, {'status': 'completed', 'q': 'bakery'})
        self.assertEqual([row['id'] for row in response.data['results']], [expense.pk])
        other = Expense.objects.create(user_id=99, wallet_id=9, category=self.category, amount=1, spent_at=date.today())
        self.assertEqual(self.client.get(reverse('expense-detail', args=[other.pk])).status_code, 404)

    def test_delete_pending_waits_for_debit_result(self):
        expense = self.create_expense(status=Expense.Status.PENDING, pending_action=Expense.PendingAction.CREATE)
        ExpenseOperation.objects.create(expense=expense, user_id=USER_ID, action=ExpenseOperation.Action.CREATE)
        response = self.client.delete(reverse('expense-detail', args=[expense.pk]))
        expense.refresh_from_db()
        self.assertEqual(response.status_code, 202)
        self.assertTrue(expense.cancel_requested)
        self.assertFalse(OutboxEvent.objects.filter(event_type='expense.cancelled').exists())

    def test_delete_completed_emits_cancelled_and_waits(self):
        expense = self.create_expense(status=Expense.Status.COMPLETED)
        response = self.client.delete(reverse('expense-detail', args=[expense.pk]))
        expense.refresh_from_db()
        self.assertEqual(response.status_code, 202)
        self.assertEqual(expense.status, Expense.Status.CANCEL_PENDING)
        self.assertEqual(OutboxEvent.objects.get().event_type, 'expense.cancelled')

    def test_rejected_edit_creates_new_expense_id(self):
        original = self.create_expense(status=Expense.Status.REJECTED)
        response = self.client.patch(reverse('expense-detail', args=[original.pk]), {'amount': 51000}, format='json')
        self.assertEqual(response.status_code, 202)
        self.assertNotEqual(response.data['id'], original.pk)
        self.assertEqual(Expense.objects.get(pk=original.pk).status, Expense.Status.REJECTED)


class ExpenseSagaTests(APITestCase):
    def setUp(self):
        self.category = Category.objects.get(slug='food')
        self.expense = Expense.objects.create(
            user_id=USER_ID, wallet_id=9, category=self.category, amount=45000,
            spent_at=date.today(), status=Expense.Status.PENDING, pending_action=Expense.PendingAction.CREATE,
        )
        self.operation = ExpenseOperation.objects.create(
            expense=self.expense, user_id=USER_ID, action=ExpenseOperation.Action.CREATE,
            requested_data={
                'expense_id': self.expense.pk, 'wallet_id': 9, 'category_id': self.category.pk,
                'amount': 45000, 'spent_at': date.today().isoformat(), 'merchant': '', 'note': '',
                'receipt_image_path': '',
            },
        )
        self.consumer = ExpenseConsumer()

    def process(self, event_type, data):
        self.consumer._process(make_event(event_type, data))

    def test_debit_completes_and_emits_fact(self):
        self.process('wallet.debited', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.COMPLETED)
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.confirmed').exists())
        self.assertTrue(ProcessedEvent.objects.exists())

    def test_rejection_uses_wallet_event_without_republishing(self):
        self.process('expense.rejected', {'expense_id': self.expense.pk, 'reason': 'Insufficient balance'})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.REJECTED)
        self.assertFalse(OutboxEvent.objects.filter(event_type='expense.rejected').exists())

    def test_pending_delete_sends_cancel_only_after_debit(self):
        self.expense.cancel_requested = True
        self.expense.pending_action = Expense.PendingAction.DELETE
        self.expense.save()
        self.process('wallet.debited', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.cancelled').exists())
        self.assertEqual(ExpenseOperation.objects.filter(expense=self.expense, status='pending').count(), 1)

    def test_pending_delete_on_rejection_soft_cancels(self):
        self.expense.cancel_requested = True
        self.expense.save()
        self.process('expense.rejected', {'expense_id': self.expense.pk, 'reason': 'Rejected'})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.CANCELLED)
        self.assertTrue(self.expense.is_deleted)

    def test_completed_edit_refunds_old_then_creates_replacement_id(self):
        self.expense.status = Expense.Status.COMPLETED
        self.expense.pending_action = ''
        self.expense.save()
        self.operation.status = ExpenseOperation.Status.CONFIRMED
        self.operation.resolved_at = timezone.now()
        self.operation.save()
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {make_access_token(USER_ID)}')
        response = self.client.patch(
            reverse('expense-detail', args=[self.expense.pk]), {'amount': 51000}, format='json',
        )
        self.assertEqual(response.status_code, 202)
        self.assertEqual(OutboxEvent.objects.filter(event_type='expense.cancelled').count(), 1)
        self.process('wallet.refunded', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.expense.refresh_from_db()
        replacement = Expense.objects.exclude(pk=self.expense.pk).get()
        self.assertEqual(self.expense.status, Expense.Status.CANCELLED)
        self.assertEqual(replacement.status, Expense.Status.PENDING)
        self.assertEqual(replacement.amount, 51000)
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.created').exists())

    def test_refund_cancels_and_emits_report_fact(self):
        self.expense.status = Expense.Status.CANCEL_PENDING
        self.expense.pending_action = Expense.PendingAction.DELETE
        self.expense.save()
        self.operation.status = ExpenseOperation.Status.PENDING
        self.operation.action = ExpenseOperation.Action.DELETE
        self.operation.previous_data = {'expense_id': self.expense.pk, 'amount': 45000}
        self.operation.save()
        self.process('wallet.refunded', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.CANCELLED)
        self.assertTrue(self.expense.is_deleted)
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.deleted').exists())
