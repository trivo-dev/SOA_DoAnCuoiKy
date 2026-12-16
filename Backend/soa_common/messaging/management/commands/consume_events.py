from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.utils.module_loading import import_string


class Command(BaseCommand):
    help = 'Nhận sự kiện từ RabbitMQ bằng lớp khai báo trong settings.EVENT_CONSUMER.'

    def handle(self, *args, **options):
        dotted_path = getattr(settings, 'EVENT_CONSUMER', None)
        if not dotted_path:
            raise CommandError(
                f'{settings.SERVICE_NAME} chưa khai báo EVENT_CONSUMER trong settings '
                "(ví dụ: EVENT_CONSUMER = 'wallets.consumers.WalletConsumer')."
            )
        try:
            consumer_class = import_string(dotted_path)
        except ImportError as error:
            raise CommandError(f'Không import được EVENT_CONSUMER {dotted_path}: {error}') from error
        try:
            consumer_class().run()
        except KeyboardInterrupt:
            self.stderr.write('Consumer dừng.')
