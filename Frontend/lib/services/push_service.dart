import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api_exception.dart';
import 'notification_service.dart';
import 'push_messaging.dart';

/// Vòng đời thông báo đẩy của phiên đăng nhập: đăng ký thiết bị (FR-42), nhận thông báo, hủy khi đăng xuất (FR-06).
class PushService {
  PushService({this._messaging = const PushMessaging(), NotificationService? notificationService})
    : _notificationService = notificationService ?? NotificationService();

  static final PushService instance = PushService();

  /// Đăng xuất chỉ chờ hủy thiết bị tối đa chừng này, mạng chậm không được giữ chân người dùng.
  static const Duration unregisterTimeout = Duration(seconds: 5);

  final PushMessaging _messaging;
  final NotificationService _notificationService;
  final StreamController<PushMessage> _foregroundMessages = StreamController.broadcast();
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  List<StreamSubscription<Object?>> _subscriptions = [];
  String? _token;
  bool _localNotificationsInitialized = false;

  /// Thông báo tới khi app đang mở.
  Stream<PushMessage> get foregroundMessages => _foregroundMessages.stream;

  /// Gọi khi đã đăng nhập và màn hình chính đã hiện. Gọi lại nhiều lần không đăng ký trùng.
  /// [onOpened] chạy khi người dùng chạm một thông báo, kể cả thông báo vừa mở app từ trạng thái tắt.
  Future<void> start({required void Function(PushMessage message) onOpened}) async {
    final platform = _messaging.platform;
    if (platform == null || _subscriptions.isNotEmpty) return;

    if (platform == 'android') {
      await _ignoreErrors(() => _initializeLocalNotifications(onOpened));
    }

    final subscriptions = [
      _messaging.onForegroundMessage.listen((message) {
        _foregroundMessages.add(message);
        if (platform == 'android') unawaited(_showForegroundNotification(message));
      }),
      _messaging.onMessageOpened.listen(onOpened),
      _messaging.onTokenRefresh.listen((token) => _register(token, platform)),
    ];
    _subscriptions = subscriptions;

    await _ignoreErrors(() async {
      // Xử lý trước khi xin quyền, vì hộp thoại xin quyền có thể chờ người dùng rất lâu
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) onOpened(initialMessage);
    });
    await _ignoreErrors(_messaging.requestPermission);
    await _ignoreErrors(() async {
      // Từ chối quyền vẫn đăng ký: người dùng có thể bật lại trong cài đặt hệ thống bất cứ lúc nào
      final token = await _messaging.getToken();
      final stopped = !identical(_subscriptions, subscriptions); // đã đăng xuất trong lúc chờ
      if (token != null && !stopped) await _register(token, platform);
    });
  }

  Future<void> _initializeLocalNotifications(void Function(PushMessage message) onOpened) async {
    if (_localNotificationsInitialized) return;
    const settings = InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher'));
    await _localNotifications.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            onOpened(
              PushMessage(
                title: decoded['title'] as String?,
                body: decoded['body'] as String?,
                data: Map<String, dynamic>.from(decoded['data'] as Map? ?? const {}),
              ),
            );
          }
        } on FormatException {
          // Bỏ qua payload cũ hoặc không hợp lệ.
        } on TypeError {
          // Bỏ qua payload không đúng định dạng.
        }
      },
    );
    const channel = AndroidNotificationChannel(
      'expensesnap_push',
      'Thông báo ExpenseSnap',
      description: 'Thông báo chi tiêu và ngân sách',
      importance: Importance.max,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
    _localNotificationsInitialized = true;
  }

  Future<void> _showForegroundNotification(PushMessage message) async {
    final title = message.title?.trim();
    final body = message.body?.trim();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) return;
    try {
      await _localNotifications.show(
        DateTime.now().microsecondsSinceEpoch.remainder(0x7fffffff),
        title ?? 'ExpenseSnap',
        body ?? '',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'expensesnap_push',
            'Thông báo ExpenseSnap',
            channelDescription: 'Thông báo chi tiêu và ngân sách',
            importance: Importance.max,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        payload: jsonEncode({'title': title, 'body': body, 'data': message.data}),
      );
    } on PlatformException {
      // Push là phần phụ; lỗi hiển thị không được làm gián đoạn app.
    } on MissingPluginException {
      // Push là phần phụ; lỗi hiển thị không được làm gián đoạn app.
    }
  }

  /// Gọi trước khi xóa phiên đăng nhập, vì hủy thiết bị cần JWT. Không bao giờ ném lỗi.
  Future<void> stop() async {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions = [];

    final token = _token;
    _token = null;
    if (token == null || !_notificationService.isSignedIn) return;

    final unregistered = await _ignoreErrors(
      () => _notificationService.unregisterDevice(token).timeout(unregisterTimeout),
    );
    // Backend chưa biết đã đăng xuất: hủy token tại máy để thông báo của tài khoản cũ không hiện trên thiết bị này
    if (!unregistered) unawaited(_ignoreErrors(_messaging.deleteToken));
  }

  Future<void> _register(String token, String platform) async {
    _token = token;
    await _ignoreErrors(() => _notificationService.registerDevice(token: token, platform: platform));
  }

  /// Thông báo đẩy là phần phụ: lỗi mạng hay lỗi Firebase không được làm hỏng đăng nhập, đăng xuất.
  /// Đăng ký hỏng thì lần mở app sau sẽ thử lại. Trả về false nếu có lỗi.
  Future<bool> _ignoreErrors(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on ApiException {
      return false;
    } on FirebaseException {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
