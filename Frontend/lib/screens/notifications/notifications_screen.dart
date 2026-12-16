import 'package:flutter/material.dart';

import '../../models/app_notification.dart';
import '../../services/api_exception.dart';
import '../../services/notification_service.dart';
import '../../widgets/status_message.dart';
import 'notification_navigator.dart';
import 'widgets/notification_tile.dart';

/// Hộp thư thông báo trong 30 ngày gần nhất (FR-46).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.notificationService});

  final NotificationService? notificationService;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationService _service = widget.notificationService ?? NotificationService();

  List<AppNotification> _items = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  bool get _hasUnread => _items.any((item) => !item.isRead);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final result = await _service.listNotifications();
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _hasMore = result.hasMore;
        _page = 1;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      // Đang có danh sách cũ thì giữ lại, chỉ báo lỗi
      if (_items.isNotEmpty) _showMessage(error.message);
      setState(() {
        _loading = false;
        _error = _items.isEmpty ? error.message : null;
      });
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _reload();
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final result = await _service.listNotifications(page: _page + 1);
      if (!mounted) return;
      // Có thông báo mới tới giữa hai lần tải thì trang sau lặp lại vài mục của trang trước
      final knownIds = _items.map((item) => item.id).toSet();
      setState(() {
        _items = [..._items, ...result.items.where((item) => !knownIds.contains(item.id))];
        _hasMore = result.hasMore;
        _page++;
      });
    } on ApiException catch (error) {
      _showMessage(error.message);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(AppNotification notification) {
    if (!notification.isRead) _markRead(notification);
    final screen = NotificationNavigator.screenFor(notification.data);
    if (screen == null) {
      _showMessage('Màn hình chi tiết sẽ được phát triển ở Sprint sau.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> _markRead(AppNotification notification) async {
    try {
      await _service.markRead(notification.id);
      if (!mounted) return;
      setState(() {
        _items = [for (final item in _items) item.id == notification.id ? item.markedRead() : item];
      });
    } on ApiException {
      // Thông báo vẫn ở trạng thái chưa đọc, lần chạm sau sẽ thử lại
    }
  }

  Future<void> _markAllRead() async {
    try {
      await _service.markAllRead();
      if (!mounted) return;
      setState(() => _items = [for (final item in _items) item.markedRead()]);
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông báo'),
        actions: [
          IconButton(
            tooltip: 'Đọc tất cả',
            onPressed: _hasUnread ? _markAllRead : null,
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: StatusMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Không tải được thông báo',
          message: _error,
          actionLabel: 'Thử lại',
          onAction: _retry,
        ),
      );
    }
    final hasLastRow = _items.isEmpty || _hasMore;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _items.length + (hasLastRow ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, index) => index < _items.length
            ? NotificationTile(notification: _items[index], onTap: () => _open(_items[index]))
            : _buildLastRow(),
      ),
    );
  }

  Widget _buildLastRow() {
    if (_items.isEmpty) {
      return const StatusMessage(
        icon: Icons.notifications_none,
        title: 'Chưa có thông báo nào',
        message: 'Cảnh báo ngân sách, kết quả đọc hóa đơn và lời nhắc ghi chép sẽ xuất hiện ở đây.',
      );
    }
    return Center(
      child: _loadingMore
          ? const CircularProgressIndicator()
          : TextButton(onPressed: _loadMore, child: const Text('Xem thêm')),
    );
  }
}
