import json
from datetime import date, datetime, time, timedelta
from types import SimpleNamespace
from unittest import mock

import pika
from django.core.management import call_command
from django.test import SimpleTestCase, TestCase
from django.urls import reverse
from django.utils import timezone
from firebase_admin import exceptions, messaging
from rest_framework import status
from rest_framework.test import APITestCase
from rest_framework_simplejwt.tokens import AccessToken

from notifications.consumers import NotificationConsumer
from notifications.inbox import format_vnd, notify
from notifications.models import Device, LastExpenseDay, Notification, NotificationKind, ReminderSetting, SentMarker
from notifications.push import send_push
from soa_common.firebase import FirebaseNotConfigured
from soa_common.messaging.outbox import build_envelope

USER_ID = 1
OTHER_USER_ID = 2


def make_access_token(user_id):
    """Token giống hệt token do auth-service phát hành (cùng khóa ký), không cần gọi auth-service."""
    token = AccessToken()
    token['user_id'] = str(user_id)
    return str(token)


def make_device(user_id=USER_ID, token='token-1'):
    return Device.objects.create(user_id=user_id, fcm_token=token, platform='android')


def make_notification(user_id=USER_ID, **fields):
    return Notification.objects.create(
        user_id=user_id, **{'kind': NotificationKind.SCAN_COMPLETED, 'title': 't', 'body': 'b', **fields}
    )


class ApiTestCase(APITestCase):
    def setUp(self):
        self.authenticate(USER_ID)

    def authenticate(self, user_id):
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {make_access_token(user_id)}')


class AuthenticationTests(APITestCase):
    def test_every_endpoint_requires_jwt(self):
        for method, url in [
            ('post', reverse('device-list')),
            ('delete', reverse('device-detail', args=['token'])),
            ('get', reverse('notification-list')),
            ('post', reverse('notification-read', args=[1])),
            ('post', reverse('notification-read-all')),
            ('get', reverse('notification-unread-count')),
            ('get', reverse('reminder-settings')),
            ('put', reverse('reminder-settings')),
        ]:
            with self.subTest(url=url, method=method):
                self.assertEqual(getattr(self.client, method)(url).status_code, status.HTTP_401_UNAUTHORIZED)


class DeviceApiTests(ApiTestCase):
    url = reverse('device-list')

    def register(self, token='token-1', platform='android'):
        return self.client.post(self.url, {'fcm_token': token, 'platform': platform}, format='json')

    def test_user_can_register_many_devices(self):
        self.assertEqual(self.register('a').status_code, status.HTTP_201_CREATED)
        self.assertEqual(self.register('b').status_code, status.HTTP_201_CREATED)

        self.assertEqual(Device.objects.filter(user_id=USER_ID).count(), 2)

    def test_registering_same_token_updates_last_seen(self):
        self.register()
        Device.objects.update(last_seen=timezone.now() - timedelta(days=5))

        self.assertEqual(self.register().status_code, status.HTTP_200_OK)

        self.assertGreater(Device.objects.get().last_seen, timezone.now() - timedelta(minutes=1))

    def test_token_moves_to_account_that_just_signed_in(self):
        self.register()
        self.authenticate(OTHER_USER_ID)
        self.register()

        self.assertEqual(Device.objects.get().user_id, OTHER_USER_ID)

    def test_rejects_unknown_platform(self):
        self.assertEqual(self.register(platform='fax').status_code, status.HTTP_400_BAD_REQUEST)

    def test_delete_accepts_real_fcm_token_characters(self):
        token = 'cX9_a-B:APA91b.F-zz_0'
        make_device(token=token)

        response = self.client.delete(f'/api/devices/{token}/')

        self.assertEqual(response.status_code, status.HTTP_204_NO_CONTENT)
        self.assertFalse(Device.objects.exists())

    def test_cannot_delete_other_users_device(self):
        make_device(OTHER_USER_ID)

        response = self.client.delete(reverse('device-detail', args=['token-1']))

        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        self.assertTrue(Device.objects.exists())


