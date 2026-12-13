"""Settings tối thiểu để chạy test và makemigrations cho soa_common.messaging (chạy từ thư mục Backend)."""

import os

os.environ.setdefault('DJANGO_SECRET_KEY', 'test-only')
os.environ.setdefault('JWT_SIGNING_KEY', 'test-only')
os.environ.setdefault('SERVICE_REGISTRY_TOKEN', 'test-only')

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS  # noqa: E402

SERVICE_NAME = 'messaging-test'
SERVICE_PORT = 0
ROOT_URLCONF = 'soa_common.messaging.test_urls'
INSTALLED_APPS = COMMON_APPS + ['django.contrib.contenttypes', 'soa_common.messaging']
DATABASES = {'default': {'ENGINE': 'django.db.backends.sqlite3', 'NAME': ':memory:'}}
EVENT_RETRY_DELAY_MS = 200