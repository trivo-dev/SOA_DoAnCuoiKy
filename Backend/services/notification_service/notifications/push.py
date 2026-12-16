"""Gửi thông báo đẩy qua Firebase Cloud Messaging."""

import logging

from firebase_admin import exceptions, messaging

from notifications.models import Device
from soa_common.firebase import FirebaseNotConfigured, get_firebase_app

logger = logging.getLogger(__name__)

MAX_TOKENS_PER_REQUEST = 500  # giới hạn của FCM


def send_push(notification):
    """Gửi tới mọi thiết bị của người nhận, xóa thiết bị có token đã hỏng. Trả về số thiết bị nhận được.

    Lỗi gửi không được ném ra ngoài: thông báo đã nằm trong hộp thư, đẩy tới điện thoại chỉ là phần thêm.
    """
    tokens = list(
        Device.objects.filter(user_id=notification.user_id).values_list('fcm_token', flat=True)[:MAX_TOKENS_PER_REQUEST]
    )
    if not tokens:
        return 0
    try:
        result = messaging.send_each_for_multicast(_build_message(notification, tokens), app=get_firebase_app())
    except FirebaseNotConfigured as error:
        logger.warning('Chưa cấu hình Firebase, không đẩy thông báo %s: %s', notification.pk, error)
        return 0
    except exceptions.FirebaseError as error:
        logger.warning('FCM từ chối thông báo %s: %r', notification.pk, error)
        return 0

    _remove_invalid_devices(tokens, result.responses)
    logger.info('Đã đẩy thông báo %s tới %s/%s thiết bị', notification.pk, result.success_count, len(tokens))
    return result.success_count


def _build_message(notification, tokens):
    # FCM chỉ nhận chuỗi trong data
    data = {key: str(value) for key, value in notification.data.items() if value is not None}
    return messaging.MulticastMessage(
        tokens=tokens,
        notification=messaging.Notification(title=notification.title, body=notification.body),
        data={**data, 'notification_id': str(notification.pk), 'kind': notification.kind},
        android=messaging.AndroidConfig(priority='high'),
    )


def _remove_invalid_devices(tokens, responses):
    invalid = [token for token, response in zip(tokens, responses) if _is_invalid_token(response.exception)]
    if invalid:
        Device.objects.filter(fcm_token__in=invalid).delete()
        logger.info('Đã xóa %s thiết bị có token không còn hợp lệ', len(invalid))


def _is_invalid_token(error):
    if isinstance(error, (messaging.UnregisteredError, messaging.SenderIdMismatchError)):
        return True
    # InvalidArgumentError còn xảy ra khi nội dung message sai, lúc đó token vẫn tốt và không được xóa
    return isinstance(error, exceptions.InvalidArgumentError) and 'registration token' in str(error).lower()
