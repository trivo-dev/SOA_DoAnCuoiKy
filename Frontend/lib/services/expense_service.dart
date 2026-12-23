import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../core/constants/api_constants.dart';
import '../models/expense.dart';
import 'api_exception.dart';
import 'auth_service.dart';
import 'authorized_client.dart';

class ExpenseService {
  ExpenseService({
    http.Client? client,
    AuthSession? session,
    AuthService? authService,
    FirebaseAuth? firebaseAuth,
    FirebaseStorage? storage,
  }) : _client = AuthorizedClient(client: client, session: session, authService: authService),
       _authProvider = firebaseAuth == null ? (() => FirebaseAuth.instance) : (() => firebaseAuth),
       _storageProvider = storage == null ? (() => FirebaseStorage.instance) : (() => storage);

  final AuthorizedClient _client;
  final FirebaseAuth Function() _authProvider;
  final FirebaseStorage Function() _storageProvider;

  Future<ExpensePage> listExpenses({
    int page = 1,
    String? query,
    int? categoryId,
    int? walletId,
    String? status,
    bool hasReceipt = false,
    DateTime? from,
    DateTime? to,
  }) async {
    final params = <String, String>{'page': '$page'};
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (categoryId != null) params['category'] = '$categoryId';
    if (walletId != null) params['wallet_id'] = '$walletId';
    if (status != null && status.isNotEmpty) params['status'] = status;
    if (hasReceipt) params['has_receipt'] = 'true';
    if (from != null) params['from'] = _dateOnly(from);
    if (to != null) params['to'] = _dateOnly(to);
    final uri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.expenses}').replace(queryParameters: params);
    final response = await _client.send(
      (client, token) => client.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is List) {
      final items = body.map((item) => ExpenseEntry.fromJson(item as Map<String, dynamic>)).toList();
      return ExpensePage(items: items, count: items.length, page: page, hasNext: false);
    }
    final data = body as Map<String, dynamic>;
    final items = (data['results'] as List<dynamic>)
        .map((item) => ExpenseEntry.fromJson(item as Map<String, dynamic>))
        .toList();
    return ExpensePage(
      items: items,
      count: (data['count'] as num?)?.toInt() ?? items.length,
      page: page,
      hasNext: data['next'] != null,
    );
  }

  Future<List<ExpenseCategory>> listCategories() async {
    final response = await _get(ApiConstants.categories);
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    final rows = body is List ? body : (body as Map<String, dynamic>)['results'] as List<dynamic>;
    return rows.map((item) => ExpenseCategory.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<List<WalletChoice>> listWallets() async {
    final response = await _get(ApiConstants.wallets);
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    final rows = body is List ? body : (body as Map<String, dynamic>)['results'] as List<dynamic>;
    return rows
        .map((item) => WalletChoice.fromJson(item as Map<String, dynamic>))
        .where((wallet) => !wallet.isArchived)
        .toList();
  }

  Future<ExpenseEntry> createExpense({
    required int walletId,
    required int categoryId,
    required int amount,
    required DateTime spentAt,
    String merchant = '',
    String note = '',
    XFile? receiptImage,
    int? scanJobId,
    String? clientRequestId,
  }) async {
    final imagePath = receiptImage == null ? null : await _uploadImage(receiptImage);
    try {
      final response = await _sendJson('POST', ApiConstants.expenses, {
        ..._payload(walletId, categoryId, amount, spentAt, merchant, note),
        'receipt_image_path': ?imagePath,
        'scan_job_id': ?scanJobId,
        'client_request_id': ?clientRequestId,
      });
      if (response.statusCode != 201 && response.statusCode != 200) throw ApiException.fromResponse(response);
      final expense = ExpenseEntry.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
      if (response.statusCode == 200 && imagePath != null && expense.receiptImagePath != imagePath) {
        await _deleteImageQuietly(imagePath);
      }
      return expense;
    } catch (_) {
      if (imagePath != null) await _deleteImageQuietly(imagePath);
      rethrow;
    }
  }

  Future<Map<int, Map<String, dynamic>>> savedScanLinks(List<int> scanJobIds) async {
    if (scanJobIds.isEmpty) return {};
    final uri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.expenses}scan-links/')
        .replace(queryParameters: {'scan_job_ids': scanJobIds.join(',')});
    final response = await _client.send(
      (client, token) => client.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return {for (final row in rows) (row as Map<String, dynamic>)['scan_job_id'] as int: row};
  }

  Future<ExpenseEntry> updateExpense({
    required ExpenseEntry expense,
    int? walletId,
    int? categoryId,
    int? amount,
    DateTime? spentAt,
    String? merchant,
    String? note,
    XFile? receiptImage,
    bool removeReceiptImage = false,
  }) async {
    final imagePath = receiptImage == null ? null : await _uploadImage(receiptImage, expenseId: expense.id);
    final pathToSend = removeReceiptImage ? '' : imagePath;
    final payload = <String, dynamic>{
      'wallet_id': ?walletId,
      'category': ?categoryId,
      'amount': ?amount,
      if (spentAt != null) 'spent_at': _dateOnly(spentAt),
      if (merchant != null) 'merchant': merchant.trim(),
      if (note != null) 'note': note.trim(),
      'receipt_image_path': ?pathToSend,
    };
    try {
      final response = await _sendJson('PATCH', '${ApiConstants.expenses}${expense.id}/', payload);
      if (response.statusCode != 202) throw ApiException.fromResponse(response);
      return ExpenseEntry.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
    } catch (_) {
      if (imagePath != null) await _deleteImageQuietly(imagePath);
      rethrow;
    }
  }

  Future<void> deleteExpense(ExpenseEntry expense) async {
    final response = await _client.send(
      (client, token) => client.delete(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.expenses}${expense.id}/'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode == 204) {
      if (expense.receiptImagePath.isNotEmpty) await _deleteImageQuietly(expense.receiptImagePath);
      return;
    }
    if (response.statusCode != 202) throw ApiException.fromResponse(response);
  }

  Future<String> imageDownloadUrl(String path) => _storageProvider().ref(path).getDownloadURL();

  static Map<String, dynamic> _payload(
    int walletId,
    int categoryId,
    int amount,
    DateTime spentAt,
    String merchant,
    String note,
  ) => {
    'wallet_id': walletId,
    'category': categoryId,
    'amount': amount,
    'spent_at': _dateOnly(spentAt),
    'merchant': merchant.trim(),
    'note': note.trim(),
  };

  Future<http.Response> _get(String path) => _client.send(
    (client, token) =>
        client.get(Uri.parse('${ApiConstants.baseUrl}$path'), headers: {'Authorization': 'Bearer $token'}),
  );

  Future<http.Response> _sendJson(String method, String path, Map<String, dynamic> body) => _client.send(
    (client, token) => method == 'POST'
        ? client.post(
            Uri.parse('${ApiConstants.baseUrl}$path'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
        : client.patch(
            Uri.parse('${ApiConstants.baseUrl}$path'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          ),
  );

  Future<String> _uploadImage(XFile image, {int? expenseId}) async {
    final user = _authProvider().currentUser;
    if (user == null) throw const ApiException('Phiên đăng nhập Firebase đã hết. Vui lòng đăng nhập lại.');
    final safeName = image.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path = 'users/${user.uid}/expenses/${expenseId ?? 'new'}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    final metadata = SettableMetadata(contentType: image.mimeType ?? 'image/jpeg');
    try {
      await _storageProvider().ref(path).putData(await image.readAsBytes(), metadata);
      return path;
    } on FirebaseException catch (error) {
      await _deleteImageQuietly(path);
      if (error.code == 'unauthorized' || error.code == 'permission-denied') {
        throw const ApiException(
          'Firebase Storage đang từ chối quyền tải ảnh. Hãy đăng rules trong Frontend/storage.rules '
          'lên đúng Firebase project, rồi đăng nhập lại ứng dụng.',
        );
      }
      throw ApiException('Không tải được ảnh lên Firebase Storage: ${error.message ?? error.code}');
    }
  }

  Future<void> _deleteImageQuietly(String path) async {
    try {
      await _storageProvider().ref(path).delete();
    } on FirebaseException catch (error) {
      if (error.code != 'object-not-found') debugPrint('Không xóa được ảnh khoản chi: ${error.code}');
    }
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
