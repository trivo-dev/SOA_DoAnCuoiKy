import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.append(str(BASE_DIR.parent.parent))

from soa_common.settings_base import *  # noqa: E402,F401,F403
from soa_common.settings_base import COMMON_APPS, database_config, env_bool  # noqa: E402

SERVICE_NAME = 'wallet-service'
SERVICE_DESCRIPTION = 'Quản lý ví, số dư, khoản thu, chuyển ví và sổ cái.'
SERVICE_PORT = int(os.environ.get('WALLET_SERVICE_PORT', '8005'))
SERVICE_AUTO_REGISTER = env_bool('SERVICE_AUTO_REGISTER', 'True')
INSTALLED_APPS = COMMON_APPS + ['django.contrib.contenttypes', 'django.contrib.auth', 'soa_common.messaging', 'wallets']
DATABASES = database_config(BASE_DIR)
EVENT_CONSUMER = 'wallets.consumers.WalletConsumer'
SPECTACULAR_SETTINGS = {'TITLE': 'ExpenseSnap Wallet Service', 'VERSION': '1.0.0', 'SERVE_INCLUDE_SCHEMA': False}
