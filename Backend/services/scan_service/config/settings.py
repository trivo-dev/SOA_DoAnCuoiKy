"""Scan service: receipt OCR jobs and category suggestions."""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'scan-service'
SERVICE_DESCRIPTION = 'Quét hóa đơn, trích xuất dữ liệu bằng OCR và gợi ý danh mục.'
SERVICE_PORT = int(os.environ.get('SCAN_SERVICE_PORT', '8006'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

INSTALLED_APPS = COMMON_APPS + [
    'django.contrib.contenttypes',
    'django.contrib.auth',
    'soa_common.messaging',
    'scans',
]

DATABASES = database_config(BASE_DIR)
EVENT_CONSUMER = 'scans.consumers.ScanConsumer'
RECEIPT_SERVICE_URL = os.environ.get('RECEIPT_SERVICE_URL', 'http://127.0.0.1:8002').rstrip('/')
RECEIPT_MEDIA_ROOT = Path(os.environ.get('RECEIPT_MEDIA_ROOT', str(BASE_DIR.parent / 'receipt_service' / 'media')))
SCAN_TIMEOUT_SECONDS = int(os.environ.get('SCAN_TIMEOUT_SECONDS', '60'))
USE_X_FORWARDED_HOST = True
SPECTACULAR_SETTINGS = {
    'TITLE': 'ExpenseSnap Scan Service',
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
}
