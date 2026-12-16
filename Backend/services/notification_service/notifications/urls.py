from django.urls import path
from rest_framework.routers import DefaultRouter

from notifications.views import DeviceViewSet, NotificationViewSet, ReminderSettingView

router = DefaultRouter()
router.register('devices', DeviceViewSet, basename='device')
router.register('notifications', NotificationViewSet, basename='notification')

urlpatterns = [
    *router.urls,
    path('reminder-settings/', ReminderSettingView.as_view(), name='reminder-settings'),
]
