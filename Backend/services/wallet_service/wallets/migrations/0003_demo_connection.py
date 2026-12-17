from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('wallets', '0002_expense_debit')]
    operations = [
        migrations.AddField(model_name='wallet', name='connection_provider', field=models.CharField(blank=True, max_length=40)),
        migrations.AddField(model_name='wallet', name='connection_identifier', field=models.CharField(blank=True, max_length=80)),
        migrations.AddField(model_name='wallet', name='is_demo_connection', field=models.BooleanField(default=False)),
    ]
