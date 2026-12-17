import uuid
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    initial = True
    dependencies = []
    operations = [
        migrations.CreateModel(name='Wallet', fields=[
            ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
            ('user_id', models.PositiveBigIntegerField(db_index=True)), ('name', models.CharField(max_length=100)),
            ('type', models.CharField(default='Khác', max_length=32)), ('balance', models.BigIntegerField(default=0)),
            ('note', models.CharField(blank=True, max_length=500)), ('archived', models.BooleanField(default=False)),
            ('created_at', models.DateTimeField(auto_now_add=True)), ('updated_at', models.DateTimeField(auto_now=True)),
        ], options={'ordering': ['created_at', 'id']}),
        migrations.CreateModel(name='Transfer', fields=[
            ('id', models.UUIDField(default=uuid.uuid4, editable=False, primary_key=True, serialize=False)),
            ('user_id', models.PositiveBigIntegerField(db_index=True)), ('amount', models.PositiveBigIntegerField()),
            ('note', models.CharField(blank=True, max_length=240)), ('status', models.CharField(default='COMPLETED', max_length=16)),
            ('idempotency_key', models.CharField(blank=True, max_length=100, null=True)),
            ('created_at', models.DateTimeField(auto_now_add=True)),
            ('destination', models.ForeignKey(on_delete=django.db.models.deletion.PROTECT, related_name='incoming_transfers', to='wallets.wallet')),
            ('source', models.ForeignKey(on_delete=django.db.models.deletion.PROTECT, related_name='outgoing_transfers', to='wallets.wallet')),
        ], options={'ordering': ['-created_at']}),
        migrations.CreateModel(name='LedgerEntry', fields=[
            ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
            ('user_id', models.PositiveBigIntegerField(db_index=True)),
            ('kind', models.CharField(choices=[('INCOME', 'INCOME'), ('OPENING', 'OPENING'), ('TRANSFER_IN', 'TRANSFER_IN'), ('TRANSFER_OUT', 'TRANSFER_OUT'), ('ADJUSTMENT', 'ADJUSTMENT')], max_length=20)),
            ('amount', models.BigIntegerField()), ('balance_after', models.BigIntegerField()),
            ('description', models.CharField(blank=True, max_length=240)), ('transfer_id', models.UUIDField(blank=True, db_index=True, null=True)),
            ('created_at', models.DateTimeField(auto_now_add=True, db_index=True)),
            ('wallet', models.ForeignKey(on_delete=django.db.models.deletion.PROTECT, related_name='ledger_entries', to='wallets.wallet')),
        ], options={'ordering': ['-created_at', '-id']}),
        migrations.AddConstraint(model_name='transfer', constraint=models.UniqueConstraint(fields=('user_id', 'idempotency_key'), name='wallet_transfer_idempotency')),
    ]
