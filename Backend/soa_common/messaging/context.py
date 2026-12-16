"""Request ID của luồng xử lý hiện tại, để sự kiện phát ra mang cùng X-Request-Id (FR-14)."""

from contextvars import ContextVar

request_id_var = ContextVar('request_id', default=None)