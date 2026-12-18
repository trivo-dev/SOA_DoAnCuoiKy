import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import '../models/report_summary.dart';
import 'api_exception.dart';
import 'authorized_client.dart';

class ReportService {
  ReportService({http.Client? client}) : _client = AuthorizedClient(client: client);

  final AuthorizedClient _client;

  Future<ReportSummary> getSummary({required String period, required DateTime date}) async {
    final path = period == 'day' ? ApiConstants.dailySummary : ApiConstants.summary;
    final uri = Uri.parse('${ApiConstants.baseUrl}$path')
        .replace(queryParameters: {'period': period, 'date': _date(date)});
    final response = await _client.send(
      (client, token) => client.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    return ReportSummary.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  Future<List<MonthlyBudget>> getBudgets(DateTime month) async {
    final uri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.budgets}')
        .replace(queryParameters: {'month': '${month.year}-${month.month.toString().padLeft(2, '0')}'});
    final response = await _client.send(
      (client, token) => client.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return rows.map((item) => MonthlyBudget.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<MonthlyBudget> saveMonthlyBudget({required DateTime month, required double limit, int? id}) async {
    final uri = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.budgets}${id == null ? '' : '$id/'}');
    final body = jsonEncode({
      'month': '${month.year}-${month.month.toString().padLeft(2, '0')}-01',
      'category_id': '',
      'category_name': '',
      'limit_amount': limit.toStringAsFixed(2),
    });
    final response = await _client.send((client, token) {
      final headers = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
      return id == null
          ? client.post(uri, headers: headers, body: body)
          : client.put(uri, headers: headers, body: body);
    });
    if (response.statusCode != 200 && response.statusCode != 201) throw ApiException.fromResponse(response);
    return MonthlyBudget.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  static String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
