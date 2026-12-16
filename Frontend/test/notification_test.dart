import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/utils/time_text.dart';
import 'package:frontend/models/reminder_setting.dart';
import 'package:frontend/screens/notifications/notification_navigator.dart';
import 'package:frontend/screens/notifications/notifications_screen.dart';
import 'package:frontend/screens/receipt_capture/receipt_capture_screen.dart';
import 'package:frontend/screens/reminder_settings/reminder_settings_screen.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/services/authorized_client.dart';
import 'package:frontend/services/login_service.dart';
import 'package:frontend/services/notification_service.dart';
import 'package:frontend/services/push_messaging.dart';
import 'package:frontend/services/push_service.dart';
import 'package:frontend/widgets/notification_bell.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Backend giả: ghi lại request và trả lời theo "METHOD /đường-dẫn".
class _FakeBackend {
  final List<String> calls = [];
  final List<String> bodies = [];
  final Map<String, Object? Function(http.Request request)> answers = {};
  int errorStatus = 503;
  bool offline = false;

  late final NotificationService service = NotificationService(
    client: AuthorizedClient(client: MockClient(_handle), session: AuthSession.instance),
  );

  Future<http.Response> _handle(http.Request request) async {
    final call = '${request.method} ${request.url.path}';
    calls.add(call);
    bodies.add(request.body);
    if (offline) throw http.ClientException('offline');
    final answer = answers[call];
    if (answer == null) {
      return http.Response.bytes(utf8.encode(jsonEncode({'detail': 'Dịch vụ tạm thời không khả dụng.'})), errorStatus);
    }
    final body = answer(request);
    return body == null ? http.Response('', 204) : http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }
}

class _FakePushMessaging extends PushMessaging {
  _FakePushMessaging({this.platform = 'android', this.initialMessage});

  @override
  final String? platform;
  final PushMessage? initialMessage;
  final List<String> log = [];
  final tokenRefresh = StreamController<String>.broadcast();
  final foreground = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();

  @override
  Future<void> requestPermission() async => log.add('requestPermission');

  @override
  Future<String?> getToken() async => 'token:1';

  @override
  Future<void> deleteToken() async => log.add('deleteToken');

  @override
  Stream<String> get onTokenRefresh => tokenRefresh.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => foreground.stream;

  @override
  Stream<PushMessage> get onMessageOpened => opened.stream;

  @override
  Future<PushMessage?> getInitialMessage() async => initialMessage;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  @override
  Future<void> signOut() async {}
}

class _FakeGoogleSignIn extends Fake implements GoogleSignIn {
  @override
  Future<void> signOut() async {}
}

Map<String, dynamic> _notification(int id, {String? readAt, Map<String, dynamic> data = const {'screen': 'scan'}}) => {
  'id': id,
  'kind': 'scan_completed',
  'title': 'Thông báo $id',
  'body': 'Nội dung $id',
  'data': data,
  'read_at': readAt,
  'created_at': '2026-12-16T21:00:00+07:00',
};

Map<String, dynamic> _page(List<Map<String, dynamic>> items, {String? next}) => {
  'count': items.length,
  'next': next,
  'previous': null,
  'results': items,
};