class NotificationApiTests(ApiTestCase):
    url = reverse('notification-list')

    def test_lists_own_recent_notifications_newest_first(self):
        old = make_notification(created_at=timezone.now() - timedelta(days=1))
        new = make_notification(data={'screen': 'scan', 'scan_id': 5})
        make_notification(created_at=timezone.now() - timedelta(days=31))
        make_notification(OTHER_USER_ID)

        response = self.client.get(self.url)

        self.assertEqual(response.data['count'], 2)
        self.assertEqual([item['id'] for item in response.data['results']], [new.pk, old.pk])
        self.assertEqual(response.data['results'][0]['data'], {'screen': 'scan', 'scan_id': 5})

    def test_filters_by_unread(self):
        unread = make_notification()
        read = make_notification(read_at=timezone.now())

        for value, expected in [('true', [unread.pk]), ('false', [read.pk]), ('', [read.pk, unread.pk])]:
            with self.subTest(unread=value):
                response = self.client.get(self.url, {'unread': value})
                self.assertEqual([item['id'] for item in response.data['results']], expected)

    def test_pagination_links_use_gateway_host(self):
        for _ in range(3):
            make_notification()

        response = self.client.get(self.url, {'page_size': 2}, HTTP_X_FORWARDED_HOST='localhost:8000')

        self.assertEqual(len(response.data['results']), 2)
        self.assertTrue(response.data['next'].startswith('http://localhost:8000/api/notifications/'))

    def test_mark_as_read_keeps_first_read_time(self):
        notification = make_notification()
        url = reverse('notification-read', args=[notification.pk])

        first = self.client.post(url)
        second = self.client.post(url)

        self.assertEqual(first.status_code, status.HTTP_200_OK)
        self.assertIsNotNone(first.data['read_at'])
        self.assertEqual(first.data['read_at'], second.data['read_at'])

    def test_cannot_read_other_users_notification(self):
        notification = make_notification(OTHER_USER_ID)

        response = self.client.post(reverse('notification-read', args=[notification.pk]))

        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        notification.refresh_from_db()
        self.assertIsNone(notification.read_at)

    def test_read_all_and_unread_count_only_touch_own_notifications(self):
        make_notification()
        make_notification()
        make_notification(OTHER_USER_ID)
        count_url = reverse('notification-unread-count')

        self.assertEqual(self.client.get(count_url).data, {'unread': 2})
        self.assertEqual(self.client.post(reverse('notification-read-all')).data, {'updated': 2})
        self.assertEqual(self.client.get(count_url).data, {'unread': 0})
        self.assertEqual(Notification.objects.filter(read_at__isnull=True).count(), 1)


class ReminderSettingApiTests(ApiTestCase):
    url = reverse('reminder-settings')

    def test_returns_defaults_without_writing(self):
        response = self.client.get(self.url)

        self.assertEqual(response.data, {'enabled': True, 'remind_at': '21:00', 'disabled_kinds': []})
        self.assertFalse(ReminderSetting.objects.exists())

    def test_put_creates_then_updates(self):
        payload = {'enabled': False, 'remind_at': '20:30', 'disabled_kinds': ['scan_failed', 'scan_failed']}

        response = self.client.put(self.url, payload, format='json')
        self.client.put(self.url, {**payload, 'enabled': True}, format='json')

        self.assertEqual(response.data, {'enabled': False, 'remind_at': '20:30', 'disabled_kinds': ['scan_failed']})
        setting = ReminderSetting.objects.get()
        self.assertEqual((setting.user_id, setting.enabled, setting.remind_at), (USER_ID, True, time(20, 30)))

    def test_rejects_invalid_values(self):
        for payload in ({'remind_at': '25:00'}, {'disabled_kinds': ['khong-co']}, {'disabled_kinds': ['reminder']}):
            with self.subTest(payload=payload):
                response = self.client.put(self.url, payload, format='json')
                self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)


class FormatTests(SimpleTestCase):
    def test_format_vnd(self):
        for amount, expected in [
            ('1250000.00', '1.250.000 đ'), (0, '0 đ'), ('-50000', '-50.000 đ'), (999.5, '1.000 đ'),
        ]:
            with self.subTest(amount=amount):
                self.assertEqual(format_vnd(amount), expected)


