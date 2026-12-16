from django.core.management.base import BaseCommand

from soa_common.messaging.outbox import run_relay


class Command(BaseCommand):
    help = 'Gửi sự kiện trong bảng outbox lên RabbitMQ (exchange expensesnap.events).'

    def add_arguments(self, parser):
        parser.add_argument('--batch-size', type=int, default=100)
        parser.add_argument('--once', action='store_true', help='Gửi hết sự kiện đang chờ rồi thoát')

    def handle(self, *args, batch_size, once, **options):
        run_relay(batch_size=batch_size, once=once)