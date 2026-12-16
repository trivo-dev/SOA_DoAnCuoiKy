import logging

from django.core.management.base import BaseCommand

from notifications.models import Notification

logger = logging.getLogger(__name__)


class Command(BaseCommand):
    help = 'Xóa thông báo quá NOTIFICATION_RETENTION_DAYS ngày (FR-46).'

    def handle(self, *args, **options):
        deleted, _ = Notification.objects.expired().delete()
        logger.info('Đã xóa %s thông báo quá hạn', deleted)
