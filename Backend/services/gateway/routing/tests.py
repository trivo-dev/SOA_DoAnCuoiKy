from unittest import mock
from urllib.parse import urlsplit

import requests
from django.conf import settings
from django.test import SimpleTestCase
from rest_framework import status
from rest_framework.test import APIClient

from soa_common.registry_client import ServiceUnavailable

SERVICE_URLS = {
    'auth-service': 'http://auth.internal:8001',
    'receipt-service': 'http://receipt.internal:8002',
    'expense-service': 'http://expense.internal:8003',
    'report-service': 'http://report.internal:8004',
    'wallet-service': 'http://wallet.internal:8005',
    'scan-service': 'http://scan.internal:8006',
    'notification-service': 'http://notification.internal:8007',
}
OVERVIEW_BODIES = {
    '/api/auth/me/': b'{"id": 1, "email": "a@b.c"}',
    '/api/receipts/stats/': b'{"total": 5, "today": 2}',
    '/api/summary/': b'{"total": "150000.00"}',
    '/api/wallets/summary/': b'{"total_balance": "900000.00"}',
    '/api/notifications/unread-count/': b'{"unread": 3}',
}


def overview_answer(method, url, **kwargs):
    return fake_response(200, OVERVIEW_BODIES[urlsplit(url).path])


def fake_response(status_code=200, json_body=b'{}', content_type='application/json'):
    response = requests.Response()
    response.status_code = status_code
    response._content = json_body
    response.headers['Content-Type'] = content_type
    return response


