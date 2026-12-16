"""Nhắc ghi chép hằng ngày (FR-45, BR-10)."""

import logging

from django.utils import timezone

from notifications.inbox import notify
from notifications.models import Device, LastExpenseDay, NotificationKind, ReminderSetting, SentMarker

logger = logging.getLogger(__name__)


def send_due_reminders():
    """Nhắc người dùng đã tới giờ mà hôm nay chưa có khoản chi. Gọi lặp lại bao nhiêu lần cũng chỉ nhắc một lần/ngày.

    Chỉ xét người dùng có thiết bị đăng ký: không có thiết bị thì không có nơi nhận lời nhắc.
    """
    now = timezone.localtime()
    today = now.date()
    user_ids = (
        Device.objects.exclude(user_id__in=LastExpenseDay.objects.filter(day=today).values('user_id'))
        .exclude(
            user_id__in=SentMarker.objects.filter(kind=NotificationKind.REMINDER, key=str(today)).values('user_id')
        )
        .order_by('user_id')
        .values_list('user_id', flat=True)
        .distinct()
    )
    settings_by_user = {setting.user_id: setting for setting in ReminderSetting.objects.filter(user_id__in=user_ids)}

    sent = 0
    for user_id in user_ids:
        setting = settings_by_user.get(user_id) or ReminderSetting(user_id=user_id)
        if not setting.enabled or now.time() < setting.remind_at:
            continue
        try:
            notification = notify(
                user_id,
                NotificationKind.REMINDER,
                str(today),
                title='Hôm nay bạn đã chi gì chưa?',
                body='Bạn chưa ghi khoản chi nào hôm nay. Dành một phút ghi lại để sổ luôn đầy đủ nhé.',
                data={'screen': 'add_expense'},
            )
        except Exception:  # noqa: BLE001 - lỗi của một người dùng không được chặn những người còn lại
            logger.exception('Không nhắc được user %s', user_id)
            continue
        sent += notification is not None
    return sent