void main() {
  late _FakeBackend backend;

  setUp(() {
    backend = _FakeBackend();
    AuthSession.instance
      ..clear()
      ..accessToken = 'jwt';
  });
  tearDown(AuthSession.instance.clear);

  test('timeAgoText', () {
    final now = DateTime(2026, 12, 16, 21);
    expect(timeAgoText(DateTime(2026, 12, 16, 20, 59, 30), now: now), 'Vừa xong');
    expect(timeAgoText(DateTime(2026, 12, 16, 20, 55), now: now), '5 phút trước');
    expect(timeAgoText(DateTime(2026, 12, 16, 18), now: now), '3 giờ trước');
    expect(timeAgoText(DateTime(2026, 12, 5, 8, 5), now: now), '05/12/2026 08:05');
  });

  test('ReminderSetting giữ nguyên dữ liệu khi đọc rồi ghi', () {
    final json = {
      'enabled': true,
      'remind_at': '08:05',
      'disabled_kinds': ['scan_failed'],
    };
    expect(ReminderSetting.fromJson(json).toJson(), json);
  });

  group('PushService', () {
    test('đăng ký thiết bị, cập nhật khi token đổi và không đăng ký trùng', () async {
      backend.answers['POST /api/devices/'] = (_) => {};
      final messaging = _FakePushMessaging();
      final service = PushService(messaging: messaging, notificationService: backend.service);

      await service.start(onOpened: (_) {});
      await service.start(onOpened: (_) {});
      messaging.tokenRefresh.add('token:2');
      await pumpEventQueue();

      expect(messaging.log, ['requestPermission']);
      expect(backend.bodies.map(jsonDecode), [
        {'fcm_token': 'token:1', 'platform': 'android'},
        {'fcm_token': 'token:2', 'platform': 'android'},
      ]);
    });

    test('mở thông báo từ trạng thái tắt hẳn và chạy nền', () async {
      final messaging = _FakePushMessaging(initialMessage: const PushMessage(title: 'tắt hẳn'));
      final opened = <String?>[];

      await PushService(
        messaging: messaging,
        notificationService: backend.service,
      ).start(onOpened: (message) => opened.add(message.title));
      messaging.opened.add(const PushMessage(title: 'chạy nền'));
      await pumpEventQueue();

      expect(opened, ['tắt hẳn', 'chạy nền']);
    });

    test('bỏ qua nền tảng không hỗ trợ', () async {
      final messaging = _FakePushMessaging(platform: null);
      await PushService(messaging: messaging, notificationService: backend.service).start(onOpened: (_) {});

      expect(messaging.log, isEmpty);
      expect(backend.calls, isEmpty);
    });

    test('đăng xuất hủy thiết bị trước khi xóa phiên', () async {
      backend.answers['POST /api/devices/'] = (_) => {};
      bool? signedInWhenUnregistering;
      backend.answers['DELETE /api/devices/token%3A1/'] = (request) {
        signedInWhenUnregistering = AuthSession.instance.isSignedIn;
        expect(request.headers['Authorization'], 'Bearer jwt');
        return null;
      };
      final messaging = _FakePushMessaging();
      final pushService = PushService(messaging: messaging, notificationService: backend.service);
      await pushService.start(onOpened: (_) {});

      await LoginService(
        authService: AuthService(firebaseAuth: _FakeFirebaseAuth()),
        firebaseAuth: _FakeFirebaseAuth(),
        googleSignIn: _FakeGoogleSignIn(),
        pushService: pushService,
      ).logout();

      expect(signedInWhenUnregistering, isTrue);
      expect(AuthSession.instance.isSignedIn, isFalse);
      expect(messaging.log, isNot(contains('deleteToken')));
    });

    test('mất mạng vẫn đăng xuất được và hủy token tại máy', () async {
      final messaging = _FakePushMessaging();
      final pushService = PushService(messaging: messaging, notificationService: backend.service);
      await pushService.start(onOpened: (_) {});
      backend.offline = true;

      await pushService.stop();
      await pumpEventQueue();

      expect(messaging.log, contains('deleteToken'));
    });
  });

  group('NotificationsScreen', () {
    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(home: NotificationsScreen(notificationService: backend.service)));
    }

    testWidgets('hiện đang tải rồi tới trạng thái rỗng', (tester) async {
      backend.answers['GET /api/notifications/'] = (_) => _page([]);
      await open(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Chưa có thông báo nào'), findsOneWidget);
    });

    testWidgets('hiện lỗi và tải lại được', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.text('Dịch vụ tạm thời không khả dụng.'), findsOneWidget);

      backend.answers['GET /api/notifications/'] = (_) => _page([_notification(1)]);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thông báo 1'), findsOneWidget);
    });

    testWidgets('chạm để đánh dấu đã đọc, rồi đọc tất cả', (tester) async {
      backend.answers['GET /api/notifications/'] = (_) => _page([_notification(2), _notification(1)]);
      backend.answers['POST /api/notifications/2/read/'] = (_) => {};
      backend.answers['POST /api/notifications/read-all/'] = (_) => {'updated': 1};
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('Chưa đọc')), findsNWidgets(2));

      await tester.tap(find.text('Thông báo 2'));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('POST /api/notifications/2/read/'));
      expect(find.bySemanticsLabel(RegExp('Chưa đọc')), findsOneWidget);

      await tester.tap(find.byTooltip('Đọc tất cả'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('Chưa đọc')), findsNothing);
    });

    testWidgets('tải trang sau và bỏ mục trùng', (tester) async {
      backend.answers['GET /api/notifications/'] = (request) => request.url.queryParameters['page'] == '1'
          ? _page([_notification(3), _notification(2)], next: 'http://x/?page=2')
          : _page([_notification(2), _notification(1)]);
      await open(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Xem thêm'));
      await tester.pumpAndSettle();

      expect(find.text('Thông báo 2'), findsOneWidget);
      expect(find.text('Thông báo 1'), findsOneWidget);
      expect(find.text('Xem thêm'), findsNothing);
    });
  });

  test('NotificationNavigator chọn màn hình theo data', () {
    expect(NotificationNavigator.screenFor({'screen': 'add_expense'}), isA<ReceiptCaptureScreen>());
    expect(NotificationNavigator.screenFor({'screen': 'scan', 'scan_id': 5}), isNull);
    expect(NotificationNavigator.screenFor({}), isNull);
  });

  testWidgets('NotificationBell hiện số chưa đọc và thông báo tới lúc app đang mở', (tester) async {
    var unread = 3;
    backend.answers['GET /api/notifications/unread-count/'] = (_) => {'unread': unread};
    final messaging = _FakePushMessaging();
    final pushService = PushService(messaging: messaging, notificationService: backend.service);
    await pushService.start(onOpened: (_) {});
    PushMessage? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationBell(
            onOpenPush: (message) => tapped = message,
            notificationService: backend.service,
            pushService: pushService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);

    unread = 4;
    messaging.foreground.add(const PushMessage(title: 'Đã đọc xong hóa đơn', data: {'screen': 'scan'}));
    await tester.pumpAndSettle();
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Đã đọc xong hóa đơn'), findsOneWidget);

    await tester.tap(find.text('Xem'));
    expect(tapped?.data, {'screen': 'scan'});
  });

  group('ReminderSettingsScreen', () {
    const path = '/api/reminder-settings/';
    const setting = {'enabled': true, 'remind_at': '21:00', 'disabled_kinds': <String>[]};

    Future<void> open(WidgetTester tester) async {
      backend.answers['GET $path'] = (_) => setting;
      await tester.pumpWidget(MaterialApp(home: ReminderSettingsScreen(notificationService: backend.service)));
      await tester.pumpAndSettle();
    }

    testWidgets('tắt một loại thông báo thì lưu ngay', (tester) async {
      backend.answers['PUT $path'] = (request) => jsonDecode(request.body);
      await open(tester);
      expect(find.text('21:00'), findsOneWidget);

      await tester.tap(find.text('Ví bị âm'));
      await tester.pumpAndSettle();

      expect(jsonDecode(backend.bodies.last), {
        ...setting,
        'disabled_kinds': ['wallet_negative'],
      });
    });

    testWidgets('lưu thất bại thì trả công tắc về giá trị cũ và báo lỗi', (tester) async {
      await open(tester);
      await tester.tap(find.text('Nhắc khi chưa ghi khoản chi'));
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value, isTrue);
      expect(find.text('Dịch vụ tạm thời không khả dụng.'), findsOneWidget);
    });
  });
}
