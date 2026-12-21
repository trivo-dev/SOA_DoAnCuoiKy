from io import StringIO
from types import SimpleNamespace
from unittest.mock import patch

from django.core.exceptions import ValidationError
from django.core.management import call_command
from django.db import transaction
from django.test import TestCase
from rest_framework.test import APIClient

from wallets.consumers import WalletConsumer
from wallets.models import ExpenseDebit, Income, LedgerEntry, Wallet


class WalletApiTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.client.force_authenticate(user=SimpleNamespace(id=11, is_authenticated=True))

    def wallet(self, user_id=11, name='Wallet', balance=100000, is_default=False):
        return Wallet.objects.create(user_id=user_id, name=name, type='Tiền mặt', balance=balance, is_default=is_default)

    def test_list_creates_default_cash_wallet(self):
        response = self.client.get('/api/wallets/')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()[0]['name'], 'Tiền mặt')
        self.assertTrue(response.json()[0]['is_default'])
        self.assertEqual(Wallet.objects.filter(user_id=11, is_default=True).count(), 1)

    def test_create_opening_balance_summary_and_account_id(self):
        created = self.client.post('/api/wallets/', {
            'name': 'Savings', 'type': 'Ngân hàng', 'opening_balance': 50000, 'note': 'Demo',
        }, format='json')
        wallet_id = created.json()['id']
        self.assertEqual(created.status_code, 201)
        self.assertTrue(LedgerEntry.objects.filter(
            wallet_id=wallet_id, kind=LedgerEntry.OPENING, amount=50000,
            source_key=f'wallet-opening:{wallet_id}',
        ).exists())
        self.assertEqual(self.client.get('/api/wallets/summary/').json(), {
            'total_balance': 50000, 'wallet_count': 2,
        })
        self.assertEqual(self.client.get('/api/wallets/account/').json(), {'user_id': 11})

    def test_balance_edit_appends_adjustment_and_archive_hides_wallet(self):
        wallet = self.wallet(balance=50000)
        updated = self.client.patch(f'/api/wallets/{wallet.pk}/', {'balance': 65000}, format='json')
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(LedgerEntry.objects.get(wallet=wallet).amount, 15000)

        archived = self.client.delete(f'/api/wallets/{wallet.pk}/')
        self.assertEqual(archived.status_code, 204)
        self.assertNotIn(wallet.pk, [row['id'] for row in self.client.get('/api/wallets/').json()])

    def test_default_cash_wallet_cannot_be_archived(self):
        default = Wallet.objects.create(user_id=11, name='Cash', type='Tiền mặt', is_default=True)
        response = self.client.delete(f'/api/wallets/{default.pk}/')
        self.assertEqual(response.status_code, 400)
        default.refresh_from_db()
        self.assertFalse(default.archived)

    def test_income_is_idempotent_and_changes_wallet_once(self):
        wallet = self.wallet(balance=0)
        payload = {'wallet_id': wallet.pk, 'amount': 25000, 'description': 'Salary', 'idempotency_key': 'income-1'}

        first = self.client.post('/api/incomes/', payload, format='json')
        second = self.client.post('/api/incomes/', payload, format='json')

        wallet.refresh_from_db()
        self.assertEqual(first.status_code, 201)
        self.assertEqual(second.status_code, 200)
        self.assertEqual(wallet.balance, 25000)
        self.assertEqual(Income.objects.filter(user_id=11).count(), 1)
        self.assertEqual(LedgerEntry.objects.filter(wallet=wallet, kind=LedgerEntry.INCOME).count(), 1)

    def test_ledger_entries_cannot_be_updated_or_deleted(self):
        wallet = self.wallet()
        entry = LedgerEntry.objects.create(wallet=wallet, user_id=11, kind=LedgerEntry.OPENING,
            amount=100000, balance_after=100000, source_key='opening-test')

        with self.assertRaises(ValidationError):
            entry.save()
        with self.assertRaises(ValidationError):
            LedgerEntry.objects.filter(pk=entry.pk).update(balance_after=1)
        with self.assertRaises(ValidationError):
            LedgerEntry.objects.filter(pk=entry.pk).delete()

    def test_cross_account_transfer_credits_recipient_atomically(self):
        sender_wallet = self.wallet(balance=80000)
        recipient_wallet = self.wallet(user_id=22, name='Recipient', balance=3000)
        payload = {
            'source_wallet_id': sender_wallet.pk,
            'destination_wallet_id': recipient_wallet.pk,
            'recipient_user_id': 22,
            'amount': 20000,
            'note': 'Shared bill',
            'idempotency_key': 'transfer-cross-1',
        }

        response = self.client.post('/api/transfers/', payload, format='json')
        duplicate = self.client.post('/api/transfers/', payload, format='json')

        sender_wallet.refresh_from_db()
        recipient_wallet.refresh_from_db()
        self.assertEqual(response.status_code, 201)
        self.assertEqual(duplicate.status_code, 200)
        self.assertEqual(sender_wallet.balance, 60000)
        self.assertEqual(recipient_wallet.balance, 23000)
        self.assertEqual(LedgerEntry.objects.filter(transfer_id=response.json()['id']).count(), 2)

        self.client.force_authenticate(user=SimpleNamespace(id=22, is_authenticated=True))
        self.assertEqual(self.client.get('/api/transfers/').json()[0]['recipient_user_id'], 22)

    def test_transfer_rejects_wallet_not_owned_by_recipient_without_mutation(self):
        sender_wallet = self.wallet(balance=80000)
        recipient_wallet = self.wallet(user_id=22, balance=3000)
        response = self.client.post('/api/transfers/', {
            'source_wallet_id': sender_wallet.pk,
            'destination_wallet_id': recipient_wallet.pk,
            'recipient_user_id': 33,
            'amount': 20000,
            'idempotency_key': 'transfer-invalid-recipient',
        }, format='json')

        sender_wallet.refresh_from_db()
        recipient_wallet.refresh_from_db()
        self.assertEqual(response.status_code, 400)
        self.assertEqual(sender_wallet.balance, 80000)
        self.assertEqual(recipient_wallet.balance, 3000)


