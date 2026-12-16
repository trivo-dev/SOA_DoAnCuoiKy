/// Một thông báo trong hộp thư (notification-service).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.data,
    required this.createdAt,
    this.readAt,
  });

  final int id;
  final String kind;
  final String title;
  final String body;

  /// Màn hình cần mở và id của đối tượng, ví dụ `{"screen": "scan", "scan_id": 5}`.
  final Map<String, dynamic> data;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  AppNotification markedRead() {
    return AppNotification(
      id: id,
      kind: kind,
      title: title,
      body: body,
      data: data,
      createdAt: createdAt,
      readAt: readAt ?? DateTime.now(),
    );
  }

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final readAt = json['read_at'] as String?;
    return AppNotification(
      id: json['id'] as int,
      kind: json['kind'] as String,
      title: json['title'] as String,
      body: json['body'] as String,
      data: json['data'] as Map<String, dynamic>,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      readAt: readAt == null ? null : DateTime.parse(readAt).toLocal(),
    );
  }
}

/// Một trang của hộp thư.
class NotificationPage {
  const NotificationPage({required this.items, required this.hasMore});

  final List<AppNotification> items;
  final bool hasMore;

  factory NotificationPage.fromJson(Map<String, dynamic> json) {
    return NotificationPage(
      items: (json['results'] as List<dynamic>)
          .map((item) => AppNotification.fromJson(item as Map<String, dynamic>))
          .toList(),
      hasMore: json['next'] != null,
    );
  }
}
