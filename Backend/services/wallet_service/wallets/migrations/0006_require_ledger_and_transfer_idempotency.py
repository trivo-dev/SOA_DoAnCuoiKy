from django.db import migrations, models


def backfill_keys(apps, schema_editor):
    LedgerEntry = apps.get_model('wallets', 'LedgerEntry')
    Transfer = apps.get_model('wallets', 'Transfer')
    for entry_id in LedgerEntry.objects.filter(source_key__isnull=True).values_list('pk', flat=True):
        LedgerEntry.objects.filter(pk=entry_id).update(source_key=f'legacy-ledger:{entry_id}')
    for transfer_id in Transfer.objects.filter(idempotency_key__isnull=True).values_list('pk', flat=True):
        Transfer.objects.filter(pk=transfer_id).update(idempotency_key=f'legacy-transfer:{transfer_id}')


class Migration(migrations.Migration):
    dependencies = [('wallets', '0005_expense_debit_tombstone')]
    operations = [
        migrations.RunPython(backfill_keys, migrations.RunPython.noop),
        migrations.AlterField(model_name='ledgerentry', name='source_key', field=models.CharField(max_length=140, unique=True)),
        migrations.AlterField(model_name='transfer', name='idempotency_key', field=models.CharField(max_length=100)),
    ]
