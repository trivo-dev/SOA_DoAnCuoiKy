from django.db import migrations, models
import django.db.models.deletion


def set_transfer_recipients(apps, schema_editor):
    Transfer = apps.get_model('wallets', 'Transfer')
    Transfer.objects.filter(recipient_user_id__isnull=True).update(recipient_user_id=models.F('user_id'))


class Migration(migrations.Migration):
    dependencies = [('wallets', '0003_demo_connection')]
    operations = [
        migrations.AddField(model_name='wallet', name='is_default', field=models.BooleanField(default=False)),
        migrations.AddConstraint(model_name='wallet', constraint=models.UniqueConstraint(
            condition=models.Q(is_default=True), fields=('user_id',), name='wallet_one_default_per_user')),
        migrations.CreateModel(name='Income', fields=[
            ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
            ('user_id', models.PositiveBigIntegerField(db_index=True)), ('amount', models.PositiveBigIntegerField()),
            ('description', models.CharField(blank=True, max_length=240)), ('idempotency_key', models.CharField(max_length=100)),
            ('created_at', models.DateTimeField(auto_now_add=True)),
            ('wallet', models.ForeignKey(on_delete=django.db.models.deletion.PROTECT, related_name='incomes', to='wallets.wallet')),
        ], options={'ordering': ['-created_at']}),
        migrations.AddConstraint(model_name='income', constraint=models.UniqueConstraint(
            fields=('user_id', 'idempotency_key'), name='wallet_income_idempotency')),
        migrations.AddField(model_name='ledgerentry', name='source_key',
            field=models.CharField(blank=True, max_length=140, null=True, unique=True)),
        migrations.AlterField(model_name='ledgerentry', name='kind', field=models.CharField(
            choices=[('INCOME', 'INCOME'), ('OPENING', 'OPENING'), ('TRANSFER_IN', 'TRANSFER_IN'),
                ('TRANSFER_OUT', 'TRANSFER_OUT'), ('ADJUSTMENT', 'ADJUSTMENT'), ('EXPENSE', 'EXPENSE'),
                ('REFUND', 'REFUND'), ('EXPENSE_REVERSAL', 'EXPENSE_REVERSAL'),
                ('RECONCILIATION', 'RECONCILIATION')], max_length=20)),
        migrations.AddField(model_name='transfer', name='recipient_user_id',
            field=models.PositiveBigIntegerField(db_index=True, null=True)),
        migrations.RunPython(set_transfer_recipients, migrations.RunPython.noop),
        migrations.AlterField(model_name='transfer', name='recipient_user_id',
            field=models.PositiveBigIntegerField(db_index=True)),
    ]
