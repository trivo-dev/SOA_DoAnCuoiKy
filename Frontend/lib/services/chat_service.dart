import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import '../models/chat_response.dart';
import 'api_exception.dart';
import 'authorized_client.dart';

class ChatService {
  ChatService({http.Client? client}) : _client = AuthorizedClient(client: client, timeout: const Duration(seconds: 60));

  final AuthorizedClient _client;

  Future<ChatResponse> ask(String question) async {
    final uri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.chat}');
    final response = await _client.send(
      (client, token) => client.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'question': question.trim()}),
      ),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    return ChatResponse.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }
}
