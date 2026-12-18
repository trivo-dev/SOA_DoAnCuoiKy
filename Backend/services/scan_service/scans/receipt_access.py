"""Receipt-service ownership check and safe path mapping for the shared media volume."""

from pathlib import Path, PurePosixPath
from urllib.parse import unquote, urlsplit

import requests
from django.conf import settings
from rest_framework.exceptions import APIException, ValidationError


class ReceiptServiceUnavailable(APIException):
    status_code = 503
    default_detail = 'Không kết nối được receipt-service để xác minh hóa đơn.'
    default_code = 'receipt_service_unavailable'


def get_receipt_image_key(receipt_id, user_id, authorization):
    if not authorization:
        raise ValidationError({'detail': 'Thiếu thông tin xác thực để lấy hóa đơn.'})
    url = f'{settings.RECEIPT_SERVICE_URL}/api/receipts/{receipt_id}/'
    try:
        response = requests.get(url, headers={'Authorization': authorization}, timeout=(3, 10))
    except requests.RequestException as error:
        raise ReceiptServiceUnavailable() from error
    if response.status_code == 404:
        raise ValidationError({'receipt_id': 'Không tìm thấy hóa đơn của người dùng này.'})
    if response.status_code in (401, 403):
        raise ValidationError({'detail': 'Receipt-service từ chối xác thực người dùng.'})
    if response.status_code >= 500:
        raise ReceiptServiceUnavailable()
    if response.status_code != 200:
        raise ValidationError({'receipt_id': 'Không lấy được thông tin hóa đơn.'})

    try:
        image_url = response.json()['image']
        image_path = unquote(urlsplit(image_url).path).lstrip('/')
        if image_path.startswith('media/'):
            image_path = image_path[len('media/'):]
        pure_path = PurePosixPath(image_path)
    except (KeyError, TypeError, ValueError) as error:
        raise ValidationError({'receipt_id': 'Đường dẫn ảnh hóa đơn không hợp lệ.'}) from error

    expected_prefix = f'receipts/{user_id}/'
    if pure_path.is_absolute() or '..' in pure_path.parts or not image_path.startswith(expected_prefix):
        raise ValidationError({'receipt_id': 'Ảnh hóa đơn không thuộc người dùng này.'})

    root = Path(settings.RECEIPT_MEDIA_ROOT).resolve()
    local_path = (root / Path(*pure_path.parts)).resolve()
    if root not in local_path.parents or not local_path.is_file():
        raise ValidationError({'receipt_id': 'Không tìm thấy file ảnh trong kho hóa đơn.'})
    return pure_path.as_posix()