class WalletSagaTests(TestCase):
    def setUp(self):
        self.consumer = WalletConsumer()
        self.wallet = Wallet.objects.create(user_id=7, name='Cash', balance=90000)

    def event(self, event_id, event_type, data):
        return {'event_id': event_id, 'type': event_type, 'version': 1, 'user_id': 7,
                'occurred_at': '2026-12-17T10:00:00+07:00', 'data': data}

    def test_only_requested_events_are_wallet_commands(self):
        self.assertIn('expense.update_requested', self.consumer.handlers)
        self.assertIn('expense.delete_requested', self.consumer.handlers)
        self.assertNotIn('expense.updated', self.consumer.handlers)
        self.assertNotIn('expense.deleted', self.consumer.handlers)

    @patch('wallets.consumers.publish')
    def test_expense_create_debits_once_and_confirms(self, publish_mock):
        event = self.event('evt-create', 'expense.created',
            {'expense_id': 5, 'wallet_id': self.wallet.pk, 'amount': 25000})
        with transaction.atomic():
            self.consumer.on_expense_created(event)
        with transaction.atomic():
            self.consumer.on_expense_created({**event, 'event_id': 'evt-redelivery'})

        self.wallet.refresh_from_db()
        self.assertEqual(self.wallet.balance, 65000)
        self.assertEqual(ExpenseDebit.objects.filter(user_id=7, expense_id=5).count(), 1)
        self.assertEqual(LedgerEntry.objects.filter(wallet=self.wallet, kind=LedgerEntry.EXPENSE).count(), 1)
        self.assertEqual(publish_mock.call_args.args[0], 'wallet.debited')

    @patch('wallets.consumers.publish')
    def test_expense_update_reverses_old_and_writes_new_debit(self, _publish_mock):
        destination = Wallet.objects.create(user_id=7, name='Bank', balance=40000)
        created = self.event('evt-created', 'expense.created',
            {'expense_id': 6, 'wallet_id': self.wallet.pk, 'amount': 20000})
        updated = self.event('evt-updated', 'expense.update_requested',
            {'expense_id': 6, 'wallet_id': destination.pk, 'amount': 30000})
        with transaction.atomic():
            self.consumer.on_expense_created(created)
        with transaction.atomic():
            self.consumer.on_expense_updated(updated)

        self.wallet.refresh_from_db()
        destination.refresh_from_db()
        debit = ExpenseDebit.objects.get(user_id=7, expense_id=6)
        self.assertEqual(self.wallet.balance, 90000)
        self.assertEqual(destination.balance, 10000)
        self.assertEqual(debit.wallet_id, destination.pk)
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE_REVERSAL).count(), 1)
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE).count(), 2)

    @patch('wallets.consumers.publish')
    def test_failed_update_reverses_old_debit_and_rejects_new_amount(self, publish_mock):
        created = self.event('evt-created-fail-update', 'expense.created',
            {'expense_id': 60, 'wallet_id': self.wallet.pk, 'amount': 20000})
        updated = self.event('evt-update-not-affordable', 'expense.update_requested',
            {'expense_id': 60, 'wallet_id': self.wallet.pk, 'amount': 100000})
        with transaction.atomic():
            self.consumer.on_expense_created(created)
        with transaction.atomic():
            self.consumer.on_expense_update_requested(updated)

        self.wallet.refresh_from_db()
        debit = ExpenseDebit.objects.get(user_id=7, expense_id=60)
        self.assertEqual(self.wallet.balance, 90000)
        self.assertEqual((debit.status, debit.amount), ('REVERSED', 20000))
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE_REVERSAL).count(), 1)
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE).count(), 1)
        event_names = [call.args[0] for call in publish_mock.call_args_list]
        self.assertEqual(event_names, ['wallet.debited', 'wallet.debit_rejected', 'wallet.balance_negative'])

    @patch('wallets.consumers.publish')
    def test_update_with_same_wallet_and_amount_still_appends_reversal_and_debit(self, publish_mock):
        created = self.event('evt-created-same-update', 'expense.created',
            {'expense_id': 61, 'wallet_id': self.wallet.pk, 'amount': 20000})
        updated = self.event('evt-update-same', 'expense.update_requested',
            {'expense_id': 61, 'wallet_id': self.wallet.pk, 'amount': 20000})
        with transaction.atomic():
            self.consumer.on_expense_created(created)
        with transaction.atomic():
            self.consumer.on_expense_update_requested(updated)

        self.wallet.refresh_from_db()
        self.assertEqual(self.wallet.balance, 70000)
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE_REVERSAL).count(), 1)
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE).count(), 2)
        self.assertEqual([call.args[0] for call in publish_mock.call_args_list], ['wallet.debited', 'wallet.expense_updated'])

    @patch('wallets.consumers.publish')
    def test_expense_delete_appends_reversal(self, _publish_mock):
        created = self.event('evt-created-delete', 'expense.created',
            {'expense_id': 8, 'wallet_id': self.wallet.pk, 'amount': 10000})
        deleted = self.event('evt-deleted', 'expense.delete_requested', {'expense_id': 8})
        with transaction.atomic():
            self.consumer.on_expense_created(created)
        with transaction.atomic():
            self.consumer.on_expense_deleted(deleted)

        self.wallet.refresh_from_db()
        self.assertEqual(self.wallet.balance, 90000)
        self.assertEqual(ExpenseDebit.objects.get(expense_id=8).status, 'DELETED')
        self.assertEqual(LedgerEntry.objects.filter(kind=LedgerEntry.EXPENSE_REVERSAL).count(), 1)

    @patch('wallets.consumers.publish')
    def test_insufficient_funds_rejects_and_reports_negative_projection(self, publish_mock):
        event = self.event('evt-reject', 'expense.created',
            {'expense_id': 9, 'wallet_id': self.wallet.pk, 'amount': 100000})
        with transaction.atomic():
            self.consumer.on_expense_created(event)

        self.wallet.refresh_from_db()
        self.assertEqual(self.wallet.balance, 90000)
        event_names = [call.args[0] for call in publish_mock.call_args_list]
        self.assertEqual(event_names, ['wallet.debit_rejected', 'wallet.balance_negative'])


class WalletReconcileTests(TestCase):
    def test_reconcile_repair_appends_adjustment_to_immutable_ledger(self):
        wallet = Wallet.objects.create(user_id=4, name='Cash', balance=5500)
        output = StringIO()

        call_command('reconcile_wallets', '--repair', stdout=output)

        wallet.refresh_from_db()
        total = sum(LedgerEntry.objects.filter(wallet=wallet).values_list('amount', flat=True))
        self.assertEqual(total, wallet.balance)
        self.assertEqual(LedgerEntry.objects.filter(wallet=wallet, kind=LedgerEntry.RECONCILIATION).count(), 1)

    def test_reconcile_fails_on_mismatch_without_repair(self):
        from django.core.management.base import CommandError

        Wallet.objects.create(user_id=5, name='Cash', balance=700)
        with self.assertRaises(CommandError):
            call_command('reconcile_wallets', stdout=StringIO())
