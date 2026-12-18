"""Report Service: tổng hợp chi tiêu và theo dõi ngân sách."""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'report-service'
SERVICE_DESCRIPTION = 'Tổng hợp chi tiêu theo kỳ và quản lý ngân sách.'
SERVICE_PORT = int(os.environ.get('REPORT_SERVICE_PORT', '8004'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

INSTALLED_APPS = COMMON_APPS + [
    'django.contrib.contenttypes',
    'django.contrib.auth',
    'soa_common.messaging',
    'reports',
]
DATABASES = database_config(BASE_DIR)
EVENT_CONSUMER = 'reports.consumers.ReportConsumer'
SPECTACULAR_SETTINGS = {'TITLE': 'ExpenseSnap Report Service', 'VERSION': '1.0.0', 'SERVE_INCLUDE_SCHEMA': False}
