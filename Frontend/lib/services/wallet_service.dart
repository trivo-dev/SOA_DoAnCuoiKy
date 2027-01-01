import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import 'api_exception.dart';
import 'auth_service.dart';
import 'authorized_client.dart';

class WalletRecord {
  const WalletRecord({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    required this.note,
    required this.createdAt,
    this.connectionProvider = '',
    this.connectionIdentifier = '',
    this.isDemoConnection = false,
    this.isDefault = false,
  });
  final String id;
  final String name;
  final String type;
  final int balance;
  final String note;
  final DateTime? createdAt;
  final String connectionProvider;
  final String connectionIdentifier;
  final bool isDemoConnection;
  final bool isDefault;

  factory WalletRecord.fromJson(Map<String, dynamic> json) => WalletRecord(
    id: '${json['id']}',
    name: json['name'] as String? ?? '',
    type: json['type'] as String? ?? 'Khác',
    balance: (json['balance'] as num?)?.toInt() ?? 0,
    note: json['note'] as String? ?? '',
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal(),
    connectionProvider: json['connection_provider'] as String? ?? '',
    connectionIdentifier: json['connection_identifier'] as String? ?? '',
    isDemoConnection: json['is_demo_connection'] as bool? ?? false,
    isDefault: json['is_default'] as bool? ?? false,
  );
}

class WalletLedgerEntry {
  const WalletLedgerEntry({
    required this.id,
    required this.walletId,
    required this.kind,
    required this.amount,
    required this.balanceAfter,
    required this.description,
    required this.createdAt,
    required this.sourceKey,
  });
  final int id;
  final String walletId;
  final String kind;
  final int amount;
  final int balanceAfter;
  final String description;
  final DateTime? createdAt;
  final String sourceKey;
  factory WalletLedgerEntry.fromJson(Map<String, dynamic> json) => WalletLedgerEntry(
    id: (json['id'] as num).toInt(),
    walletId: '${json['wallet_id']}',
    kind: json['kind'] as String,
    amount: (json['amount'] as num).toInt(),
    balanceAfter: (json['balance_after'] as num).toInt(),
    description: json['description'] as String? ?? '',
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
    sourceKey: json['source_key'] as String? ?? '',
  );
}

class WalletIncomeRecord {
  const WalletIncomeRecord({
    required this.id,
    required this.walletId,
    required this.amount,
    required this.description,
    required this.createdAt,
  });

  final int id;
  final String walletId;
  final int amount;
  final String description;
  final DateTime createdAt;