@mock.patch('notifications.inbox.send_push')
class ConsumerTests(TestCase):
    def deliver(self, event_type, data, user_id=USER_ID, envelope=None, **overrides):
        """Đưa sự kiện qua toàn bộ handle_message, như khi nhận từ RabbitMQ."""
        envelope = envelope or {**build_envelope(event_type, data, user_id=user_id), **overrides}
        channel = mock.Mock()
        # TestCase giữ transaction mở. Consumer chạy trong tiến trình riêng mới được đóng kết nối cũ.
        with (
            mock.patch('soa_common.messaging.consumer.close_old_connections'),
            self.captureOnCommitCallbacks(execute=True),
        ):
            NotificationConsumer().handle_message(
                channel, SimpleNamespace(delivery_tag=1), pika.BasicProperties(), json.dumps(envelope).encode()
            )
        channel.basic_ack.assert_called_once_with(1)
        channel.basic_publish.assert_not_called()
        return envelope

    def test_each_event_creates_notification_and_pushes(self, push):
        for event_type, data, title, body_part, screen in [
            (
                'budget.threshold_reached',
                {'budget_id': 3, 'month': '2026-12', 'threshold': 80, 'category_name': 'Ăn uống',
                 'spent': '1600000.00', 'limit': '2000000.00'},
                'Ngân sách Ăn uống đã dùng 80%', '1.600.000 đ trên hạn mức 2.000.000 đ', 'budget',
            ),
            (
                'budget.threshold_reached',
                {'budget_id': 3, 'month': '2026-12', 'threshold': 100, 'spent': 2100000, 'limit': 2000000},
                'Ngân sách tháng đã vượt hạn mức', '2.100.000 đ', 'budget',
            ),
            ('scan.completed', {'scan_id': 5, 'merchant': 'Highlands', 'total_amount': '59000'},
             'Đã đọc xong hóa đơn', 'Highlands · 59.000 đ. Chạm', 'scan'),
            ('scan.failed', {'scan_id': 6}, 'Không đọc được hóa đơn', 'Hãy chụp lại', 'scan'),
            ('expense.rejected', {'expense_id': 9, 'amount': '45000', 'reason': 'Ví không tồn tại.'},
             'Khoản chi không được ghi nhận', 'Khoản chi 45.000 đ bị từ chối: Ví không tồn tại.', 'expense'),
            ('wallet.balance_negative', {'wallet_id': 4, 'wallet_name': 'Tiền mặt', 'balance': '-50000'},
             'Ví Tiền mặt đang bị âm', '-50.000 đ', 'wallet'),
        ]:
            with self.subTest(event_type=event_type, title=title):
                push.reset_mock()
                self.deliver(event_type, data)

                notification = Notification.objects.first()
                self.assertEqual((notification.user_id, notification.title), (USER_ID, title))
                self.assertIn(body_part, notification.body)
                self.assertEqual(notification.data['screen'], screen)
                push.assert_called_once_with(notification)

    def test_scan_completed_displays_worker_amount_including_zero(self, push):
        for scan_id, (fields, prefix) in enumerate([
            ({'total_amount': 567938}, '567.938 đ. '),
            ({'total_amount': 0}, '0 đ. '),
            ({'total_amount': None}, ''),
            ({}, ''),
        ], start=1):
            with self.subTest(fields=fields):
                push.reset_mock()
                self.deliver('scan.completed', {
                    'scan_id': scan_id, 'receipt_id': 21, 'needs_review': [], **fields,
                })
                notification = Notification.objects.get(kind=NotificationKind.SCAN_COMPLETED, data__scan_id=scan_id)
                self.assertEqual(notification.body, f'{prefix}Chạm để kiểm tra và lưu khoản chi.')
                self.assertEqual(notification.data, {'screen': 'scan', 'scan_id': scan_id})
                push.assert_called_once_with(notification)

    def test_duplicate_event_is_deduped_but_new_budget_crossing_is_notified(self, push):
        data = {'budget_id': 3, 'month': '2026-12', 'threshold': 80, 'spent': 1, 'limit': 2}

        envelope = self.deliver('budget.threshold_reached', data)
        self.deliver(None, None, envelope=envelope)  # RabbitMQ gửi lại cùng sự kiện
        self.assertEqual(push.call_count, 1)

        self.deliver('budget.threshold_reached', {**data, 'spent': 2})  # lần vượt mốc mới
        self.assertEqual(push.call_count, 2)

        self.deliver('budget.threshold_reached', {**data, 'threshold': 100})
        self.deliver('budget.threshold_reached', {**data, 'month': '2027-01'})
        self.deliver('budget.threshold_reached', data, user_id=OTHER_USER_ID)
        self.assertEqual(Notification.objects.count(), 5)

    def test_negative_wallet_is_notified_once_per_day(self, _push):
        data = {'wallet_id': 4, 'balance': -1}
        for occurred_at in ('2026-12-16T08:00:00+07:00', '2026-12-16T20:00:00+07:00', '2026-12-17T08:00:00+07:00'):
            self.deliver('wallet.balance_negative', data, occurred_at=occurred_at)

        self.assertEqual(Notification.objects.count(), 2)

    def test_disabled_kind_is_skipped(self, push):
        ReminderSetting.objects.create(user_id=USER_ID, disabled_kinds=['scan_failed'])

        self.deliver('scan.failed', {'scan_id': 6})
        push.assert_not_called()
        self.assertFalse(Notification.objects.exists())

        self.deliver('scan.completed', {'scan_id': 6})
        self.assertEqual(Notification.objects.get().kind, NotificationKind.SCAN_COMPLETED)

    def test_push_failure_does_not_lose_notification(self, push):
        push.side_effect = RuntimeError('lỗi ngoài dự kiến')

        self.deliver('scan.completed', {'scan_id': 5})

        self.assertEqual(Notification.objects.count(), 1)

    def test_expense_created_tracks_latest_day(self, push):
        today = timezone.localdate()
        for spent_at, expected in [
            (today - timedelta(days=3), today - timedelta(days=3)),
            (today - timedelta(days=1), today - timedelta(days=1)),
            (today - timedelta(days=2), today - timedelta(days=1)),
            (today + timedelta(days=1), today - timedelta(days=1)),
        ]:
            self.deliver('expense.created', {'expense_id': 1, 'spent_at': str(spent_at)})
            self.assertEqual(LastExpenseDay.objects.get(user_id=USER_ID).day, expected)
        push.assert_not_called()

    def test_expense_day_uses_vietnam_time(self, _push):
        # 18:30 UTC ngày 1 là 01:30 sáng ngày 2 ở Việt Nam
        self.deliver('expense.created', {'expense_id': 1, 'spent_at': '2026-12-01T18:30:00+00:00'})
        self.assertEqual(LastExpenseDay.objects.get().day, date(2026, 12, 2))

        # Không có spent_at thì dùng thời điểm phát sự kiện
        self.deliver('expense.created', {'expense_id': 2}, occurred_at='2026-12-03T10:00:00+07:00')
        self.assertEqual(LastExpenseDay.objects.get().day, date(2026, 12, 3))

    def test_user_deleted_removes_only_that_users_data(self, _push):
        models = (Device, Notification, ReminderSetting, SentMarker, LastExpenseDay)
        for user_id in (USER_ID, OTHER_USER_ID):
            make_device(user_id, f'token-{user_id}')
            notify(user_id, NotificationKind.SCAN_FAILED, '1', title='t', body='b', data={})
            ReminderSetting.objects.create(user_id=user_id)
            LastExpenseDay.objects.create(user_id=user_id, day=timezone.localdate())

        self.deliver('user.deleted', {})

        for model in models:
            with self.subTest(model=model.__name__):
                self.assertEqual(list(model.objects.values_list('user_id', flat=True)), [OTHER_USER_ID])


