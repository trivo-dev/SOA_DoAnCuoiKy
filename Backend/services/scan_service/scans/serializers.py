from rest_framework import serializers

from scans.models import ScanJob


class ScanCreateSerializer(serializers.Serializer):
    receipt_id = serializers.IntegerField(min_value=1)


class ScanJobSerializer(serializers.ModelSerializer):
    class Meta:
        model = ScanJob
        fields = [
            'id', 'receipt_id', 'save_tracking', 'status', 'merchant', 'total_amount', 'confidence', 'needs_review', 'error',
            'created_at', 'updated_at', 'finished_at',
        ]
        read_only_fields = fields


class ScanFeedbackSerializer(serializers.Serializer):
    total_amount = serializers.IntegerField(min_value=1)
