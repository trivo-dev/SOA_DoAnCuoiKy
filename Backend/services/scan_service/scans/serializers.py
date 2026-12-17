from rest_framework import serializers

from scans.models import ScanJob

VALID_CATEGORY_SLUGS = {'food', 'transport', 'shopping', 'bills', 'entertainment', 'health', 'other'}


class ScanCreateSerializer(serializers.Serializer):
    receipt_id = serializers.IntegerField(min_value=1)


class ScanJobSerializer(serializers.ModelSerializer):
    class Meta:
        model = ScanJob
        fields = [
            'id', 'receipt_id', 'status', 'merchant', 'total_amount', 'spent_at',
            'category_slug', 'confidence', 'needs_review', 'raw_text', 'error',
            'created_at', 'updated_at', 'finished_at',
        ]
        read_only_fields = fields


class ScanFeedbackSerializer(serializers.Serializer):
    merchant = serializers.CharField(max_length=160, required=False, allow_blank=True)
    total_amount = serializers.IntegerField(min_value=1, required=False)
    spent_at = serializers.DateField(required=False)
    category_slug = serializers.SlugField(max_length=40, required=False)

    def validate_category_slug(self, value):
        if value not in VALID_CATEGORY_SLUGS:
            raise serializers.ValidationError('Danh mục không hợp lệ.')
        return value
