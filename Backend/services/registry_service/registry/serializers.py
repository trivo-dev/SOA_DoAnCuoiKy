from urllib.parse import urlsplit

from rest_framework import serializers

from registry.models import ServiceInstance


class ServiceUrlField(serializers.CharField):
    """URL nội bộ của service. URLField của DRF từ chối tên host một nhãn như http://auth-service:8001 trong Docker."""

    def to_internal_value(self, data):
        value = super().to_internal_value(data)
        try:
            parts = urlsplit(value)
            is_valid = parts.scheme in ('http', 'https') and bool(parts.hostname) and parts.port != 0
        except ValueError:
            is_valid = False
        if not is_valid or any(character.isspace() for character in value):
            raise serializers.ValidationError('URL không hợp lệ, cần có dạng http://host:port.')
        return value


class ServiceInstanceSerializer(serializers.ModelSerializer):
    base_url = ServiceUrlField(max_length=200)
    health_url = ServiceUrlField(max_length=200)
    contract_url = ServiceUrlField(max_length=200)
    status = serializers.SerializerMethodField()

    class Meta:
        model = ServiceInstance
        fields = [
            'name', 'version', 'base_url', 'health_url', 'contract_url', 'description',
            'registered_at', 'last_heartbeat', 'status',
        ]
        read_only_fields = ['registered_at', 'last_heartbeat', 'status']
        # Cho phép POST lại cùng tên để gia hạn heartbeat
        extra_kwargs = {'name': {'validators': []}}

    def get_status(self, instance) -> str:
        return 'UP' if instance.is_alive else 'DOWN'
