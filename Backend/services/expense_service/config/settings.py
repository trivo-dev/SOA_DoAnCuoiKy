"""Expense Service: owns expense and category data and coordinates wallet saga."""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, LOGGING, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'expense-service'
SERVICE_DESCRIPTION = 'Quản lý khoản chi, danh mục và phối hợp ghi sổ với ví.'
SERVICE_PORT = int(os.environ.get('EXPENSE_SERVICE_PORT', '8003'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

INSTALLED_APPS = COMMON_APPS + [
    'django.contrib.contenttypes',
    'django.contrib.auth',
    'soa_common.messaging',
    'expenses',
]

DATABASES = database_config(BASE_DIR)
EVENT_CONSUMER = 'expenses.consumers.ExpenseConsumer'

DEFAULT_PAGE_SIZE = 20
USE_X_FORWARDED_HOST = True
LOGGING = {**LOGGING, 'loggers': {**LOGGING['loggers'], 'expenses': {'level': 'INFO'}}}
SPECTACULAR_SETTINGS = {
    'TITLE': 'ExpenseSnap Expense Service',
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
}
