from rest_framework import serializers

from notifications.models import MUTABLE_KINDS, Device, Notification, ReminderSetting


class DeviceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Device
        fields = ['fcm_token', 'platform', 'last_seen']
        read_only_fields = ['last_seen']
        # Cho phép POST lại token đã có để cập nhật (upsert)
        extra_kwargs = {'fcm_token': {'validators': []}}


class NotificationSerializer(serializers.ModelSerializer):
    class Meta:
        model = Notification
        fields = ['id', 'kind', 'title', 'body', 'data', 'read_at', 'created_at']
        read_only_fields = fields


class UnreadCountSerializer(serializers.Serializer):
    unread = serializers.IntegerField()


class ReadAllSerializer(serializers.Serializer):
    updated = serializers.IntegerField()


class ReminderSettingSerializer(serializers.ModelSerializer):
    remind_at = serializers.TimeField(format='%H:%M', input_formats=['%H:%M', '%H:%M:%S'], required=False)
    disabled_kinds = serializers.ListField(
        child=serializers.ChoiceField(choices=[(kind.value, kind.label) for kind in MUTABLE_KINDS]), required=False
    )

    class Meta:
        model = ReminderSetting
        fields = ['enabled', 'remind_at', 'disabled_kinds']

    def validate_disabled_kinds(self, value):
        return sorted(set(value))
