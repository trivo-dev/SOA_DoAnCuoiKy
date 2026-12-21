import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../core/constants/api_constants.dart';
import '../models/receipt.dart';
import 'api_exception.dart';
import 'auth_service.dart';
import 'authorized_client.dart';

class ReceiptService {
  ReceiptService({http.Client? client, AuthSession? session, AuthService? authService})
    : _client = AuthorizedClient(client: client, session: session, authService: authService);

  final AuthorizedClient _client;

  Future<int> getReceiptCount() async {
    final response = await _client.send(
      (client, token) => client.get(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.receipts}stats/'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return body['total'] as int;
  }

  /// Receipts of the signed-in user, newest first.
  Future<List<Receipt>> listReceipts() async {
    final response = await _client.send(
      (client, token) => client.get(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.receipts}'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );

    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return body.map((item) => Receipt.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<Receipt> uploadReceipt(XFile image) async {
    // readAsBytes works on mobile, desktop and web alike
    final bytes = await image.readAsBytes();

    final response = await _client.send((client, token) async {
      // MultipartRequest chỉ gửi được một lần, nên tạo mới cho mỗi lần thử
      final request = http.MultipartRequest('POST', Uri.parse('${ApiConstants.baseUrl}${ApiConstants.receipts}'))
        ..headers['Authorization'] = 'Bearer $token'
        ..files.add(http.MultipartFile.fromBytes('image', bytes, filename: image.name));
      return http.Response.fromStream(await client.send(request));
    });

    if (response.statusCode != 201) throw ApiException.fromResponse(response);
    return Receipt.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  Future<void> deleteReceipt(int receiptId) async {
    final response = await _client.send(
      (client, token) => client.delete(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.receipts}$receiptId/'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode != 204) throw ApiException.fromResponse(response);
  }

  Future<XFile> downloadReceiptImage(Receipt receipt) async {
    final response = await _client.send(
      (client, token) => client.get(Uri.parse(receipt.imageUrl), headers: {'Authorization': 'Bearer $token'}),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    return XFile.fromData(response.bodyBytes, name: 'receipt_${receipt.id}.jpg', mimeType: 'image/jpeg');
  }
}
