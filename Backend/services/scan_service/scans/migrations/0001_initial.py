from django.db import migrations, models


class Migration(migrations.Migration):
    initial = True
    dependencies = []
    operations = [
        migrations.CreateModel(
            name='MerchantCategory',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('user_id', models.PositiveBigIntegerField(db_index=True)),
                ('merchant_key', models.CharField(max_length=180)),
                ('merchant_name', models.CharField(max_length=160)),
                ('category_slug', models.SlugField(max_length=40)),
                ('usage_count', models.PositiveIntegerField(default=1)),
                ('updated_at', models.DateTimeField(auto_now=True)),
            ],
            options={'ordering': ['-usage_count', 'merchant_key']},
        ),
        migrations.CreateModel(
            name='ScanJob',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('user_id', models.PositiveBigIntegerField(db_index=True)),
                ('receipt_id', models.PositiveBigIntegerField(db_index=True)),
                ('image_key', models.CharField(max_length=512)),
                ('status', models.CharField(choices=[('queued', 'Đang chờ'), ('processing', 'Đang đọc hóa đơn'), ('completed', 'Đã đọc xong'), ('failed', 'Đọc thất bại')], db_index=True, default='queued', max_length=16)),
                ('merchant', models.CharField(blank=True, max_length=160)),
                ('total_amount', models.PositiveBigIntegerField(blank=True, null=True)),
                ('spent_at', models.DateField(blank=True, null=True)),
                ('category_slug', models.SlugField(blank=True, max_length=40)),
                ('confidence', models.JSONField(blank=True, default=dict)),
                ('needs_review', models.JSONField(blank=True, default=list)),
                ('raw_text', models.JSONField(blank=True, default=list)),
                ('error', models.CharField(blank=True, max_length=500)),
                ('created_at', models.DateTimeField(auto_now_add=True)),
                ('updated_at', models.DateTimeField(auto_now=True)),
                ('finished_at', models.DateTimeField(blank=True, null=True)),
            ],
            options={'ordering': ['-created_at', '-id']},
        ),
        migrations.AddConstraint(
            model_name='merchantcategory',
            constraint=models.UniqueConstraint(fields=('user_id', 'merchant_key'), name='scan_user_merchant_unique'),
        ),
        migrations.AddIndex(
            model_name='scanjob',
            index=models.Index(fields=['status', 'created_at'], name='scan_status_created_idx'),
        ),
    ]
