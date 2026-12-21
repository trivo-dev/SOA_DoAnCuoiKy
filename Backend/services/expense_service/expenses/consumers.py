import logging
from datetime import date

from django.db import transaction
from django.utils import timezone

from expenses.events import expense_snapshot
from expenses.models import Expense, ExpenseOperation
from soa_common.messaging import EventConsumer, publish

logger = logging.getLogger(__name__)


class ExpenseConsumer(EventConsumer):
    """Resolve Wallet replies, then publish downstream Expense facts."""

    handlers = {
        'wallet.debited': 'on_wallet_debited',
        'wallet.debit_rejected': 'on_wallet_debit_rejected',
        'wallet.expense_updated': 'on_wallet_expense_updated',
        'wallet.refunded': 'on_wallet_refunded',
    }

    def _find_operation(self, event):
        expense_id = event['data'].get('expense_id')
        if not expense_id:
            return None
        return ExpenseOperation.objects.select_for_update().filter(
            expense_id=expense_id,
            user_id=event['user_id'],
            status=ExpenseOperation.Status.PENDING,
        ).first()

    @transaction.atomic
    def on_wallet_debited(self, event):
        operation = self._find_operation(event)
        if operation is None or operation.action != ExpenseOperation.Action.CREATE:
            return
        expense = Expense.objects.select_for_update().select_related('category').get(pk=operation.expense_id)
        if not self._matches_amount_and_wallet(event['data'], expense.wallet_id, expense.amount):
            logger.error('Wallet debit reply does not match expense %s', expense.pk)
            return

        self._resolve(operation)
        if expense.cancel_requested:
            expense.status = Expense.Status.CANCEL_PENDING
            expense.pending_action = Expense.PendingAction.DELETE
            expense.save(update_fields=['status', 'pending_action', 'updated_at'])
            ExpenseOperation.objects.create(
                expense=expense,
                user_id=expense.user_id,
                action=ExpenseOperation.Action.DELETE,
                previous_data=expense_snapshot(expense),
            )
            publish('expense.delete_requested', {'expense_id': expense.pk}, user_id=expense.user_id)
            return

        expense.status = Expense.Status.COMPLETED
        expense.pending_action = ''
        expense.rejection_reason = ''
        expense.last_operation_error = ''
        expense.save(update_fields=['status', 'pending_action', 'rejection_reason', 'last_operation_error', 'updated_at'])
        publish('expense.confirmed', expense_snapshot(expense), user_id=expense.user_id)

    @transaction.atomic
    def on_wallet_debit_rejected(self, event):
        operation = self._find_operation(event)
        if operation is None:
            return
        expense = Expense.objects.select_for_update().get(pk=operation.expense_id)
        reason = str(event['data'].get('reason') or 'Wallet từ chối ghi nhận khoản chi.')[:500]
        self._resolve(operation, rejected=True, reason=reason)

        if operation.action == ExpenseOperation.Action.CREATE:
            expense.pending_action = ''
            expense.last_operation_error = reason
            if expense.cancel_requested:
                expense.status = Expense.Status.CANCELLED
                expense.is_deleted = True
                expense.cancel_requested = False
            else:
                expense.status = Expense.Status.REJECTED
                expense.rejection_reason = reason
            expense.save(update_fields=[
                'status', 'pending_action', 'last_operation_error', 'rejection_reason',
                'cancel_requested', 'is_deleted', 'updated_at',
            ])
            if expense.status == Expense.Status.REJECTED:
                publish(
                    'expense.rejected',
                    {'expense_id': expense.pk, 'amount': int(expense.amount), 'reason': reason},
                    user_id=expense.user_id,
                )
            return

        if operation.action == ExpenseOperation.Action.UPDATE:
            requested = operation.requested_data or {}
            expense.status = Expense.Status.REJECTED
            expense.pending_action = ''
            expense.last_operation_error = reason
            expense.rejection_reason = reason
            expense.save(update_fields=[
                'status', 'pending_action', 'last_operation_error', 'rejection_reason', 'updated_at',
            ])
            publish(
                'expense.rejected',
                {
                    'expense_id': expense.pk,
                    'amount': int(requested.get('amount', expense.amount)),
                    'reason': reason,
                },
                user_id=expense.user_id,
            )
            return

        if operation.action == ExpenseOperation.Action.DELETE:
            expense.pending_action = ''
            expense.status = Expense.Status.COMPLETED
            expense.last_operation_error = reason
            expense.save(update_fields=['status', 'pending_action', 'last_operation_error', 'updated_at'])

    @transaction.atomic
    def on_wallet_expense_updated(self, event):
        operation = self._find_operation(event)
        if operation is None or operation.action != ExpenseOperation.Action.UPDATE:
            return
        expense = Expense.objects.select_for_update().select_related('category').get(pk=operation.expense_id)
        requested = operation.requested_data
        if not self._matches_amount_and_wallet(event['data'], requested['wallet_id'], requested['amount']):
            logger.error('Wallet update reply does not match expense operation %s', operation.pk)
            return

        self._apply_snapshot(expense, requested)
        expense.status = Expense.Status.COMPLETED
        expense.pending_action = ''
        expense.last_operation_error = ''
        expense.rejection_reason = ''
        expense.save()
        self._resolve(operation)
        publish('expense.updated', expense_snapshot(expense), user_id=expense.user_id)

    @transaction.atomic
    def on_wallet_refunded(self, event):
        operation = self._find_operation(event)
        if operation is None or operation.action != ExpenseOperation.Action.DELETE:
            return
        expense = Expense.objects.select_for_update().get(pk=operation.expense_id)
        previous = operation.previous_data or expense_snapshot(expense)
        if not self._matches_amount_and_wallet(event['data'], previous['wallet_id'], previous['amount']):
            logger.error('Wallet refund reply does not match expense operation %s', operation.pk)
            return

        self._resolve(operation)
        expense.status = Expense.Status.CANCELLED
        expense.pending_action = ''
        expense.is_deleted = True
        expense.save(update_fields=['status', 'pending_action', 'is_deleted', 'updated_at'])
        # This is a downstream fact. Wallet receives expense.delete_requested instead.
        publish('expense.deleted', previous, user_id=expense.user_id)

    @staticmethod
    def _matches_amount_and_wallet(data, wallet_id, amount):
        try:
            return int(data.get('wallet_id', -1)) == int(wallet_id) and int(data.get('amount', -1)) == int(amount)
        except (TypeError, ValueError):
            return False

    @staticmethod
    def _resolve(operation, rejected=False, reason=''):
        operation.status = ExpenseOperation.Status.REJECTED if rejected else ExpenseOperation.Status.CONFIRMED
        operation.reason = reason
        operation.resolved_at = timezone.now()
        operation.save(update_fields=['status', 'reason', 'resolved_at'])

    @staticmethod
    def _apply_snapshot(expense, snapshot):
        expense.wallet_id = snapshot['wallet_id']
        expense.category_id = snapshot['category_id']
        expense.amount = snapshot['amount']
        expense.spent_at = date.fromisoformat(snapshot['spent_at'])
        expense.merchant = snapshot.get('merchant', '')
        expense.note = snapshot.get('note', '')
        expense.receipt_image_path = snapshot.get('receipt_image_path', '')
