"""Cấu hình Django dùng chung. Mỗi service import file này rồi bổ sung phần riêng của mình.

Biến môi trường đọc từ Backend/.env (xem .env.example).
"""

import os
from datetime import timedelta
from pathlib import Path
from urllib.parse import unquote, urlsplit

from django.core.exceptions import ImproperlyConfigured
from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parent.parent

load_dotenv(BACKEND_DIR / '.env')


def env_bool(name, default='False'):
    return os.environ.get(name, default).lower() in ('true', '1', 'yes')


def env_list(name, default=''):
    return [item.strip() for item in os.environ.get(name, default).split(',') if item.strip()]


def require_env(name):
    value = os.environ.get(name)
    if not value:
        raise ImproperlyConfigured(f'{name} is not set. Copy .env.example to .env and fill it in.')
    return value


def database_config(base_dir):
    """DATABASES của một service: PostgreSQL nếu có DATABASE_URL (Docker Compose), không thì SQLite riêng của service.

    DATABASE_URL khác nhau ở mỗi service nên chỉ đặt trong từng container, không đặt trong Backend/.env dùng chung.
    """
    url = os.environ.get('DATABASE_URL')
    if not url:
        return {'default': {'ENGINE': 'django.db.backends.sqlite3', 'NAME': base_dir / 'db.sqlite3'}}
    parts = urlsplit(url)
    if parts.scheme not in ('postgres', 'postgresql'):
        raise ImproperlyConfigured('DATABASE_URL phải có dạng postgres://user:password@host:port/database')
    return {
        'default': {
            'ENGINE': 'django.db.backends.postgresql',
            'NAME': unquote(parts.path.lstrip('/')),
            'USER': unquote(parts.username or ''),
            'PASSWORD': unquote(parts.password or ''),
            'HOST': parts.hostname or '',
            'PORT': parts.port or 5432,
        }
    }


SECRET_KEY = require_env('DJANGO_SECRET_KEY')
DEBUG = env_bool('DJANGO_DEBUG')
ALLOWED_HOSTS = env_list('DJANGO_ALLOWED_HOSTS', '127.0.0.1,localhost')

COMMON_APPS = [
    'django.contrib.staticfiles',
    'rest_framework',
    'drf_spectacular',
    'soa_common',
]

# Không có SessionMiddleware: mọi service đều phi trạng thái (Statelessness), xác thực bằng JWT trong từng request
MIDDLEWARE = [
    'soa_common.request_id.RequestIdMiddleware',
    'django.middleware.security.SecurityMiddleware',
    'django.middleware.common.CommonMiddleware',
]

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [],
        'APP_DIRS': True,
        'OPTIONS': {'context_processors': ['django.template.context_processors.request']},
    },
]

WSGI_APPLICATION = 'config.wsgi.application'
ROOT_URLCONF = 'config.urls'
DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'

# Mỗi dòng log mang tên service và X-Request-Id: tìm theo request_id thấy được toàn bộ đường đi của một yêu cầu (NFR-14)
LOG_LEVEL = os.environ.get('LOG_LEVEL', 'INFO')
LOGGING = {
    'version': 1,
    'disable_existing_loggers': False,
    'filters': {'request_id': {'()': 'soa_common.request_id.RequestIdLogFilter'}},
    'formatters': {
        'default': {'format': '%(asctime)s %(levelname)s [%(service)s] [%(request_id)s] %(name)s: %(message)s'},
    },
    'handlers': {
        'console': {'class': 'logging.StreamHandler', 'filters': ['request_id'], 'formatter': 'default'},
    },
    'root': {'handlers': ['console'], 'level': 'WARNING'},
    'loggers': {
        'django': {'handlers': ['console'], 'level': 'INFO', 'propagate': False},
        'soa_common': {'level': LOG_LEVEL},
        # pika ghi nhiều dòng ERROR mỗi lần kết nối hỏng, trong khi relay và consumer đã tự ghi lỗi đó
        'pika': {'level': 'CRITICAL'},
    },
}

LANGUAGE_CODE = 'vi'
TIME_ZONE = 'Asia/Ho_Chi_Minh'
USE_I18N = True
USE_TZ = True

STATIC_URL = 'static/'

# Hợp đồng dịch vụ chuẩn hóa (Standardized Service Contract): mọi service dùng chung định dạng JSON,
# cùng cơ chế xác thực và tự sinh tài liệu OpenAPI 3 tại /api/schema/
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': [
        'rest_framework_simplejwt.authentication.JWTStatelessUserAuthentication',
    ],
    'DEFAULT_PERMISSION_CLASSES': [
        'rest_framework.permissions.IsAuthenticated',
    ],
    'DEFAULT_RENDERER_CLASSES': ['rest_framework.renderers.JSONRenderer'],
    'DEFAULT_SCHEMA_CLASS': 'drf_spectacular.openapi.AutoSchema',
    'UNAUTHENTICATED_USER': None,
}

# Chỉ auth_service phát hành token; các service khác chỉ kiểm tra chữ ký bằng khóa chung
SIMPLE_JWT = {
    'SIGNING_KEY': require_env('JWT_SIGNING_KEY'),
    'ALGORITHM': 'HS256',
    'ACCESS_TOKEN_LIFETIME': timedelta(minutes=30),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=7),
    'AUTH_HEADER_TYPES': ('Bearer',),
}

SPECTACULAR_SETTINGS = {
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
}

# Service Registry (Discoverability)
SERVICE_REGISTRY_URL = os.environ.get('SERVICE_REGISTRY_URL', 'http://127.0.0.1:8010')
SERVICE_REGISTRY_TOKEN = require_env('SERVICE_REGISTRY_TOKEN')
SERVICE_HOST = os.environ.get('SERVICE_HOST', '127.0.0.1')
SERVICE_HEARTBEAT_SECONDS = int(os.environ.get('SERVICE_HEARTBEAT_SECONDS', '20'))
# runserver luôn tự đăng ký. Chạy bằng WSGI server khác (gunicorn trong Docker) thì bật biến này
REGISTER_WITH_REGISTRY = env_bool('REGISTER_WITH_REGISTRY')
# Service phải nhận được request gửi tới địa chỉ mà chính nó đăng ký với registry
if SERVICE_HOST not in ALLOWED_HOSTS:
    ALLOWED_HOSTS.append(SERVICE_HOST)

# RabbitMQ và sự kiện (soa_common.messaging)
RABBITMQ_URL = os.environ.get('RABBITMQ_URL', 'amqp://guest:guest@127.0.0.1:5672/%2F')
EVENT_EXCHANGE = 'expensesnap.events'
DEAD_LETTER_EXCHANGE = 'expensesnap.dlx'
EVENT_MAX_RETRIES = int(os.environ.get('EVENT_MAX_RETRIES', '3'))
EVENT_RETRY_DELAY_MS = int(os.environ.get('EVENT_RETRY_DELAY_MS', '5000'))
OUTBOX_POLL_SECONDS = float(os.environ.get('OUTBOX_POLL_SECONDS', '1'))
