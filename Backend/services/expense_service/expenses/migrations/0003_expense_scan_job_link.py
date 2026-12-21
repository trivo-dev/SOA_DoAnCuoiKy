from django.db import migrations, models
from django.db.models import Q


class Migration(migrations.Migration):
    dependencies = [
        ('expenses', '0002_default_categories'),
    ]

    operations = [
        migrations.AddField(
            model_name='expense',
            name='scan_job_id',
            field=models.PositiveBigIntegerField(blank=True, db_index=True, null=True),
        ),
        migrations.AddConstraint(
            model_name='expense',
            constraint=models.UniqueConstraint(
                condition=Q(scan_job_id__isnull=False),
                fields=('user_id', 'scan_job_id'),
                name='expense_user_scan_unique',
            ),
        ),
    ]
