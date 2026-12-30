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

    def test_create_preserves_confirmed_transaction_date(self):
        confirmed_date = date(2026, 12, 23)
        response = self.client.post(
            self.list_url,
            {**self.data, 'spent_at': confirmed_date.isoformat()},
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data['spent_at'], confirmed_date.isoformat())
        self.assertEqual(Expense.objects.get(pk=response.data['id']).spent_at, confirmed_date)

    def test_filters_and_owner_isolation(self):
        expense = self.create_expense(status=Expense.Status.COMPLETED, merchant='Bakery')
        response = self.client.get(self.list_url, {'status': 'completed', 'q': 'bakery'})
        self.assertEqual([row['id'] for row in response.data['results']], [expense.pk])
        other = Expense.objects.create(user_id=99, wallet_id=9, category=self.category, amount=1, spent_at=date.today())
        self.assertEqual(self.client.get(reverse('expense-detail', args=[other.pk])).status_code, 404)

    def test_scan_save_is_idempotent_and_scan_links_are_user_scoped(self):
        payload = {**self.data, 'scan_job_id': 812}
        first = self.client.post(self.list_url, payload, format='json')
        second = self.client.post(self.list_url, payload, format='json')

        self.assertEqual(first.status_code, status.HTTP_201_CREATED)
        self.assertEqual(second.status_code, status.HTTP_200_OK)
        self.assertEqual(second.data['id'], first.data['id'])
        self.assertEqual(Expense.objects.filter(user_id=USER_ID, scan_job_id=812).count(), 1)
        links = self.client.get(reverse('expense-scan-links'), {'scan_job_ids': '812,813'})
        self.assertEqual(links.status_code, status.HTTP_200_OK)
        self.assertEqual([item['scan_job_id'] for item in links.data], [812])

        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {make_access_token(99)}')
        self.assertEqual(
            self.client.get(reverse('expense-scan-links'), {'scan_job_ids': '812'}).data,
            [],
        )

    def test_local_ocr_save_is_idempotent_by_client_request_id(self):
        payload = {**self.data, 'client_request_id': 'local-ocr-request-1'}
        first = self.client.post(self.list_url, payload, format='json')
        second = self.client.post(self.list_url, payload, format='json')

        self.assertEqual(first.status_code, status.HTTP_201_CREATED)
        self.assertEqual(second.status_code, status.HTTP_200_OK)
        self.assertEqual(second.data['id'], first.data['id'])
        self.assertEqual(Expense.objects.filter(user_id=USER_ID, client_request_id='local-ocr-request-1').count(), 1)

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
        self.assertEqual(OutboxEvent.objects.get().event_type, 'expense.delete_requested')

    def test_rejected_edit_creates_new_expense_id(self):
        original = self.create_expense(status=Expense.Status.REJECTED)
        response = self.client.patch(reverse('expense-detail', args=[original.pk]), {'amount': 51000}, format='json')
        self.assertEqual(response.status_code, 202)
        self.assertNotEqual(response.data['id'], original.pk)
        self.assertEqual(Expense.objects.get(pk=original.pk).status, Expense.Status.REJECTED)

    def test_rejected_scan_expense_transfers_scan_link_to_retry(self):
        original = self.create_expense(status=Expense.Status.REJECTED, scan_job_id=813)
        response = self.client.patch(reverse('expense-detail', args=[original.pk]), {'amount': 51000}, format='json')
        original.refresh_from_db()
        self.assertEqual(response.status_code, 202)
        self.assertIsNone(original.scan_job_id)
        self.assertEqual(Expense.objects.get(pk=response.data['id']).scan_job_id, 813)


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

    def test_wallet_rejection_marks_expense_rejected_and_publishes_fact(self):
        self.process('wallet.debit_rejected', {'expense_id': self.expense.pk, 'reason': 'Insufficient balance'})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.REJECTED)
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.rejected').exists())

    def test_pending_delete_sends_cancel_only_after_debit(self):
        self.expense.cancel_requested = True
        self.expense.pending_action = Expense.PendingAction.DELETE
        self.expense.save()
        self.process('wallet.debited', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.delete_requested').exists())
        self.assertEqual(ExpenseOperation.objects.filter(expense=self.expense, status='pending').count(), 1)

    def test_pending_delete_on_rejection_soft_cancels(self):
        self.expense.cancel_requested = True
        self.expense.save()
        self.process('wallet.debit_rejected', {'expense_id': self.expense.pk, 'reason': 'Rejected'})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.CANCELLED)
        self.assertTrue(self.expense.is_deleted)

    def test_completed_edit_waits_for_wallet_ack_and_keeps_expense_id(self):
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
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.amount, 45000)
        command = OutboxEvent.objects.get(event_type='expense.update_requested')
        self.assertEqual(command.body['data']['expense_id'], self.expense.pk)
        self.assertEqual(command.body['data']['wallet_id'], 9)
        self.assertEqual(command.body['data']['amount'], 51000)
        self.assertIn('spent_at', command.body['data'])

        self.process('wallet.expense_updated', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 51000})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.COMPLETED)
        self.assertEqual(self.expense.amount, 51000)
        self.assertFalse(Expense.objects.exclude(pk=self.expense.pk).exists())
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.updated').exists())

    def test_rejected_update_keeps_confirmed_expense_completed(self):
        self.expense.status = Expense.Status.COMPLETED
        self.expense.pending_action = Expense.PendingAction.UPDATE
        self.expense.save()
        self.operation.status = ExpenseOperation.Status.CONFIRMED
        self.operation.save()
        ExpenseOperation.objects.create(
            expense=self.expense,
            user_id=USER_ID,
            action=ExpenseOperation.Action.UPDATE,
            previous_data={'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000},
            requested_data={'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 51000},
        )

        self.process('wallet.debit_rejected', {
            'expense_id': self.expense.pk,
            'wallet_id': 9,
            'reason': 'Insufficient wallet balance.',
        })

        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.COMPLETED)
        self.assertEqual(self.expense.amount, 45000)
        self.assertEqual(self.expense.pending_action, '')
        self.assertEqual(self.expense.last_operation_error, 'Insufficient wallet balance.')
        self.assertEqual(self.expense.rejection_reason, '')
        self.assertFalse(OutboxEvent.objects.filter(event_type='expense.rejected').exists())

    def test_refund_cancels_and_emits_report_fact(self):
        self.expense.status = Expense.Status.CANCEL_PENDING
        self.expense.pending_action = Expense.PendingAction.DELETE
        self.expense.save()
        self.operation.status = ExpenseOperation.Status.PENDING
        self.operation.action = ExpenseOperation.Action.DELETE
        self.operation.previous_data = {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000}
        self.operation.save()
        self.process('wallet.refunded', {'expense_id': self.expense.pk, 'wallet_id': 9, 'amount': 45000})
        self.expense.refresh_from_db()
        self.assertEqual(self.expense.status, Expense.Status.CANCELLED)
        self.assertTrue(self.expense.is_deleted)
        self.assertTrue(OutboxEvent.objects.filter(event_type='expense.deleted').exists())
