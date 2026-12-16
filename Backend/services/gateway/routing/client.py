"""Gọi service phía sau gateway: tra địa chỉ qua registry rồi gửi request HTTP."""

import requests
from django.conf import settings

from soa_common.messaging.context import request_id_var
from soa_common.registry_client import discover
from soa_common.request_id import REQUEST_ID_HEADER

# Chỉ chuyển tiếp các header cần thiết, không làm lộ header nội bộ của client
FORWARDED_REQUEST_HEADERS = ['Authorization', 'Content-Type', 'Accept', 'Accept-Language']


def call_service(service_name, method, full_path, request=None, body=None, timeout=None):
    """Gửi request tới service. Ném ServiceUnavailable hoặc requests.RequestException khi lỗi."""
    base_url = discover(service_name)
    headers = {}
    if request is not None:
        headers = {name: request.headers[name] for name in FORWARDED_REQUEST_HEADERS if name in request.headers}
        # Service phía sau tạo URL (ví dụ link ảnh) theo địa chỉ gateway thay vì địa chỉ nội bộ
        headers['X-Forwarded-Host'] = request.get_host()
        # IP thật của client, để service phía sau giới hạn tần suất theo người dùng chứ không theo gateway
        headers['X-Forwarded-For'] = request.META.get('REMOTE_ADDR', '')
    if request_id_var.get():
        # Giá trị do RequestIdMiddleware kiểm tra hoặc sinh ra, không lấy thẳng từ header của client
        headers[REQUEST_ID_HEADER] = request_id_var.get()
    return requests.request(
        method,
        f'{base_url}{full_path}',
        data=body,
        headers=headers,
        timeout=timeout or settings.GATEWAY_TIMEOUT_SECONDS,
        allow_redirects=False,
    )
