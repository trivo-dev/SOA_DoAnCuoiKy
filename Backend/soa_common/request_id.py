"""Truy vết một yêu cầu qua nhiều service bằng X-Request-Id (FR-14, NFR-14)."""

import logging
import re
import time
import uuid

from django.conf import settings

from soa_common.messaging.context import request_id_var

REQUEST_ID_HEADER = 'X-Request-Id'
# Giá trị do client gửi sẽ được ghi vào log và sự kiện, nên chỉ nhận ký tự an toàn và độ dài hợp lý
VALID_REQUEST_ID = re.compile(r'[A-Za-z0-9._-]{1,100}')

logger = logging.getLogger('soa_common.request')


class RequestIdMiddleware:
    """Giữ X-Request-Id client gửi lên hoặc sinh mới, đặt vào request_id_var và trả lại trong response.

    Trong lúc xử lý request, publish() và mọi dòng log tự lấy giá trị này từ request_id_var.
    """

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        request_id = request.headers.get(REQUEST_ID_HEADER, '')
        if not VALID_REQUEST_ID.fullmatch(request_id):
            request_id = uuid.uuid4().hex

        token = request_id_var.set(request_id)
        started_at = time.monotonic()
        try:
            response = self.get_response(request)
            response[REQUEST_ID_HEADER] = request_id
            if request.path != '/health/':  # healthcheck gọi liên tục, không ghi để log dễ đọc
                duration_ms = (time.monotonic() - started_at) * 1000
                logger.info('%s %s -> %s (%.0f ms)', request.method, request.path, response.status_code, duration_ms)
            return response
        finally:
            request_id_var.reset(token)


class RequestIdLogFilter(logging.Filter):
    """Gắn tên service và request_id vào mọi log record để định dạng log dùng được."""

    def filter(self, record):
        record.service = getattr(settings, 'SERVICE_NAME', '-')
        record.request_id = request_id_var.get() or '-'
        return True
