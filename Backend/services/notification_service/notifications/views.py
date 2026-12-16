from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import generics, mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response

from notifications.models import Device, Notification, ReminderSetting
from notifications.serializers import (
    DeviceSerializer, NotificationSerializer, ReadAllSerializer, ReminderSettingSerializer, UnreadCountSerializer,
)


class DeviceViewSet(mixins.CreateModelMixin, mixins.DestroyModelMixin, viewsets.GenericViewSet):
    """Đăng ký và hủy thiết bị nhận thông báo đẩy (FR-42, FR-06)."""

    serializer_class = DeviceSerializer
    queryset = Device.objects.none()
    lookup_field = 'fcm_token'
    lookup_url_kwarg = 'token'
    lookup_value_regex = '[^/]+'  # token FCM có thể chứa dấu chấm và dấu hai chấm

    def get_queryset(self):
        return Device.objects.filter(user_id=self.request.user.id)

    def create(self, request, *args, **kwargs):
        """Đăng ký token. Token đã có thì cập nhật, kể cả khi điện thoại vừa chuyển sang tài khoản khác."""
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        device, created = Device.objects.update_or_create(
            fcm_token=serializer.validated_data['fcm_token'],
            defaults={
                'user_id': request.user.id,
                'platform': serializer.validated_data['platform'],
                'last_seen': timezone.now(),
            },
        )
        return Response(
            self.get_serializer(device).data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class NotificationPagination(PageNumberPagination):
    page_size = 20
    page_size_query_param = 'page_size'
    max_page_size = 100


class NotificationViewSet(mixins.ListModelMixin, viewsets.GenericViewSet):
    """Hộp thư thông báo trong 30 ngày gần nhất (FR-46)."""

    serializer_class = NotificationSerializer
    queryset = Notification.objects.none()
    pagination_class = NotificationPagination

    def get_queryset(self):
        return Notification.objects.recent().filter(user_id=self.request.user.id)

    @extend_schema(parameters=[
        OpenApiParameter('unread', OpenApiTypes.BOOL, description='true: chỉ thông báo chưa đọc, false: chỉ đã đọc'),
    ])
    def list(self, request, *args, **kwargs):
        return super().list(request, *args, **kwargs)

    def filter_queryset(self, queryset):
        unread = {'true': True, '1': True, 'false': False, '0': False}.get(
            self.request.query_params.get('unread', '').lower()
        )
        if self.action == 'list' and unread is not None:
            queryset = queryset.filter(read_at__isnull=unread)
        return queryset

    @extend_schema(request=None)
    @action(detail=True, methods=['post'])
    def read(self, request, pk=None):
        notification = self.get_object()
        if notification.read_at is None:
            notification.read_at = timezone.now()
            notification.save(update_fields=['read_at'])
        return Response(self.get_serializer(notification).data)

    @extend_schema(request=None, responses=ReadAllSerializer)
    @action(detail=False, methods=['post'], url_path='read-all')
    def read_all(self, request):
        updated = self.get_queryset().filter(read_at__isnull=True).update(read_at=timezone.now())
        return Response(ReadAllSerializer({'updated': updated}).data)

    @extend_schema(responses=UnreadCountSerializer)
    @action(detail=False, methods=['get'], url_path='unread-count', pagination_class=None)
    def unread_count(self, request):
        """Số thông báo chưa đọc, dùng cho huy hiệu trên app và /api/overview/ của gateway."""
        unread = self.get_queryset().filter(read_at__isnull=True).count()
        return Response(UnreadCountSerializer({'unread': unread}).data)


class ReminderSettingView(generics.RetrieveUpdateAPIView):
    """Cài đặt nhắc ghi chép và các loại thông báo bị tắt (FR-44)."""

    serializer_class = ReminderSettingSerializer
    http_method_names = ['get', 'put', 'head', 'options']

    def get_object(self):
        user_id = self.request.user.id
        # Chưa lưu lần nào thì trả giá trị mặc định, không ghi database khi chỉ đọc
        return ReminderSetting.objects.filter(user_id=user_id).first() or ReminderSetting(user_id=user_id)