@mock.patch('notifications.push.get_firebase_app', return_value='app')
@mock.patch('notifications.push.messaging.send_each_for_multicast')
class PushTests(TestCase):
    def setUp(self):
        self.notification = make_notification(data={'screen': 'scan', 'scan_id': 5})

    @staticmethod
    def batch(*errors):
        return messaging.BatchResponse(
            [messaging.SendResponse({'name': 'id'} if error is None else None, error) for error in errors]
        )

    def test_sends_to_every_device_of_recipient(self, send, _app):
        make_device(token='a')
        make_device(token='b')
        make_device(OTHER_USER_ID, 'c')
        send.return_value = self.batch(None, None)

        self.assertEqual(send_push(self.notification), 2)

        message = send.call_args.args[0]
        self.assertCountEqual(message.tokens, ['a', 'b'])
        self.assertEqual(message.data, {
            'screen': 'scan', 'scan_id': '5', 'kind': 'scan_completed', 'notification_id': str(self.notification.pk),
        })

    def test_removes_only_invalid_tokens(self, send, _app):
        errors = {
            'good': None,
            'unregistered': messaging.UnregisteredError('Requested entity was not found.'),
            'other-project': messaging.SenderIdMismatchError('SenderId mismatch'),
            'malformed': exceptions.InvalidArgumentError('The registration token is not a valid FCM registration token'),
            'bad-message': exceptions.InvalidArgumentError('Invalid value at message.android'),
            'fcm-down': exceptions.UnavailableError('try later'),
        }
        for token in errors:
            make_device(token=token)
        send.side_effect = lambda message, app: self.batch(*[errors[token] for token in message.tokens])

        self.assertEqual(send_push(self.notification), 1)

        self.assertCountEqual(
            Device.objects.values_list('fcm_token', flat=True), ['good', 'bad-message', 'fcm-down']
        )

    def test_missing_firebase_key_only_logs(self, send, app):
        make_device()
        app.side_effect = FirebaseNotConfigured('thiếu khóa')

        with self.assertLogs('notifications.push', 'WARNING'):
            self.assertEqual(send_push(self.notification), 0)
        send.assert_not_called()

    def test_fcm_error_only_logs(self, send, _app):
        make_device()
        send.side_effect = exceptions.UnavailableError('FCM down')

        with self.assertLogs('notifications.push', 'WARNING'):
            self.assertEqual(send_push(self.notification), 0)
        self.assertTrue(Device.objects.exists())

    def test_user_without_device_is_skipped(self, send, _app):
        self.assertEqual(send_push(self.notification), 0)
        send.assert_not_called()


