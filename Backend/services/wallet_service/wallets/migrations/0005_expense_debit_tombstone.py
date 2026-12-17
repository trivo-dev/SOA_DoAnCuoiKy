from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    dependencies = [('wallets', '0004_income_ledger_and_default_wallet')]
    operations = [
        migrations.AlterField(model_name='expensedebit', name='wallet', field=models.ForeignKey(
            blank=True, null=True, on_delete=django.db.models.deletion.PROTECT,
            related_name='expense_debits', to='wallets.wallet')),
        migrations.AlterField(model_name='expensedebit', name='amount', field=models.PositiveBigIntegerField(default=0)),
    ]
