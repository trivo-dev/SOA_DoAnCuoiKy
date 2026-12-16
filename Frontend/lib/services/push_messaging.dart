import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Thông báo đẩy đã rút gọn còn phần app cần dùng.
class PushMessage {
  const PushMessage({this.title, this.body, this.data = const {}});

  final String? title;
  final String? body;
  final Map<String, dynamic> data;
}

/// Lớp mỏng bọc FirebaseMessaging, để phần còn lại của app không phụ thuộc plugin và test thay được.
class PushMessaging {
  const PushMessaging();

  /// Tên nền tảng gửi cho backend, hoặc null nếu app không nhận thông báo đẩy trên nền tảng này.
  /// Web cần thêm khóa VAPID và service worker nên chưa hỗ trợ.
  String? get platform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
  }

  /// Hiện hộp thoại xin quyền (Android 13 trở lên, iOS).
  Future<void> requestPermission() => FirebaseMessaging.instance.requestPermission();

  // firebase_messaging 17 khuyến khích chuyển sang Firebase Installation ID (register/onRegistered), nhưng backend
  // gửi theo FCM token và API token vẫn là mặc định trên Android, iOS khi app không bật chế độ đăng ký bằng FID.
  // ignore: deprecated_member_use
  Future<String?> getToken() => FirebaseMessaging.instance.getToken();

  // ignore: deprecated_member_use
  Future<void> deleteToken() => FirebaseMessaging.instance.deleteToken();

  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  /// Thông báo tới khi app đang mở. Hệ điều hành không tự hiện, app phải tự báo.
  Stream<PushMessage> get onForegroundMessage => FirebaseMessaging.onMessage.map(_convert);

  /// Người dùng chạm thông báo khi app đang chạy nền.
  Stream<PushMessage> get onMessageOpened => FirebaseMessaging.onMessageOpenedApp.map(_convert);

  /// Thông báo đã mở app từ trạng thái tắt hẳn (null nếu app được mở bình thường).
  Future<PushMessage?> getInitialMessage() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    return message == null ? null : _convert(message);
  }

  static PushMessage _convert(RemoteMessage message) {
    return PushMessage(title: message.notification?.title, body: message.notification?.body, data: message.data);
  }
}