@mock.patch('notifications.inbox.send_push')
class ReminderTests(TestCase):
    today = date(2026, 12, 16)

    def run_at(self, hour, minute=0, day=None):
        now = timezone.make_aware(datetime.combine(day or self.today, time(hour, minute)))
        with mock.patch('django.utils.timezone.now', return_value=now), self.captureOnCommitCallbacks(execute=True):
            call_command('send_reminders')

    def reminded_users(self):
        return list(Notification.objects.filter(kind='reminder').order_by('user_id').values_list('user_id', flat=True))

    def test_reminds_once_per_day_after_default_time(self, push):
        make_device(token='a')
        make_device(token='b')

        self.run_at(20, 59)
        self.assertEqual(self.reminded_users(), [])

        self.run_at(21, 0)
        self.run_at(21, 1)
        self.assertEqual(self.reminded_users(), [USER_ID])
        self.assertEqual(push.call_count, 1)

        self.run_at(21, 0, day=self.today + timedelta(days=1))
        self.assertEqual(self.reminded_users(), [USER_ID, USER_ID])

    def test_respects_user_settings(self, _push):
        make_device(USER_ID, 'a')
        make_device(OTHER_USER_ID, 'b')
        ReminderSetting.objects.create(user_id=USER_ID, remind_at=time(8, 30))
        ReminderSetting.objects.create(user_id=OTHER_USER_ID, enabled=False)

        self.run_at(8, 30)
        self.run_at(23, 0)

        self.assertEqual(self.reminded_users(), [USER_ID])

    def test_skips_user_with_expense_today(self, _push):
        make_device(USER_ID, 'a')
        make_device(OTHER_USER_ID, 'b')
        LastExpenseDay.objects.create(user_id=USER_ID, day=self.today)
        LastExpenseDay.objects.create(user_id=OTHER_USER_ID, day=self.today - timedelta(days=1))

        self.run_at(21, 5)

        self.assertEqual(self.reminded_users(), [OTHER_USER_ID])

    def test_one_failing_user_does_not_block_others(self, _push):
        make_device(USER_ID, 'a')
        make_device(OTHER_USER_ID, 'b')

        def flaky_notify(user_id, *args, **kwargs):
            if user_id == USER_ID:
                raise RuntimeError
            return notify(user_id, *args, **kwargs)

        with mock.patch('notifications.reminders.notify', side_effect=flaky_notify):
            self.run_at(21, 5)

        self.assertEqual(self.reminded_users(), [OTHER_USER_ID])

    def test_loop_survives_errors_and_purges_once_per_day(self, _push):
        command = 'notifications.management.commands.send_reminders'
        with (
            mock.patch(f'{command}.send_due_reminders', side_effect=[RuntimeError, 0, 0]) as send,
            mock.patch(f'{command}.call_command') as purge,
            mock.patch(f'{command}.close_old_connections'),
            mock.patch(f'{command}.time.sleep', side_effect=[None, None, KeyboardInterrupt]),
        ):
            call_command('send_reminders', loop=True, stderr=mock.Mock())

        self.assertEqual(send.call_count, 3)
        purge.assert_called_once_with('purge_notifications')


class PurgeTests(TestCase):
    def test_removes_notifications_older_than_30_days(self):
        kept = make_notification(created_at=timezone.now() - timedelta(days=29))
        make_notification(created_at=timezone.now() - timedelta(days=31))

        call_command('purge_notifications')

        self.assertEqual(list(Notification.objects.all()), [kept])
