import logging
import os
from pathlib import Path
from unittest import mock

from django.core.exceptions import ImproperlyConfigured
from django.http import HttpResponse
from django.test import RequestFactory, SimpleTestCase, TestCase, override_settings

from soa_common.apps import _should_register
from soa_common.messaging import publish
from soa_common.messaging.context import request_id_var
from soa_common.request_id import RequestIdLogFilter, RequestIdMiddleware
from soa_common.settings_base import database_config


@override_settings(SERVICE_AUTO_REGISTER=True, REGISTER_WITH_REGISTRY=True)
class ShouldRegisterTests(SimpleTestCase):
    def should_register(self, *argv, **environ):
        with mock.patch('sys.argv', list(argv)), mock.patch.dict(os.environ, environ):
            return _should_register()

    def test_gunicorn_registers_when_enabled(self):
        self.assertTrue(self.should_register('/usr/local/bin/gunicorn', 'config.wsgi:application'))
        with override_settings(REGISTER_WITH_REGISTRY=False):
            self.assertFalse(self.should_register('/usr/local/bin/gunicorn', 'config.wsgi:application'))

    def test_management_commands_never_register(self):
        for command in ('migrate', 'relay_outbox', 'consume_events', 'test'):
            with self.subTest(command=command):
                self.assertFalse(self.should_register('manage.py', command))
                self.assertFalse(self.should_register('/site-packages/django/__main__.py', command))

    @override_settings(REGISTER_WITH_REGISTRY=False)
    def test_runserver_registers_only_in_serving_process(self):
        self.assertTrue(self.should_register('manage.py', 'runserver', RUN_MAIN='true'))
        self.assertTrue(self.should_register('manage.py', 'runserver', '--noreload'))
        self.assertFalse(self.should_register('manage.py', 'runserver', RUN_MAIN=''))

    @override_settings(SERVICE_AUTO_REGISTER=False)
    def test_registry_itself_never_registers(self):
        self.assertFalse(self.should_register('/usr/local/bin/gunicorn'))


class DatabaseConfigTests(SimpleTestCase):
    def config(self, url):
        with mock.patch.dict(os.environ, {'DATABASE_URL': url}):
            return database_config(Path('/srv'))['default']

    def test_defaults_to_sqlite(self):
        self.assertEqual(self.config(''), {'ENGINE': 'django.db.backends.sqlite3', 'NAME': Path('/srv/db.sqlite3')})

    def test_parses_postgres_url(self):
        self.assertEqual(
            self.config('postgres://app:p%40ss@postgres:5433/wallet'),
            {
                'ENGINE': 'django.db.backends.postgresql',
                'NAME': 'wallet',
                'USER': 'app',
                'PASSWORD': 'p@ss',
                'HOST': 'postgres',
                'PORT': 5433,
            },
        )

    def test_rejects_other_schemes(self):
        with self.assertRaises(ImproperlyConfigured):
            self.config('mysql://app@db/wallet')


class RequestIdMiddlewareTests(TestCase):
    def handle(self, view=lambda request: HttpResponse(), **headers):
        return RequestIdMiddleware(view)(RequestFactory().get('/', headers=headers))

    def test_keeps_client_request_id(self):
        self.assertEqual(self.handle(**{'X-Request-Id': 'req-1'})['X-Request-Id'], 'req-1')

    def test_replaces_missing_or_unsafe_request_id(self):
        for value in (None, '', 'a b', 'x' * 101, 'req\ngiả mạo'):
            with self.subTest(value=value):
                response = self.handle(**({} if value is None else {'X-Request-Id': value}))
                self.assertRegex(response['X-Request-Id'], r'^[0-9a-f]{32}$')

    def test_published_event_and_log_record_carry_request_id(self):
        def view(request):
            record = logging.makeLogRecord({})
            RequestIdLogFilter().filter(record)
            return HttpResponse(f"{publish('expense.created', {})['request_id']} {record.request_id}")

        self.assertEqual(self.handle(view, **{'X-Request-Id': 'req-1'}).content, b'req-1 req-1')

    def test_context_is_cleared_even_when_view_fails(self):
        def view(request):
            raise RuntimeError

        with self.assertRaises(RuntimeError):
            self.handle(view)
        self.assertIsNone(request_id_var.get())
