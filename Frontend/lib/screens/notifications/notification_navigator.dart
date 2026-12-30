import 'package:flutter/material.dart';

import '../../services/push_messaging.dart';
import '../receipt_capture/receipt_capture_screen.dart';
import '../budget/budget_screen.dart';
import 'notifications_screen.dart';

/// Mở màn hình tương ứng với `data` của thông báo, dùng chung cho thông báo đẩy và hộp thư.
class NotificationNavigator {
  NotificationNavigator._();

  /// Gắn vào MaterialApp để mở màn hình từ thông báo đẩy, nơi không có BuildContext.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Màn hình theo `data['screen']` do notification-service gửi, hoặc null nếu app chưa có màn hình đó.
  /// Khi làm xong màn hình ngân sách (budget), quét hóa đơn (scan), khoản chi (expense), ví (wallet)
  /// thì thêm một dòng ở đây, id nằm trong `data`, ví dụ `data['scan_id']`.
  static Widget? screenFor(Map<String, dynamic> data) {
    return switch (data['screen']) {
      'add_expense' => const ReceiptCaptureScreen(),
      'budget' => const BudgetScreen(),
      _ => null,
    };
  }

  /// Chạm thông báo đẩy: mở đúng màn hình, chưa có màn hình thì mở hộp thư.
  static void openPush(PushMessage message) {
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => screenFor(message.data) ?? const NotificationsScreen()),
    );
  }
}
