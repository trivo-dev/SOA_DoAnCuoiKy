from django.db import migrations, models


NOTIFICATION_KINDS = [
    ('budget_threshold', 'Cảnh báo ngân sách'),
    ('scan_completed', 'Đọc hóa đơn xong'),
    ('scan_failed', 'Đọc hóa đơn thất bại'),
    ('expense_rejected', 'Khoản chi bị từ chối'),
    ('wallet_negative', 'Ví bị âm'),
    ('wallet_transfer', 'Chuyển tiền'),
    ('reminder', 'Nhắc ghi chép'),
]


class Migration(migrations.Migration):
    dependencies = [('notifications', '0001_initial')]

    operations = [
        migrations.AlterField(
            model_name='notification',
            name='kind',
            field=models.CharField(choices=NOTIFICATION_KINDS, max_length=30),
        ),
        migrations.AlterField(
            model_name='sentmarker',
            name='kind',
            field=models.CharField(choices=NOTIFICATION_KINDS, max_length=30),
        ),
    ]
