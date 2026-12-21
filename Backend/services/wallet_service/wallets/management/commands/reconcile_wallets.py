import uuid

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.db.models import Sum

from wallets.models import LedgerEntry, Wallet


class Command(BaseCommand):
    help = 'Compare each wallet balance with its immutable ledger. Add --repair to append correcting entries.'

    def add_arguments(self, parser):
        parser.add_argument('--repair', action='store_true', help='Append a reconciliation ledger entry for each mismatch.')

    def handle(self, *args, repair, **options):
        mismatches = []
        for wallet_id in Wallet.objects.order_by('id').values_list('id', flat=True).iterator():
            with transaction.atomic():
                wallet = Wallet.objects.select_for_update().get(pk=wallet_id)
                ledger_total = LedgerEntry.objects.filter(wallet=wallet).aggregate(total=Sum('amount'))['total'] or 0
                difference = wallet.balance - ledger_total
                if difference == 0:
                    continue
                mismatches.append((wallet.pk, ledger_total, wallet.balance, difference))
                if repair:
                    LedgerEntry.objects.create(
                        wallet=wallet,
                        user_id=wallet.user_id,
                        kind=LedgerEntry.RECONCILIATION,
                        amount=difference,
                        balance_after=wallet.balance,
                        description='Balance reconciliation',
                        source_key=f'reconcile:{wallet.pk}:{uuid.uuid4()}',
                    )

        if not mismatches:
            self.stdout.write(self.style.SUCCESS('All wallet balances match their ledger.'))
            return

        for wallet_id, ledger_total, balance, difference in mismatches:
            self.stdout.write(
                f'wallet={wallet_id} ledger={ledger_total} balance={balance} difference={difference}'
            )
        if repair:
            self.stdout.write(self.style.SUCCESS(f'Repaired {len(mismatches)} wallet(s) with immutable ledger entries.'))
        else:
            raise CommandError(f'Found {len(mismatches)} wallet balance mismatch(es). Re-run with --repair to append corrections.')
