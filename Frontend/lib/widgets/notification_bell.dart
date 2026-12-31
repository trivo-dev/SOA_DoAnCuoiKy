import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../core/theme/app_theme.dart';
import '../screens/notifications/notifications_screen.dart';
import '../services/api_exception.dart';
import '../services/notification_service.dart';
import '../services/push_messaging.dart';
import '../services/push_service.dart';

/// Chuông mở hộp thư, kèm số thông báo chưa đọc. Thông báo tới khi app đang mở thì hiện SnackBar.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.onOpenPush, this.notificationService, this.pushService});

  /// Người dùng bấm "Xem" trên SnackBar của thông báo vừa tới.
  final void Function(PushMessage message) onOpenPush;
  final NotificationService? notificationService;
  final PushService? pushService;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  late final NotificationService _service = widget.notificationService ?? NotificationService();
  late final StreamSubscription<PushMessage> _subscription;
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _subscription = (widget.pushService ?? PushService.instance).foregroundMessages.listen(_onMessage);
    _refresh();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final unread = await _service.unreadCount();
      if (mounted) setState(() => _unread = unread);
    } on ApiException {
      // Không tải được số chưa đọc thì giữ số cũ, hộp thư vẫn mở được
    }
  }

  void _onMessage(PushMessage message) {
    _refresh();
    if (message.data['kind'] == 'wallet_transfer' || defaultTargetPlatform == TargetPlatform.android) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text([message.title, message.body].nonNulls.join('\n')),
        persist: false,
        action: SnackBarAction(label: 'Xem', onPressed: () => widget.onOpenPush(message)),
      ),
    );
  }

  Future<void> _openInbox() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Thông báo',
      visualDensity: VisualDensity.compact,
      onPressed: _openInbox,
      icon: Badge(
        isLabelVisible: _unread > 0,
        backgroundColor: AppColors.primary,
        label: Text(_unread > 99 ? '99+' : '$_unread'),
        child: const Icon(Icons.notifications_none, color: AppColors.textPrimary),
      ),
    );
  }
}
