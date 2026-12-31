"""RAG Service: trợ lý hỏi đáp tài chính cá nhân dựa trên bộ tài liệu trong thư mục knowledge/."""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, REST_FRAMEWORK, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'rag-service'
SERVICE_DESCRIPTION = 'Trợ lý hỏi đáp tài chính cá nhân và hướng dẫn sử dụng ứng dụng (RAG).'
SERVICE_PORT = int(os.environ.get('RAG_SERVICE_PORT', '8008'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')

INSTALLED_APPS = COMMON_APPS + ['django.contrib.contenttypes', 'django.contrib.auth', 'chat']
DATABASES = database_config(BASE_DIR)

# Giới hạn theo người dùng: hạn mức Gemini tính chung cho cả nhóm, một người không được dùng hết
REST_FRAMEWORK = {
    **REST_FRAMEWORK,
    'DEFAULT_THROTTLE_RATES': {'chat': os.environ.get('CHAT_RATE_LIMIT', '10/minute')},
}

# Thiếu khóa vẫn dùng được định tuyến và trích dẫn tài liệu cục bộ.
GEMINI_API_KEY = os.environ.get('GEMINI_API_KEY', '').strip()
LLM_MODEL = os.environ.get('LLM_MODEL', 'gemini-3.1-flash-lite')
# Đổi model embedding thì phải chạy lại ingest_documents: vector của hai model không so sánh được với nhau
EMBEDDING_MODEL = os.environ.get('EMBEDDING_MODEL', 'gemini-embedding-001')

KNOWLEDGE_DIR = BASE_DIR / 'knowledge'
RAG_TOP_K = max(1, int(os.environ.get('RAG_TOP_K', '4')))
RAG_MIN_SCORE = float(os.environ.get('RAG_MIN_SCORE', '0.5'))
ANSWER_CACHE_SECONDS = int(os.environ.get('ANSWER_CACHE_SECONDS', '3600'))

SPECTACULAR_SETTINGS = {'TITLE': 'ExpenseSnap RAG Service', 'VERSION': '1.0.0', 'SERVE_INCLUDE_SCHEMA': False}

RAG_LOCAL_MIN_SCORE = float(os.getenv('RAG_LEXICAL_THRESHOLD', os.getenv('RAG_LOCAL_MIN_SCORE', '0.13')))
RAG_PIPELINE_MODE = os.getenv('RAG_PIPELINE_MODE', 'modular')
RAG_RETRIEVAL_MODE = os.getenv('RAG_RETRIEVAL_MODE', 'hybrid')
RAG_ENABLE_ROUTER = env_bool('RAG_ENABLE_ROUTER', 'True')
RAG_ENABLE_SEMANTIC = env_bool('RAG_ENABLE_SEMANTIC', 'True')
RAG_ENABLE_HYBRID = env_bool('RAG_ENABLE_HYBRID', 'True')
RAG_ENABLE_FALLBACK = env_bool('RAG_ENABLE_FALLBACK', 'True')
RAG_RRF_K = max(0, int(os.getenv('RAG_RRF_K', '60')))
RAG_CANDIDATES = int(os.getenv('RAG_CANDIDATES', '12'))
RAG_MAX_RETRIES = max(0, min(3, int(os.getenv('RAG_MAX_RETRIES', '2'))))
RAG_TIMEOUT_SECONDS = max(1, min(17, float(os.getenv('RAG_TIMEOUT_SECONDS', '16'))))
LOGGING = {**LOGGING, 'loggers': {**LOGGING['loggers'], 'chat': {'level': 'INFO'}}}
