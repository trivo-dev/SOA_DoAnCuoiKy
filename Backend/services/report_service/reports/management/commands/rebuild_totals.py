from django.core.management.base import BaseCommand
from django.db import transaction
from django.db.models import Count, Sum

from reports.models import DailyTotal, ExpenseContribution


class Command(BaseCommand):
    help = 'Rebuild daily and category totals from the latest known expense snapshots.'

    def handle(self, *args, **options):
        with transaction.atomic():
            DailyTotal.objects.all().delete()
            aggregates = (
                ExpenseContribution.objects.filter(active=True)
                .values('user_id', 'day', 'category_id', 'category_name')
                .annotate(amount=Sum('amount'), expense_count=Count('id'))
            )
            DailyTotal.objects.bulk_create([
                DailyTotal(
                    user_id=row['user_id'], day=row['day'], category_id=row['category_id'],
                    category_name=row['category_name'], amount=row['amount'], expense_count=row['expense_count'],
                )
                for row in aggregates
            ])
            count = ExpenseContribution.objects.filter(active=True).count()
        self.stdout.write(self.style.SUCCESS(f'Rebuilt totals from {count} expenses.'))
