from django.db import migrations, models
from django.db.models import Q


class Migration(migrations.Migration):
    dependencies = [('expenses', '0003_expense_scan_job_link')]

    operations = [
        migrations.AddField(
            model_name='expense',
            name='client_request_id',
            field=models.CharField(blank=True, db_index=True, max_length=64, null=True),
        ),
        migrations.AddConstraint(
            model_name='expense',
            constraint=models.UniqueConstraint(
                condition=Q(client_request_id__isnull=False),
                fields=('user_id', 'client_request_id'),
                name='expense_user_request_unique',
            ),
        ),
    ]
