from rest_framework import serializers
from wallets.models import Income, LedgerEntry, Transfer, Wallet


class WalletSerializer(serializers.ModelSerializer):
    class Meta:
        model = Wallet
        fields = ['id', 'name', 'type', 'balance', 'note', 'connection_provider',
                  'connection_identifier', 'is_demo_connection', 'is_default', 'created_at', 'updated_at']
        read_only_fields = ['id', 'balance', 'connection_provider', 'connection_identifier',
                            'is_demo_connection', 'is_default', 'created_at', 'updated_at']


class WalletCreateSerializer(serializers.ModelSerializer):
    opening_balance = serializers.IntegerField(min_value=0, required=False, default=0, write_only=True)
    connection_provider = serializers.CharField(max_length=40, required=False, allow_blank=True, default='')
    connection_identifier = serializers.CharField(max_length=80, required=False, allow_blank=True, default='')
    is_demo_connection = serializers.BooleanField(required=False, default=False)

    class Meta:
        model = Wallet
        fields = ['id', 'name', 'type', 'note', 'opening_balance', 'connection_provider',
                  'connection_identifier', 'is_demo_connection']
        read_only_fields = ['id']


class IncomeSerializer(serializers.Serializer):
    wallet_id = serializers.IntegerField(min_value=1)
    amount = serializers.IntegerField(min_value=1)
    description = serializers.CharField(max_length=240, required=False, allow_blank=True, default='')
    idempotency_key = serializers.CharField(max_length=100, allow_blank=False)


class IncomeUpdateSerializer(serializers.Serializer):
    wallet_id = serializers.IntegerField(min_value=1, required=False)
    amount = serializers.IntegerField(min_value=1, required=False)
    description = serializers.CharField(max_length=240, allow_blank=True, required=False)
    created_at = serializers.DateTimeField(required=False)

    def validate(self, attrs):
        if not attrs:
            raise serializers.ValidationError('Cần có ít nhất một thông tin để cập nhật.')
        return attrs


class OpeningBalanceUpdateSerializer(serializers.Serializer):
    name = serializers.CharField(max_length=100, required=False, allow_blank=False)
    amount = serializers.IntegerField(min_value=1, required=False)
    created_at = serializers.DateTimeField(required=False)

    def validate(self, attrs):
        if not attrs:
            raise serializers.ValidationError('Cần có ít nhất một thông tin để cập nhật.')
        return attrs


class IncomeReadSerializer(serializers.ModelSerializer):
    wallet_id = serializers.IntegerField(read_only=True)

    class Meta:
        model = Income
        fields = ['id', 'wallet_id', 'amount', 'description', 'created_at']


class TransferSerializer(serializers.Serializer):
    source_wallet_id = serializers.IntegerField(min_value=1)
    destination_wallet_id = serializers.IntegerField(min_value=1)
    recipient_user_id = serializers.IntegerField(min_value=1, required=False)
    amount = serializers.IntegerField(min_value=1)
    note = serializers.CharField(max_length=240, required=False, allow_blank=True, default='')
    sender_name = serializers.CharField(max_length=120, required=False, allow_blank=True, default='')
    recipient_name = serializers.CharField(max_length=120, required=False, allow_blank=True, default='')
    idempotency_key = serializers.CharField(max_length=100, allow_blank=False)


class LedgerSerializer(serializers.ModelSerializer):
    wallet_id = serializers.IntegerField(read_only=True)

    class Meta:
        model = LedgerEntry
        fields = ['id', 'wallet_id', 'kind', 'amount', 'balance_after', 'description', 'transfer_id', 'source_key', 'created_at']


class TransferReadSerializer(serializers.ModelSerializer):
    source_wallet_id = serializers.IntegerField(source='source_id', read_only=True)
    destination_wallet_id = serializers.IntegerField(source='destination_id', read_only=True)

    class Meta:
        model = Transfer
        fields = ['id', 'source_wallet_id', 'destination_wallet_id', 'recipient_user_id', 'amount', 'note', 'status', 'created_at']