@mock.patch('routing.client.discover', side_effect=SERVICE_URLS.__getitem__)
@mock.patch('routing.client.requests.request')
class GatewayTests(SimpleTestCase):
    def setUp(self):
        self.client = APIClient()

    def test_routes_auth_prefix_to_auth_service(self, request_mock, _discover):
        request_mock.return_value = fake_response(201, b'{"access": "a"}')

        response = self.client.post('/api/auth/register/', {'email': 'a@b.c'}, format='json')

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.json(), {'access': 'a'})
        method, url = request_mock.call_args.args
        self.assertEqual((method, url), ('POST', 'http://auth.internal:8001/api/auth/register/'))
        self.assertEqual(request_mock.call_args.kwargs['data'], b'{"email":"a@b.c"}')

    def test_routes_password_reset_request_to_auth_service(self, request_mock, _discover):
        request_mock.return_value = fake_response(200, b'{"message":"accepted"}')

        response = self.client.post(
            '/api/auth/password-reset/request/',
            {'email': 'a@b.c'},
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        method, url = request_mock.call_args.args
        self.assertEqual(
            (method, url),
            ('POST', 'http://auth.internal:8001/api/auth/password-reset/request/'),
        )
        self.assertEqual(request_mock.call_args.kwargs['data'], b'{"email":"a@b.c"}')

    def test_routes_password_reset_verify_to_auth_service(self, request_mock, _discover):
        request_mock.return_value = fake_response(200, b'{"reset_token":"token"}')

        response = self.client.post(
            '/api/auth/password-reset/verify/',
            {'email': 'a@b.c', 'otp': '123456'},
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        method, url = request_mock.call_args.args
        self.assertEqual(
            (method, url),
            ('POST', 'http://auth.internal:8001/api/auth/password-reset/verify/'),
        )
        self.assertEqual(request_mock.call_args.kwargs['data'], b'{"email":"a@b.c","otp":"123456"}')

    def test_routes_password_reset_complete_and_passes_validation_error(self, request_mock, _discover):
        request_mock.return_value = fake_response(
            400,
            b'{"password":["Invalid password"]}',
        )

        response = self.client.post(
            '/api/auth/password-reset/complete/',
            {'reset_token': 'token', 'password': 'NewPass@2026'},
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(response.json(), {'password': ['Invalid password']})
        method, url = request_mock.call_args.args
        self.assertEqual(
            (method, url),
            ('POST', 'http://auth.internal:8001/api/auth/password-reset/complete/'),
        )

    def test_routes_receipts_with_token_query_and_forwarded_host(self, request_mock, _discover):
        request_mock.return_value = fake_response(200, b'[]')

        self.client.get('/api/receipts/?page=2', HTTP_AUTHORIZATION='Bearer token', HTTP_X_INTERNAL='secret')

        _method, url = request_mock.call_args.args
        headers = request_mock.call_args.kwargs['headers']
        self.assertEqual(url, 'http://receipt.internal:8002/api/receipts/?page=2')
        self.assertEqual(headers['Authorization'], 'Bearer token')
        self.assertEqual(headers['X-Forwarded-Host'], 'testserver')
        self.assertEqual(headers['X-Forwarded-For'], '127.0.0.1')
        self.assertNotIn('X-Internal', headers)

    def test_media_is_served_by_receipt_service(self, request_mock, _discover):
        request_mock.return_value = fake_response(200, b'jpeg-bytes', 'image/jpeg')

        response = self.client.get('/media/receipts/1/a.jpg')

        self.assertEqual(response.content, b'jpeg-bytes')
        self.assertEqual(response['Content-Type'], 'image/jpeg')

    def test_returns_503_when_service_not_registered(self, request_mock, discover_mock):
        discover_mock.side_effect = ServiceUnavailable('auth-service')

        response = self.client.post('/api/auth/login/', {}, format='json')

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn('detail', response.json())
        request_mock.assert_not_called()

    def test_returns_503_when_service_does_not_answer(self, request_mock, _discover):
        request_mock.side_effect = requests.ConnectionError()

        response = self.client.get('/api/receipts/')

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)

    def test_routes_every_prefix_to_owning_service(self, request_mock, _discover):
        request_mock.side_effect = lambda *args, **kwargs: fake_response()
        for path, service_name in [
            ('/api/expenses/', 'expense-service'),
            ('/api/categories/1/', 'expense-service'),
            ('/api/summary/?month=2026-12', 'report-service'),
            ('/api/budgets/', 'report-service'),
            ('/api/wallets/', 'wallet-service'),
            ('/api/incomes/', 'wallet-service'),
            ('/api/transfers/', 'wallet-service'),
            ('/api/scans/', 'scan-service'),
            ('/api/notifications/?unread=true', 'notification-service'),
            ('/api/devices/abc:DEF-1_2/', 'notification-service'),
            ('/api/reminder-settings/', 'notification-service'),
        ]:
            with self.subTest(path=path):
                self.assertEqual(self.client.get(path).status_code, status.HTTP_200_OK)
                self.assertEqual(request_mock.call_args.args[1], f'{SERVICE_URLS[service_name]}{path}')

    def test_missing_service_does_not_break_other_routes(self, request_mock, discover_mock):
        def discover(service_name):
            if service_name == 'scan-service':
                raise ServiceUnavailable(service_name)
            return SERVICE_URLS[service_name]

        discover_mock.side_effect = discover
        request_mock.return_value = fake_response(200, b'[]')

        response = self.client.get('/api/scans/')

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn('scan-service tạm thời không khả dụng', response.json()['detail'])
        self.assertEqual(self.client.get('/api/wallets/').status_code, status.HTTP_200_OK)

    def test_overview_composes_all_services(self, request_mock, _discover):
        request_mock.side_effect = overview_answer

        response = self.client.get('/api/overview/', HTTP_AUTHORIZATION='Bearer token')

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.json(), {
            'user': {'id': 1, 'email': 'a@b.c'},
            'receipts': {'total': 5, 'today': 2},
            'summary': {'total': '150000.00'},
            'wallets': {'total_balance': '900000.00'},
            'notifications': {'unread': 3},
            'degraded': [],
        })
        for call in request_mock.call_args_list:
            self.assertEqual(call.kwargs['headers']['Authorization'], 'Bearer token')
            self.assertEqual(call.kwargs['timeout'], settings.OVERVIEW_TIMEOUT_SECONDS)

    def test_overview_marks_failed_services_as_degraded(self, request_mock, discover_mock):
        """Bốn kiểu hỏng: chưa đăng ký, quá thời gian, trả lỗi 500, trả nội dung không phải JSON."""
        def discover(service_name):
            if service_name == 'wallet-service':
                raise ServiceUnavailable(service_name)
            return SERVICE_URLS[service_name]

        def answer(method, url, **kwargs):
            if 'report' in url:
                raise requests.Timeout()
            if 'notification' in url:
                return fake_response(500)
            if 'receipt' in url:
                return fake_response(200, b'<html>')
            return overview_answer(method, url)

        discover_mock.side_effect = discover
        request_mock.side_effect = answer

        response = self.client.get('/api/overview/')

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.json(), {
            'user': {'id': 1, 'email': 'a@b.c'},
            'receipts': None,
            'summary': None,
            'wallets': None,
            'notifications': None,
            'degraded': ['receipt-service', 'report-service', 'wallet-service', 'notification-service'],
        })

    def test_overview_passes_through_auth_error(self, request_mock, _discover):
        request_mock.side_effect = lambda *args, **kwargs: fake_response(401, b'{"detail": "Token is invalid"}')

        response = self.client.get('/api/overview/')

        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)
        self.assertEqual(response.json(), {'detail': 'Token is invalid'})

    def test_overview_returns_503_when_auth_is_down(self, request_mock, _discover):
        request_mock.side_effect = requests.ConnectionError()

        response = self.client.get('/api/overview/')

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn('auth-service', response.json()['detail'])

    def test_forwards_client_request_id(self, request_mock, _discover):
        request_mock.return_value = fake_response()

        response = self.client.get('/api/receipts/', HTTP_X_REQUEST_ID='req-123')

        self.assertEqual(request_mock.call_args.kwargs['headers']['X-Request-Id'], 'req-123')
        self.assertEqual(response['X-Request-Id'], 'req-123')

    def test_overview_sends_same_generated_request_id_to_every_service(self, request_mock, _discover):
        request_mock.side_effect = overview_answer

        response = self.client.get('/api/overview/')

        sent = {call.kwargs['headers'].get('X-Request-Id') for call in request_mock.call_args_list}
        self.assertEqual(sent, {response['X-Request-Id']})
