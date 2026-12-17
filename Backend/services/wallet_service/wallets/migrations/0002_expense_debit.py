from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    dependencies = [
        ('wallets', '0001_initial'),
        ('soa_messaging', '0001_initial'),
    ]
    operations = [
        migrations.AlterField(
            model_name='ledgerentry', name='kind',
            field=models.CharField(choices=[('INCOME', 'INCOME'), ('OPENING', 'OPENING'),
                ('TRANSFER_IN', 'TRANSFER_IN'), ('TRANSFER_OUT', 'TRANSFER_OUT'), ('ADJUSTMENT', 'ADJUSTMENT'),
                ('EXPENSE', 'EXPENSE'), ('REFUND', 'REFUND')], max_length=20),
        ),
        migrations.CreateModel(name='ExpenseDebit', fields=[
            ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
            ('user_id', models.PositiveBigIntegerField(db_index=True)), ('expense_id', models.PositiveBigIntegerField()),
            ('amount', models.PositiveBigIntegerField()), ('status', models.CharField(default='DEBITED', max_length=16)),
            ('created_at', models.DateTimeField(auto_now_add=True)), ('updated_at', models.DateTimeField(auto_now=True)),
            ('wallet', models.ForeignKey(on_delete=django.db.models.deletion.PROTECT, related_name='expense_debits', to='wallets.wallet')),
        ]),
        migrations.AddConstraint(model_name='expensedebit', constraint=models.UniqueConstraint(fields=('user_id', 'expense_id'), name='wallet_expense_debit_unique')),
    ]
