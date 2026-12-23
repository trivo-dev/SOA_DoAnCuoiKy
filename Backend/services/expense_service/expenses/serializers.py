from rest_framework import serializers

from expenses.models import Category, Expense


class CategorySerializer(serializers.ModelSerializer):
    class Meta:
        model = Category
        fields = ['id', 'name', 'slug', 'icon', 'color', 'is_default', 'created_at']
        read_only_fields = ['id', 'is_default', 'created_at']

    def validate_color(self, value):
        if not value.startswith('#') or len(value) != 7:
            raise serializers.ValidationError('Màu cần có định dạng #RRGGBB.')
        try:
            int(value[1:], 16)
        except ValueError as error:
            raise serializers.ValidationError('Màu cần có định dạng #RRGGBB.') from error
        return value.upper()


class ExpenseSerializer(serializers.ModelSerializer):
    category_name = serializers.CharField(source='category.name', read_only=True)
    scan_job_id = serializers.IntegerField(required=False, allow_null=True)
    client_request_id = serializers.CharField(required=False, allow_null=True, max_length=64)

    class Meta:
        model = Expense
        fields = [
            'id', 'wallet_id', 'category', 'category_name', 'amount', 'spent_at', 'merchant', 'note',
            'receipt_image_path', 'status', 'pending_action', 'rejection_reason', 'last_operation_error',
            'scan_job_id', 'client_request_id', 'created_at', 'updated_at',
        ]
        read_only_fields = [
            'id', 'status', 'pending_action', 'rejection_reason', 'last_operation_error',
            'created_at', 'updated_at',
        ]

    def validate_category(self, value):
        if not Category.objects.filter(pk=value.pk).exists():
            raise serializers.ValidationError('Danh mục không tồn tại.')
        return value

    def validate_amount(self, value):
        if value <= 0 or value != int(value):
            raise serializers.ValidationError('Số tiền phải là VND nguyên lớn hơn 0.')
        return value

    def validate_wallet_id(self, value):
        if value <= 0:
            raise serializers.ValidationError('Ví không hợp lệ.')
        return value

    def validate_merchant(self, value):
        return value.strip()

    def validate_note(self, value):
        return value.strip()

    def validate_receipt_image_path(self, value):
        return value.strip()
