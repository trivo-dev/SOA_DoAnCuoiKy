import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../services/wallet_service.dart';

typedef WalletRecipient = ({
  int userId,
  String walletId,
  String accountName,
  String walletName,
  String provider,
  String identifier,
});

class WalletReceiveQr extends StatelessWidget {
  const WalletReceiveQr({super.key, required this.wallet, required this.accountId, required this.accountName});

  final WalletRecord wallet;
  final int accountId;
  final String accountName;

  @override
  Widget build(BuildContext context) {
    final data = jsonEncode({
      'kind': 'expensesnap_wallet',
      'user_id': accountId,
      'account_name': accountName,
      'wallet_id': int.parse(wallet.id),
      'wallet_name': wallet.name,
      'provider': wallet.connectionProvider,
      'identifier': wallet.connectionIdentifier,
    });
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF5),
      appBar: AppBar(backgroundColor: const Color(0xFFFFFAF5), title: Text('QR nhận tiền · ${wallet.name}')),
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: QrImageView(data: data, size: 250),
                ),
                const SizedBox(height: 18),
                Text(
                  accountName.isEmpty ? wallet.name : accountName,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text('${wallet.name} · ${wallet.connectionProvider.isEmpty ? wallet.type : wallet.connectionProvider}'),
                const SizedBox(height: 8),
                Text(
                  wallet.isDemoConnection
                      ? '${wallet.connectionProvider} · ${wallet.connectionIdentifier}'
                      : 'Tài khoản $accountId · Ví ${wallet.id}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text('Chỉ dùng để nhận tiền trong ExpenseSnap demo.', textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WalletQrScanner extends StatefulWidget {
  const WalletQrScanner({super.key, required this.service});

  final WalletService service;

  @override
  State<WalletQrScanner> createState() => _WalletQrScannerState();
}

class _WalletQrScannerState extends State<WalletQrScanner> {
  final MobileScannerController _controller = MobileScannerController();
  final ImagePicker _imagePicker = ImagePicker();
  bool _resolving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _scanFromGallery() async {
    final image = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (image == null || !mounted) return;
    setState(() {
      _resolving = true;
      _error = null;
    });
    try {
      final capture = await _controller.analyzeImage(image.path);
      if (capture == null || capture.barcodes.isEmpty) {
        throw const FormatException('Không tìm thấy mã QR trong ảnh đã chọn.');
      }
      await _handleRaw(capture.barcodes.first.rawValue);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = 'Không quét được ảnh: $error';
      });
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_resolving) return;
    final raw = capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (raw == null) return;
    setState(() {
      _resolving = true;
      _error = null;
    });
    await _handleRaw(raw);
  }

  Future<void> _handleRaw(String? raw) async {
    if (raw == null) {
      if (mounted) {
        setState(() {
          _resolving = false;
          _error = 'QR không có dữ liệu.';
        });
      }
      return;
    }
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['kind'] != 'expensesnap_wallet' || data['user_id'] is! num || data['wallet_id'] is! num) {
        throw const FormatException('QR này không phải mã nhận tiền ExpenseSnap.');
      }
      final provider = data['provider'] as String? ?? '';
      final identifier = data['identifier'] as String? ?? '';
      final resolved = provider.isNotEmpty && identifier.isNotEmpty
          ? await widget.service.resolveRecipient(provider: provider, identifier: identifier)
          : (
              userId: (data['user_id'] as num).toInt(),
              walletId: '${(data['wallet_id'] as num).toInt()}',
              walletName: data['wallet_name'] as String? ?? 'Ví nhận',
              provider: provider,
              identifier: identifier,
            );
      final recipient = (
        userId: resolved.userId,
        walletId: resolved.walletId,
        accountName: data['account_name'] as String? ?? '',
        walletName: resolved.walletName,
        provider: resolved.provider,
        identifier: resolved.identifier,
      );
      final currentUserId = await widget.service.getAccountId();
      if (recipient.userId == currentUserId) {
        throw const FormatException(
          'QR này đang trỏ về chính tài khoản hiện tại. Hãy dùng QR được tạo trên backend dùng chung của hai tài khoản.',
        );
      }
      if (mounted) Navigator.pop<WalletRecipient>(context, recipient);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = 'Không đọc được mã nhận tiền: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Quét QR chuyển tiền'),
      actions: [
        IconButton(
          tooltip: 'Chọn ảnh QR từ thư viện',
          onPressed: _resolving ? null : _scanFromGallery,
          icon: const Icon(Icons.photo_library_outlined),
        ),
      ],
    ),
    body: Stack(
      children: [
        MobileScanner(controller: _controller, onDetect: _onDetect),
        if (_resolving) const Center(child: CircularProgressIndicator()),
        if (_error != null)
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(12),
              color: Colors.white,
              child: Text(_error!, textAlign: TextAlign.center),
            ),
          ),
      ],
    ),
  );
}
