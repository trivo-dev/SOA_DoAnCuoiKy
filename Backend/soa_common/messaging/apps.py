from django.apps import AppConfig


class MessagingConfig(AppConfig):
    name = 'soa_common.messaging'
    label = 'soa_messaging'
    verbose_name = 'Outbox và sự kiện đã xử lý'