import 'dart:async';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import 'api_exception.dart';
import 'auth_service.dart';

/// Gửi request kèm JWT tới backend, dùng chung cho mọi service cần đăng nhập.
class AuthorizedClient {
  AuthorizedClient({http.Client? client, AuthSession? session, this.authService, this.timeout = ApiConstants.timeout})
    : _client = client ?? http.Client(),
      _session = session ?? AuthSession.instance;

  final http.Client _client;
  final AuthSession _session;
  final Duration timeout;

  /// Dùng để lấy lại JWT khi hết hạn; mặc định tạo AuthService dùng chung client và session.
  final AuthService? authService;

  bool get isSignedIn => _session.isSignedIn;

  /// Nếu JWT hết hạn (401) thì lấy JWT mới từ phiên Firebase và thử lại một lần.
  /// [request] được gọi lại ở lần thử thứ hai nên phải tạo request mới mỗi lần.
  Future<http.Response> send(Future<http.Response> Function(http.Client client, String token) request) async {
    final token = _session.accessToken;
    if (token == null) {
      throw const ApiException('Phiên đăng nhập đã hết. Vui lòng đăng nhập lại.');
    }

    var response = await _withTimeout(request(_client, token));
    if (response.statusCode == 401) {
      final renewer = authService ?? AuthService(client: _client, session: _session);
      await renewer.signInToBackend(forceRefresh: true);
      response = await _withTimeout(request(_client, _session.accessToken!));
    }
    return response;
  }

  Future<http.Response> _withTimeout(Future<http.Response> response) async {
    try {
      return await response.timeout(timeout);
    } on TimeoutException {
      throw ApiException.network;
    } on http.ClientException {
      throw ApiException.network;
    }
  }
}
