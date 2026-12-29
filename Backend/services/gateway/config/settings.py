"""API Gateway: điểm vào duy nhất của ứng dụng Flutter.

Gateway không có database và không giữ phiên đăng nhập (Statelessness). Nó tra địa chỉ service trong
registry (Discoverability), chuyển tiếp request (Abstraction) và ghép nhiều service thành API mới (Composability).
"""

import os
import sys
from pathlib import Path

from corsheaders.defaults import default_headers

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, MIDDLEWARE, REST_FRAMEWORK, env_bool  # noqa: E402

SERVICE_NAME = 'api-gateway'
SERVICE_DESCRIPTION = 'Điểm vào duy nhất: định tuyến request tới service và cung cấp API tổng hợp.'
SERVICE_PORT = int(os.environ.get('GATEWAY_PORT', '8000'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

INSTALLED_APPS = COMMON_APPS + ['corsheaders', 'routing']

MIDDLEWARE = ['corsheaders.middleware.CorsMiddleware', *MIDDLEWARE]

DATABASES = {}

# Bảng định tuyến: tiền tố URL -> tên service trong registry. Thêm service mới chỉ cần thêm một dòng ở đây.
GATEWAY_ROUTES = [
    ('api/auth/', 'auth-service'),
    ('api/receipts/', 'receipt-service'),
    ('media/', 'receipt-service'),
    ('api/expenses/', 'expense-service'),
    ('api/categories/', 'expense-service'),
    ('api/summary/', 'report-service'),
    ('api/budgets/', 'report-service'),
    ('api/wallets/', 'wallet-service'),
    ('api/incomes/', 'wallet-service'),
    ('api/transfers/', 'wallet-service'),
    ('api/scans/', 'scan-service'),
    ('api/chat/', 'rag-service'),
    ('api/notifications/', 'notification-service'),
    ('api/devices/', 'notification-service'),
    ('api/reminder-settings/', 'notification-service'),
]
GATEWAY_TIMEOUT_SECONDS = int(os.environ.get('GATEWAY_TIMEOUT_SECONDS', '20'))

# Các phần của /api/overview/ (FR-10): tên trường trong kết quả, service sở hữu và endpoint cung cấp dữ liệu.
# Endpoint của report-service và wallet-service là GIẢ ĐỊNH, sửa tại đây khi hai service đó chốt hợp đồng.
OVERVIEW_SOURCES = [
    ('receipts', 'receipt-service', '/api/receipts/stats/'),
    ('summary', 'report-service', '/api/summary/'),  # tổng chi tháng hiện tại
    ('wallets', 'wallet-service', '/api/wallets/summary/'),  # tổng số dư các ví
    ('notifications', 'notification-service', '/api/notifications/unread-count/'),
]
# Ngắn hơn timeout chung: một service chậm không được giữ cả màn hình chính
OVERVIEW_TIMEOUT_SECONDS = float(os.environ.get('OVERVIEW_TIMEOUT_SECONDS', '3'))

# Gateway đọc nguyên body để chuyển tiếp, nên phải cho phép tối đa bằng kích thước ảnh hóa đơn (10MB) + phần dư
DATA_UPLOAD_MAX_MEMORY_SIZE = 12 * 1024 * 1024

# Gateway không tự xác thực: mỗi service tự kiểm tra JWT của mình
REST_FRAMEWORK = {
    **REST_FRAMEWORK,
    'DEFAULT_AUTHENTICATION_CLASSES': [],
    'DEFAULT_PERMISSION_CLASSES': ['rest_framework.permissions.AllowAny'],
}

# Flutter web chạy trên cổng localhost ngẫu nhiên khi phát triển
CORS_ALLOW_ALL_ORIGINS = DEBUG
CORS_ALLOW_HEADERS = [*default_headers, 'x-request-id']
CORS_EXPOSE_HEADERS = ['X-Request-Id']

SPECTACULAR_SETTINGS = {'TITLE': 'ExpenseSnap API Gateway', 'VERSION': '1.0.0', 'SERVE_INCLUDE_SCHEMA': False}
