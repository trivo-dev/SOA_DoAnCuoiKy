"""Notification Service: hộp thư thông báo, thông báo đẩy FCM và nhắc ghi chép. Có database riêng (Autonomy).

Service không gọi service nào khác: nó biết chuyện gì xảy ra qua sự kiện trên RabbitMQ (Loose Coupling).
"""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, LOGGING, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'notification-service'
SERVICE_DESCRIPTION = 'Hộp thư thông báo, thông báo đẩy tới điện thoại và nhắc ghi chép hằng ngày.'
SERVICE_PORT = int(os.environ.get('NOTIFICATION_SERVICE_PORT', '8007'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

# auth/contenttypes chỉ có mặt vì Simple JWT cần import chúng, service không đọc bảng User
INSTALLED_APPS = COMMON_APPS + [
    'django.contrib.contenttypes',
    'django.contrib.auth',
    'soa_common.messaging',
    'notifications',
]

DATABASES = database_config(BASE_DIR)

# Lớp xử lý sự kiện mà lệnh consume_events chạy
EVENT_CONSUMER = 'notifications.consumers.NotificationConsumer'

# Thông báo cũ hơn số ngày này không hiện trong hộp thư và bị purge_notifications xóa (FR-46)
NOTIFICATION_RETENTION_DAYS = 30

# Link phân trang (next, previous) phải mang địa chỉ gateway
USE_X_FORWARDED_HOST = True

LOGGING = {**LOGGING, 'loggers': {**LOGGING['loggers'], 'notifications': {'level': 'INFO'}}}

SPECTACULAR_SETTINGS = {'TITLE': 'ExpenseSnap Notification Service', 'VERSION': '1.0.0', 'SERVE_INCLUDE_SCHEMA': False}
