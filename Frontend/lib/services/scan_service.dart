import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import '../models/scan_job.dart';
import 'api_exception.dart';
import 'auth_service.dart';
import 'authorized_client.dart';

class ScanService {
  ScanService({http.Client? client, AuthSession? session, AuthService? authService})
    : _client = AuthorizedClient(client: client, session: session, authService: authService);

  final AuthorizedClient _client;

  Future<List<ScanJob>> listScans() async {
    final response = await _client.send(
      (client, token) => client.get(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.scans}'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final rows = decoded is List ? decoded : (decoded as Map<String, dynamic>)['results'] as List<dynamic>;
    return rows.map((row) => ScanJob.fromJson(row as Map<String, dynamic>)).toList();
  }

  Future<ScanJob> createScan(int receiptId) async {
    final response = await _client.send(
      (client, token) => client.post(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.scans}'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'receipt_id': receiptId}),
      ),
    );
    if (response.statusCode != 202) throw ApiException.fromResponse(response);
    return ScanJob.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  Future<ScanJob> getScan(int scanId) async {
    final response = await _client.send(
      (client, token) => client.get(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.scans}$scanId/'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    return ScanJob.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  Future<ScanJob> scanReceipt(int receiptId, {Duration waitLimit = const Duration(seconds: 100)}) async {
    final queued = await createScan(receiptId);
    final deadline = DateTime.now().add(waitLimit);
    var job = queued;
    while (job.status == 'queued' || job.status == 'processing') {
      if (DateTime.now().isAfter(deadline)) {
        throw const ApiException('Quét hóa đơn đang mất thời gian. Bạn có thể thử lại sau.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      job = await getScan(job.id);
    }
    return job;
  }

  Future<void> submitFeedback(int scanId, {required int totalAmount}) async {
    final response = await _client.send(
      (client, token) => client.post(
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.scans}$scanId/feedback/'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'total_amount': totalAmount}),
      ),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
  }
}
