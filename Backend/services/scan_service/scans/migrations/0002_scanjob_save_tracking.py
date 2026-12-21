from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('scans', '0001_initial')]

    operations = [
        migrations.AddField(
            model_name='scanjob',
            name='save_tracking',
            field=models.BooleanField(default=False),
        ),
    ]
