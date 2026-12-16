import logging
import time

from django.core.management import call_command
from django.core.management.base import BaseCommand
from django.db import close_old_connections
from django.utils import timezone

from notifications.reminders import send_due_reminders

logger = logging.getLogger(__name__)

LOOP_INTERVAL_SECONDS = 60


class Command(BaseCommand):
    help = 'Nhắc ghi chép người dùng đã tới giờ mà hôm nay chưa có khoản chi (FR-45).'

    def add_arguments(self, parser):
        parser.add_argument(
            '--loop', action='store_true', help='Chạy liên tục mỗi phút, và mỗi ngày dọn thông báo quá hạn một lần'
        )

    def handle(self, *args, loop, **options):
        if not loop:
            self.send()
            return
        purged_on = None
        try:
            while True:
                try:
                    close_old_connections()
                    self.send()
                    if purged_on != timezone.localdate():
                        call_command('purge_notifications')
                        purged_on = timezone.localdate()
                except Exception:  # noqa: BLE001 - database gián đoạn thì thử lại ở phút sau, không dừng hẳn
                    logger.exception('Lượt nhắc ghi chép bị lỗi')
                time.sleep(LOOP_INTERVAL_SECONDS)
        except KeyboardInterrupt:
            self.stderr.write('Dừng nhắc ghi chép.')

    def send(self):
        sent = send_due_reminders()
        if sent:
            logger.info('Đã nhắc ghi chép %s người dùng', sent)
