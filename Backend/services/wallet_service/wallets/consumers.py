from decimal import Decimal, InvalidOperation

from soa_common.messaging import EventConsumer, publish
from wallets.models import ExpenseDebit, LedgerEntry, Wallet


class WalletConsumer(EventConsumer):
    """Wallet-side participant for explicit Expense commands."""

    # *_requested are commands. expense.updated/deleted are downstream facts and
    # must not be consumed here, or a confirmed operation would be applied twice.
    handlers = {
        'expense.created': 'on_expense_created',
        'expense.update_requested': 'on_expense_update_requested',
        'expense.delete_requested': 'on_expense_delete_requested',
    }

    @staticmethod
    def _amount(value):
        try:
            amount = Decimal(str(value))
        except (InvalidOperation, TypeError, ValueError) as error:
            raise ValueError('Expense amount must be a number.') from error
        if amount <= 0 or amount != amount.to_integral_value():
            raise ValueError('Expense amount must be a positive whole VND amount.')
        return int(amount)

    @staticmethod
    def _reject(user_id, expense_id, reason, wallet=None, attempted_amount=None, balance_override=None):
        publish('wallet.debit_rejected', {
            'expense_id': expense_id,
            'wallet_id': wallet.pk if wallet else None,
            'reason': reason,
        }, user_id=user_id)
        if wallet is not None and attempted_amount is not None:
            available_balance = wallet.balance if balance_override is None else balance_override
            projected = available_balance - attempted_amount
            if projected < 0:
                publish('wallet.balance_negative', {
                    'expense_id': expense_id,
                    'wallet_id': wallet.pk,
                    'balance': available_balance,
                    'attempted_amount': attempted_amount,
                    'projected_balance': projected,
                }, user_id=user_id)

    def on_expense_created(self, event):
        self._apply_debit(event, reverse_previous=False)

    def on_expense_update_requested(self, event):
        self._apply_debit(event, reverse_previous=True)

    # Kept as a direct alias for callers/tests during migration to update_requested.
    def on_expense_updated(self, event):
        self.on_expense_update_requested(event)

    def _apply_debit(self, event, *, reverse_previous):
        data = event['data']
        user_id = event['user_id']
        expense_id = int(data['expense_id'])
        wallet_id = int(data.get('wallet_id', data.get('new_wallet_id')))
        amount = self._amount(data.get('amount', data.get('new_amount')))
        previous = ExpenseDebit.objects.select_for_update().filter(
            user_id=user_id, expense_id=expense_id,
        ).first()

        if previous and previous.status == 'DELETED':
            return
        if previous and not reverse_previous:
            if previous.status == 'DEBITED':
                publish('wallet.debited', {
                    'expense_id': expense_id,
                    'wallet_id': previous.wallet_id,
                    'amount': previous.amount,
                }, user_id=user_id)
            return
        if reverse_previous and (previous is None or previous.status != 'DEBITED'):
            self._reject(user_id, expense_id, 'No active debit exists for this expense.')
            return

        wallet_ids = {wallet_id}
        if previous is not None:
            wallet_ids.add(previous.wallet_id)
        locked_wallets = {
            wallet.pk: wallet
            for wallet in Wallet.objects.select_for_update().filter(
                user_id=user_id, pk__in=sorted(wallet_ids),
            ).order_by('pk')
        }
        target = locked_wallets.get(wallet_id)
        old_wallet = locked_wallets.get(previous.wallet_id) if previous is not None else None

        if reverse_previous and old_wallet is None:
            self._reject(user_id, expense_id, 'The original wallet no longer exists.')
            return

        if reverse_previous:
            old_wallet.balance += previous.amount
            LedgerEntry.objects.create(
                wallet=old_wallet,
                user_id=user_id,
                kind=LedgerEntry.EXPENSE_REVERSAL,
                amount=previous.amount,
                balance_after=old_wallet.balance,
                description=f'Reverse expense #{expense_id} before update',
                source_key=f'expense:{user_id}:{expense_id}:{event["event_id"]}:reverse',
            )

        if target is None or target.archived:
            if reverse_previous:
                old_wallet.save(update_fields=['balance', 'updated_at'])
                previous.status = 'REVERSED'
                previous.save(update_fields=['status', 'updated_at'])
            self._reject(user_id, expense_id, 'Wallet does not exist.')
            return
        if target.balance < amount:
            if reverse_previous:
                if old_wallet.pk != target.pk:
                    old_wallet.save(update_fields=['balance', 'updated_at'])
                target.save(update_fields=['balance', 'updated_at'])
                previous.status = 'REVERSED'
                previous.save(update_fields=['status', 'updated_at'])
            self._reject(
                user_id,
                expense_id,
                'Insufficient wallet balance.',
                target,
                amount,
                balance_override=target.balance,
            )
            return

        target.balance -= amount
        if reverse_previous and old_wallet.pk != target.pk:
            old_wallet.save(update_fields=['balance', 'updated_at'])
        target.save(update_fields=['balance', 'updated_at'])

        if previous is None:
            previous = ExpenseDebit.objects.create(
                user_id=user_id, expense_id=expense_id, wallet=target, amount=amount,
            )
        else:
            previous.wallet = target
            previous.amount = amount
            previous.status = 'DEBITED'
            previous.save(update_fields=['wallet', 'amount', 'status', 'updated_at'])

        LedgerEntry.objects.create(
            wallet=target,
            user_id=user_id,
            kind=LedgerEntry.EXPENSE,
            amount=-amount,
            balance_after=target.balance,
            description=f'Expense #{expense_id}',
            source_key=f'expense:{user_id}:{expense_id}:{event["event_id"]}:debit',
        )
        if reverse_previous:
            publish('wallet.expense_updated', {
                'expense_id': expense_id,
                'wallet_id': target.pk,
                'amount': amount,
            }, user_id=user_id)
        else:
            publish('wallet.debited', {
                'expense_id': expense_id,
                'wallet_id': target.pk,
                'amount': amount,
            }, user_id=user_id)

    def on_expense_delete_requested(self, event):
        self.on_expense_deleted(event)

    def on_expense_deleted(self, event):
        user_id = event['user_id']
        expense_id = int(event['data']['expense_id'])
        debit = ExpenseDebit.objects.select_for_update().filter(
            user_id=user_id, expense_id=expense_id,
        ).first()
        if debit is None:
            ExpenseDebit.objects.get_or_create(
                user_id=user_id,
                expense_id=expense_id,
                defaults={'wallet': None, 'amount': 0, 'status': 'DELETED'},
            )
            return
        if debit.status == 'DELETED':
            publish('wallet.refunded', {
                'expense_id': expense_id,
                'wallet_id': debit.wallet_id,
                'amount': debit.amount,
            }, user_id=user_id)
            return
        if debit.status != 'DEBITED' or debit.wallet_id is None:
            return

        wallet = Wallet.objects.select_for_update().get(pk=debit.wallet_id, user_id=user_id)
        wallet.balance += debit.amount
        wallet.save(update_fields=['balance', 'updated_at'])
        LedgerEntry.objects.create(
            wallet=wallet,
            user_id=user_id,
            kind=LedgerEntry.EXPENSE_REVERSAL,
            amount=debit.amount,
            balance_after=wallet.balance,
            description=f'Reverse deleted expense #{expense_id}',
            source_key=f'expense:{user_id}:{expense_id}:{event["event_id"]}:delete',
        )
        debit.status = 'DELETED'
        debit.save(update_fields=['status', 'updated_at'])
        publish('wallet.refunded', {
            'expense_id': expense_id,
            'wallet_id': wallet.pk,
            'amount': debit.amount,
        }, user_id=user_id)