  factory WalletIncomeRecord.fromJson(Map<String, dynamic> json) => WalletIncomeRecord(
    id: (json['id'] as num).toInt(),
    walletId: '${json['wallet_id']}',
    amount: (json['amount'] as num).toInt(),
    description: json['description'] as String? ?? '',
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

class WalletOpeningRecord {
  const WalletOpeningRecord({
    required this.id,
    required this.walletId,
    required this.walletName,
    required this.amount,
    required this.createdAt,
  });

  final int id;
  final String walletId;
  final String walletName;
  final int amount;
  final DateTime createdAt;
}

class WalletService {
  WalletService({http.Client? client, AuthSession? session, AuthService? authService})
    : _client = AuthorizedClient(client: client, session: session, authService: authService);
  final AuthorizedClient _client;
  static const _wallets = '/api/wallets/';
  static const _incomes = '/api/incomes/';
  static const _transfers = '/api/transfers/';
  static const _account = '/api/wallets/account/';

  Future<http.Response> _send(String method, String path, {Map<String, dynamic>? body}) =>
      _client.send((client, token) {
        final uri = Uri.parse('${ApiConstants.baseUrl}$path');
        final headers = {'Authorization': 'Bearer $token', if (body != null) 'Content-Type': 'application/json'};
        final encoded = body == null ? null : jsonEncode(body);
        return switch (method) {
          'GET' => client.get(uri, headers: headers),
          'POST' => client.post(uri, headers: headers, body: encoded),
          'PATCH' => client.patch(uri, headers: headers, body: encoded),
          'DELETE' => client.delete(uri, headers: headers),
          _ => throw ArgumentError('Unsupported HTTP method'),
        };
      });

  dynamic _decode(http.Response response, Set<int> success) {
    if (!success.contains(response.statusCode)) throw ApiException.fromResponse(response);
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<List<WalletRecord>> getWallets() async {
    final response = _decode(await _send('GET', _wallets), {200});
    // DRF may return a raw array or a paginated object containing `results`.
    final dynamic rows = response is List
        ? response
        : response is Map<String, dynamic>
        ? response['results']
        : null;
    if (rows is! List) {
      throw const FormatException('Wallet list response is not an array.');
    }
    return rows.map((row) => WalletRecord.fromJson(row as Map<String, dynamic>)).toList();
  }

  Future<List<WalletIncomeRecord>> getIncomes() async {
    final response = _decode(await _send('GET', _incomes), {200});
    final dynamic rows = response is List
        ? response
        : response is Map<String, dynamic>
        ? response['results']
        : null;
    if (rows is! List) throw const FormatException('Income list response is not an array.');
    return rows.map((row) => WalletIncomeRecord.fromJson(row as Map<String, dynamic>)).toList();
  }

  Future<List<WalletOpeningRecord>> getOpeningBalances() async {
    final wallets = await getWallets();
    final ledgers = await Future.wait(wallets.map((wallet) => getLedger(wallet.id)));
    final openings = <WalletOpeningRecord>[];
    for (var index = 0; index < wallets.length; index++) {
      final reversedOpeningIds = ledgers[index]
          .where((entry) => entry.sourceKey.startsWith('opening-reversal:'))
          .map((entry) => entry.sourceKey.substring('opening-reversal:'.length))
          .toSet();
      for (final entry in ledgers[index]) {
        if (entry.kind != 'OPENING' ||
            entry.amount <= 0 ||
            entry.createdAt == null ||
            reversedOpeningIds.contains('${entry.id}')) {
          continue;
        }
        openings.add(
          WalletOpeningRecord(
            id: entry.id,
            walletId: wallets[index].id,
            walletName: wallets[index].name,
            amount: entry.amount,
            createdAt: (wallets[index].createdAt ?? entry.createdAt)!.toLocal(),
          ),
        );
      }
    }
    return openings;
  }

  Future<int> getAccountId() async {
    final body = _decode(await _send('GET', _account), {200}) as Map<String, dynamic>;
    final value = body['user_id'];
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw const FormatException('Account response has an invalid user_id.');
  }

  Future<({int userId, String walletId, String walletName, String provider, String identifier})> resolveRecipient({
    required String provider,
    required String identifier,
  }) async {
    final query = Uri(queryParameters: {'provider': provider, 'identifier': identifier}).query;
    final body = _decode(await _send('GET', '${_wallets}recipient/?$query'), {200}) as Map<String, dynamic>;
    return (
      userId: (body['user_id'] as num).toInt(),
      walletId: '${body['wallet_id']}',
      walletName: body['wallet_name'] as String? ?? '',
      provider: body['provider'] as String? ?? provider,
      identifier: body['identifier'] as String? ?? identifier,
    );
  }

  Future<WalletRecord> createWallet({
    required String name,
    required String type,
    required int balance,
    required String note,
    String connectionProvider = '',
    String connectionIdentifier = '',
    bool isDemoConnection = false,
  }) async => WalletRecord.fromJson(
    _decode(
      await _send(
        'POST',
        _wallets,
        body: {
          'name': name,
          'type': type,
          'opening_balance': balance,
          'note': note,
          'connection_provider': connectionProvider,
          'connection_identifier': connectionIdentifier,
          'is_demo_connection': isDemoConnection,
        },
      ),
      {201},
    ) as Map<String, dynamic>,
  );

  Future<WalletRecord> updateWallet({
    required String id,
    required String name,
    required String type,
    required int balance,
    required String note,
  }) async => WalletRecord.fromJson(
    _decode(
      await _send('PATCH', '$_wallets$id/', body: {'name': name, 'type': type, 'balance': balance, 'note': note}),
      {200},
    ) as Map<String, dynamic>,
  );

  Future<void> archiveWallet(String id) async {
    _decode(await _send('DELETE', '$_wallets$id/'), {204});
  }

  Future<List<WalletLedgerEntry>> getLedger(String walletId) async {
    final data = _decode(await _send('GET', '$_wallets$walletId/ledger/'), {200}) as List<dynamic>;
    return data.map((row) => WalletLedgerEntry.fromJson(row as Map<String, dynamic>)).toList();
  }

  Future<void> deleteOpeningBalance({required String walletId, required int entryId}) async {
    _decode(await _send('DELETE', '$_wallets$walletId/opening-balance/$entryId/'), {204});
  }

  Future<void> updateOpeningBalance({
    required String walletId,
    required int entryId,
    required String name,
    required int amount,
    required DateTime createdAt,
  }) async {
    _decode(
      await _send(
        'PATCH',
        '$_wallets$walletId/opening-balance/$entryId/',
        body: {'name': name, 'amount': amount, 'created_at': createdAt.toIso8601String()},
      ),
      {200},
    );
  }

  Future<void> addIncome({
    required String walletId,
    required int amount,
    required String description,
    required String idempotencyKey,
  }) async {
    _decode(
      await _send(
        'POST',
        _incomes,
        body: {
          'wallet_id': int.parse(walletId),
          'amount': amount,
          'description': description,
          'idempotency_key': idempotencyKey,
        },
      ),
      {200, 201},
    );
  }

  Future<WalletIncomeRecord> updateIncome({
    required int id,
    String? walletId,
    int? amount,
    String? description,
    DateTime? createdAt,
  }) async {
    final response = _decode(
      await _send(
        'PATCH',
        '$_incomes$id/',
        body: {
          'wallet_id': ?(walletId == null ? null : int.parse(walletId)),
          'amount': ?amount,
          'description': ?description,
          'created_at': ?createdAt?.toIso8601String(),
        },
      ),
      {200},
    ) as Map<String, dynamic>;
    return WalletIncomeRecord.fromJson(response);
  }

  Future<void> deleteIncome(int id) async {
    _decode(await _send('DELETE', '$_incomes$id/'), {204});
  }

  Future<void> transfer({
    required String sourceWalletId,
    required String destinationWalletId,
    int? recipientUserId,
    String senderName = '',
    String recipientName = '',
    required int amount,
    required String note,
    required String idempotencyKey,
  }) async {
    _decode(
      await _send(
        'POST',
        _transfers,
        body: {
          'source_wallet_id': int.parse(sourceWalletId),
          'destination_wallet_id': int.parse(destinationWalletId),
          'recipient_user_id': ?recipientUserId,
          'sender_name': senderName,
          'recipient_name': recipientName,
          'amount': amount,
          'note': note,
          'idempotency_key': idempotencyKey,
        },
      ),
      {200, 201},
    );
  }
}
