import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import '../models/app_notification.dart';
import '../models/reminder_setting.dart';
import 'api_exception.dart';
import 'authorized_client.dart';

/// Gọi notification-service: thiết bị nhận thông báo đẩy, hộp thư và cài đặt nhắc ghi chép.
class NotificationService {
  NotificationService({AuthorizedClient? client}) : _client = client ?? AuthorizedClient();

  final AuthorizedClient _client;

  bool get isSignedIn => _client.isSignedIn;

  Future<void> registerDevice({required String token, required String platform}) async {
    await _request('POST', ApiConstants.devices, body: {'fcm_token': token, 'platform': platform});
  }

  Future<void> unregisterDevice(String token) async {
    await _request('DELETE', '${ApiConstants.devices}${Uri.encodeComponent(token)}/');
  }

  Future<NotificationPage> listNotifications({int page = 1}) async {
    return NotificationPage.fromJson(await _request('GET', '${ApiConstants.notifications}?page=$page'));
  }

  Future<int> unreadCount() async {
    final body = await _request('GET', ApiConstants.notificationsUnreadCount);
    return body['unread'] as int;
  }

  Future<void> markRead(int id) async {
    await _request('POST', '${ApiConstants.notifications}$id/read/');
  }

  Future<void> markAllRead() async {
    await _request('POST', ApiConstants.notificationsReadAll);
  }

  Future<ReminderSetting> loadReminderSetting() async {
    return ReminderSetting.fromJson(await _request('GET', ApiConstants.reminderSettings));
  }

  Future<ReminderSetting> saveReminderSetting(ReminderSetting setting) async {
    return ReminderSetting.fromJson(await _request('PUT', ApiConstants.reminderSettings, body: setting.toJson()));
  }

  Future<Map<String, dynamic>> _request(String method, String path, {Map<String, dynamic>? body}) async {
    final response = await _client.send((client, token) async {
      final request = http.Request(method, Uri.parse('${ApiConstants.baseUrl}$path'))
        ..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(body);
      }
      return http.Response.fromStream(await client.send(request));
    });

    if (response.statusCode < 200 || response.statusCode >= 300) throw ApiException.fromResponse(response);
    if (response.bodyBytes.isEmpty) return const {};
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}
