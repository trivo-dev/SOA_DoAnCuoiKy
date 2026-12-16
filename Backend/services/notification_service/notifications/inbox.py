"""Tạo thông báo cho người dùng: kiểm tra cài đặt, chống báo lặp, lưu hộp thư rồi đẩy tới điện thoại."""

from decimal import ROUND_HALF_UP, Decimal
from functools import partial

from django.db import transaction

from notifications.models import Notification, ReminderSetting, SentMarker
from notifications.push import send_push


def format_vnd(amount):
    """1250000 -> '1.250.000 đ'."""
    rounded = Decimal(str(amount)).quantize(Decimal(1), rounding=ROUND_HALF_UP)
    return f'{rounded:,}'.replace(',', '.') + ' đ'


def notify(user_id, kind, key, *, title, body, data):
    """Lưu thông báo và đẩy tới thiết bị sau khi giao dịch commit.

    `key` định danh sự việc trong phạm vi (user_id, kind). Trả về None nếu loại này bị người dùng tắt
    hoặc sự việc đã được báo trước đó.
    """
    setting = ReminderSetting.objects.filter(user_id=user_id).first()
    if setting and kind in setting.disabled_kinds:
        return None

    with transaction.atomic():
        _, created = SentMarker.objects.get_or_create(user_id=user_id, kind=kind, key=key)
        if not created:
            return None
        notification = Notification.objects.create(user_id=user_id, kind=kind, title=title, body=body, data=data)
        # Gọi FCM ngoài giao dịch; robust để lỗi gửi không làm sự kiện bị coi là xử lý thất bại
        transaction.on_commit(partial(send_push, notification), robust=True)
    return notification
