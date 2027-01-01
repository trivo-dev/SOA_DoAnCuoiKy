import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/theme/app_theme.dart';
import '../../services/wallet_service.dart';
import '../../services/personal_profile_service.dart';
import '../../services/push_messaging.dart';
import '../../services/push_service.dart';
import '../notifications/notifications_screen.dart';
import 'wallet_creation_screen.dart';
import 'wallet_edit_screen.dart';
import 'wallet_qr_transfer_flow.dart';
import 'wallet_receive_qr.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  static const ink = Color(0xFF302923);
  static const muted = Color(0xFF93877E);
  static const red = Color(0xFFBA3020);
  static const canvas = Color(0xFFF8F5EF);
  static const border = Color(0xFFEDE6DD);
  final WalletService _service = WalletService();
  List<WalletRecord> wallets = [];
  final Set<String> _deletingWalletIds = {};
  bool _loading = true;
  String? _loadError;
  int? _accountId;
  String? _transferNotice;
  Timer? _transferNoticeTimer;
  StreamSubscription<PushMessage>? _pushSubscription;

  int get total => wallets.fold(0, (sum, item) => sum + item.balance);

  @override
  void initState() {
    super.initState();
    _pushSubscription = PushService.instance.foregroundMessages.listen((message) {
      if (message.data['kind'] != 'wallet_transfer') return;
      final title = message.title?.trim();
      _showTransferNotice(title == null || title.isEmpty ? 'Có giao dịch chuyển tiền mới.' : title);
    });
    _loadWallets();
  }

  @override
  void dispose() {
    _transferNoticeTimer?.cancel();
    _pushSubscription?.cancel();
    super.dispose();
  }

  void _showTransferNotice(String message) {
    _transferNoticeTimer?.cancel();
    setState(() => _transferNotice = message);
    _transferNoticeTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _transferNotice = null);
    });
  }

  void _openNotificationInbox() {
    _transferNoticeTimer?.cancel();
    setState(() => _transferNotice = null);
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
  }

  Future<void> _loadWallets() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final loadedWallets = await _service.getWallets();
      final accountId = await _service.getAccountId();
      if (!mounted) return;
      setState(() {
        wallets = loadedWallets;
        _accountId = accountId;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Không tải được danh sách ví. Hãy kiểm tra kết nối rồi thử lại.';
      });
    }
  }

  void _showProcessingStatus(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(minutes: 1),
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  void _showFinishedStatus(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> addWallet() async {
    final draft = await Navigator.of(context)
        .push<WalletDraft>(MaterialPageRoute(builder: (_) => const WalletCreationScreen()));
    if (draft == null || !mounted) return;

    _showProcessingStatus('Đang xử lý tạo ví và ghi nhận số dư ban đầu…');
    try {
      final wallet = await _service.createWallet(
        name: draft.name,
        type: draft.type,
        balance: draft.balance,
        note: draft.note,
        connectionProvider: draft.connectionProvider,
        connectionIdentifier: draft.connectionIdentifier,
        isDemoConnection: draft.isDemoConnection,
      );
      if (!mounted) return;
      setState(() => wallets = [...wallets, wallet]);
      _showFinishedStatus('Đã ghi nhận ví và số dư ban đầu.');
    } catch (_) {
      if (!mounted) return;
      _showFinishedStatus('Không lưu được ví. Hãy kiểm tra kết nối rồi thử lại.');
    }
  }

  Future<void> editWallet(WalletRecord wallet) async {
    final result = await Navigator.of(context)
        .push<WalletEditResult>(MaterialPageRoute(builder: (_) => WalletEditScreen(wallet: wallet)));
    if (result == null || !mounted) return;

    if (result.archived) {
      setState(() => wallets = wallets.where((item) => item.id != wallet.id).toList());
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã lưu trữ ví')));
    } else if (result.wallet != null) {
      setState(() {
        wallets = wallets.map((item) => item.id == result.wallet!.id ? result.wallet! : item).toList();
      });
    }
  }

  Future<void> deleteWallet(WalletRecord wallet) async {
    if (wallet.isDefault || _deletingWalletIds.contains(wallet.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF353535),
        title: Text(
          'Bạn có muốn xóa ví ${wallet.name}?',
          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
        ),
        content: const Text(
          'Ví sẽ bị ẩn khỏi danh sách ví đang sử dụng. Lịch sử giao dịch và dữ liệu liên quan vẫn được giữ lại.',
          style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('HỦY', style: TextStyle(color: Color(0xFF66BB6A))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'XÓA',
              style: TextStyle(color: Color(0xFF66BB6A), fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingWalletIds.add(wallet.id));
    try {
      await _service.archiveWallet(wallet.id);
      if (!mounted) return;
      setState(() {
        wallets = wallets.where((item) => item.id != wallet.id).toList();
        _deletingWalletIds.remove(wallet.id);
      });
      _showFinishedStatus('Đã xóa ví khỏi danh sách. Lịch sử giao dịch vẫn được giữ.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _deletingWalletIds.remove(wallet.id));
      _showFinishedStatus('Không xóa được ví. Hãy thử lại.');
    }
  }

  Future<void> addIncome() async {
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    String selectedId = wallets.first.id;
    final data = await showDialog<({String walletId, int amount, String note})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Ghi nhận khoản thu'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedId,
                decoration: const InputDecoration(labelText: 'Ví nhận'),
                items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (value) {
                  if (value != null) refresh(() => selectedId = value);
                },
              ),
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(labelText: 'Số tiền (VND)'),
              ),
              TextField(
                controller: noteController,
                decoration: const InputDecoration(labelText: 'Mô tả'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                FocusScope.of(dialogContext).unfocus();
                Navigator.pop(dialogContext);
              },
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), ''));
                if (amount == null || amount <= 0) return;
                FocusScope.of(dialogContext).unfocus();
                Navigator.pop(dialogContext, (walletId: selectedId, amount: amount, note: noteController.text.trim()));
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    // Wait for the dialog reverse animation to unmount its TextFields before disposing their controllers.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    amountController.dispose();
    noteController.dispose();
    if (data == null || !mounted) return;
    _showProcessingStatus('Đang ghi nhận khoản thu vào ví…');
    try {
      await _service.addIncome(
        walletId: data.walletId,
        amount: data.amount,
        description: data.note,
        idempotencyKey: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await _loadWallets();
      if (mounted) _showFinishedStatus('Khoản thu đã được ghi nhận.');
    } catch (error) {
      if (mounted) _showFinishedStatus('Không ghi được khoản thu: $error');
    }
  }

  Future<void> transferMoney({WalletRecipient? scannedRecipient}) async {
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final recipientUserController = TextEditingController();
    final recipientWalletController = TextEditingController();
    String sourceId = wallets.first.id;
    String destinationId = wallets.length > 1 ? wallets[1].id : wallets.first.id;
    String recipientName = scannedRecipient?.accountName.trim() ?? '';
    if (recipientName.isEmpty && scannedRecipient != null) recipientName = scannedRecipient.walletName;
    if (scannedRecipient != null) {
      recipientUserController.text = '${scannedRecipient.userId}';
      recipientWalletController.text = scannedRecipient.walletId;
    }
    bool crossAccount = scannedRecipient != null;
    final data = await showDialog<({String source, String destination, int? recipientUserId, int amount, String note})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Chuyển tiền'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (scannedRecipient == null)
                DropdownButtonFormField<bool>(
                  value: crossAccount,
                  decoration: const InputDecoration(labelText: 'Hình thức'),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('Giữa các ví của tôi')),
                    DropdownMenuItem(value: true, child: Text('Đến tài khoản khác')),
                  ],
                  onChanged: (value) {
                    if (value != null) refresh(() => crossAccount = value);
                  },
                ),
              DropdownButtonFormField<String>(
                value: sourceId,
                decoration: const InputDecoration(labelText: 'Từ ví'),
                items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (value) {
                  if (value != null) refresh(() => sourceId = value);
                },
              ),
              if (!crossAccount)
                DropdownButtonFormField<String>(
                  value: destinationId,
                  decoration: const InputDecoration(labelText: 'Đến ví'),
                  items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                  onChanged: (value) {
                    if (value != null) refresh(() => destinationId = value);
                  },
                )
              else ...[
                if (scannedRecipient != null) ...[
                  Text('Người nhận: $recipientName'),
                  Text('Ví nhận: ${scannedRecipient.walletName} · ${scannedRecipient.provider}'),
                  if (scannedRecipient.identifier.isNotEmpty) Text('Số nhận: ${scannedRecipient.identifier}'),
                ] else ...[
                  TextField(
                    controller: recipientUserController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ID tài khoản người nhận'),
                  ),
                  TextField(
                    controller: recipientWalletController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ID ví người nhận'),
                  ),
                ],
              ],
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                autofocus: scannedRecipient != null,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(labelText: 'Số tiền (VND)'),
              ),
              TextField(
                controller: noteController,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                FocusScope.of(dialogContext).unfocus();
                Navigator.pop(dialogContext);
              },
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), ''));
                final recipientUserId = crossAccount ? int.tryParse(recipientUserController.text.trim()) : null;
                final recipientWalletId = crossAccount
                    ? int.tryParse(recipientWalletController.text.trim())?.toString()
                    : destinationId;
                if (amount == null ||
                    amount <= 0 ||
                    recipientWalletId == null ||
                    (!crossAccount && sourceId == recipientWalletId) ||
                    (crossAccount && (recipientUserId == null || recipientUserId == _accountId)))
                  return;
                FocusScope.of(dialogContext).unfocus();
                Navigator.pop(dialogContext, (
                  source: sourceId,
                  destination: recipientWalletId,
                  recipientUserId: recipientUserId,
                  amount: amount,
                  note: noteController.text.trim(),
                ));
              },
              child: const Text('Chuyển'),
            ),
          ],
        ),
      ),
    );
    // Let the dialog's reverse animation unmount its text fields before disposing their controllers.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    amountController.dispose();
    noteController.dispose();
    recipientUserController.dispose();
    recipientWalletController.dispose();
    if (data == null || !mounted) return;
    if (scannedRecipient != null) {
      final sourceWallet = wallets.firstWhere((wallet) => wallet.id == data.source);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Xác nhận chuyển tiền'),
          content: Text(
            'Chuyển ${money(data.amount)} đ từ ví ${sourceWallet.name} đến '
            '${scannedRecipient.walletName} · ${scannedRecipient.provider}?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Quay lại')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Xác nhận')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      var senderName = FirebaseAuth.instance.currentUser?.displayName?.trim() ?? '';
      try {
        final profile = await PersonalProfileService().load();
        if (profile.fullName.trim().isNotEmpty) senderName = profile.fullName.trim();
      } catch (_) {
        // Keep the Firebase display name if profile details are unavailable.
      }
      await _service.transfer(
        sourceWalletId: data.source,
        destinationWalletId: data.destination,
        recipientUserId: data.recipientUserId,
        senderName: senderName,
        recipientName: scannedRecipient?.accountName ?? '',
        amount: data.amount,
        note: data.note,
        idempotencyKey: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await _loadWallets();
      if (mounted) {
        final recipient = scannedRecipient?.accountName.isNotEmpty == true
            ? scannedRecipient!.accountName
            : scannedRecipient?.walletName;
        _showTransferNotice(
          recipient == null ? 'Đã chuyển tiền thành công.' : 'Đã chuyển ${money(data.amount)} đ đến $recipient.',
        );
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Chuyển tiền thất bại: $error')));
    }
  }

  Future<void> scanAndTransfer() async {
    final recipient = await Navigator.of(context)
        .push<WalletRecipient>(MaterialPageRoute(builder: (_) => WalletQrScanner(service: _service)));
    if (recipient == null || !mounted) return;
    final details = await Navigator.of(context).push<QrTransferDetails>(
      MaterialPageRoute(
        builder: (_) => WalletQrTransferFlow(recipient: recipient, wallets: wallets),
      ),
    );
    if (details == null || !mounted) return;
    try {
      var senderName = FirebaseAuth.instance.currentUser?.displayName?.trim() ?? '';
      try {
        final profile = await PersonalProfileService().load();
        if (profile.fullName.trim().isNotEmpty) senderName = profile.fullName.trim();
      } catch (_) {
        // Keep the Firebase display name if profile details are unavailable.
      }
      await _service.transfer(
        sourceWalletId: details.source,
        destinationWalletId: recipient.walletId,
        recipientUserId: recipient.userId,
        senderName: senderName,
        recipientName: recipient.accountName,
        amount: details.amount,
        note: details.note,
        idempotencyKey: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await _loadWallets();
      if (mounted) {
        final name = recipient.accountName.trim().isEmpty ? recipient.walletName : recipient.accountName.trim();
        _showTransferNotice('Đã chuyển ${money(details.amount)} đ đến $name.');
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Chuyển tiền thất bại: $error')));
    }
  }

  Future<void> showReceiveQr(WalletRecord wallet) async {
    if (_accountId == null) return;
    var accountName = FirebaseAuth.instance.currentUser?.displayName?.trim() ?? '';
    try {
      final profile = await PersonalProfileService().load();
      if (profile.fullName.trim().isNotEmpty) accountName = profile.fullName.trim();
    } catch (_) {
      // Firebase display name is enough if the profile document is unavailable.
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WalletReceiveQr(wallet: wallet, accountId: _accountId!, accountName: accountName),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: canvas,
    appBar: AppBar(
      backgroundColor: const Color(0xFFFFFAF5),
      leading: IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back, color: ink),
      ),
      title: const Text('Ví của tôi'),
      actions: [
        IconButton(
          onPressed: addWallet,
          tooltip: 'Thêm ví',
          icon: const Icon(Icons.add, color: red),
        ),
      ],
      bottom: _transferNotice == null
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(54),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Material(
                  color: const Color(0xFFFFE9E3),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: _openNotificationInbox,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.notifications_active_outlined, color: red, size: 20),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _transferNotice!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Xem',
                            style: TextStyle(fontSize: 12, color: red, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _loadWallets, child: const Text('Thử lại')),
                ],
              ),
            ),
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: border),
                  boxShadow: AppTheme.cardShadow,
                ),
                child: Column(
                  children: [
                    const Text(
                      'TỔNG SỐ DƯ TẤT CẢ VÍ',
                      style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: muted),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      wallets.isEmpty ? '— đ' : '${money(total)} đ',
                      style: const TextStyle(
                        fontFamily: AppFonts.mono,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '●  ${wallets.length} VÍ ĐANG HOẠT ĐỘNG',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: Color(0xFF96651E)),
                    ),
                    const SizedBox(height: 17),
                    const Row(
                      children: [
                        Icon(Icons.lock_outline, size: 12, color: muted),
                        SizedBox(width: 5),
                        Text(
                          'Bảo mật số dư',
                          style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
                        ),
                        Spacer(),
                        Text(
                          'Cập nhật: Hôm nay',
                          style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (_accountId != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFDF9),
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'ID tài khoản nhận tiền: $_accountId',
                          style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: muted),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Sao chép ID tài khoản',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: '$_accountId'));
                          ScaffoldMessenger.of(context)
                              .showSnackBar(const SnackBar(content: Text('Đã sao chép ID tài khoản.')));
                        },
                        icon: const Icon(Icons.copy, size: 16, color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(child: action(Icons.qr_code_scanner, 'Quét mã', wallets.isNotEmpty, scanAndTransfer)),
                  const SizedBox(width: 10),
                  Expanded(child: action(Icons.swap_horiz, 'Chuyển tiền', wallets.isNotEmpty, transferMoney)),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: wallets.isEmpty ? null : addIncome,
                  icon: const Icon(Icons.add_card, size: 18),
                  label: const Text('Ghi khoản thu'),
                ),
              ),
              const SizedBox(height: 18),
              if (wallets.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFDF9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined, size: 36, color: muted),
                      const SizedBox(height: 10),
                      const Text(
                        'Bạn chưa có ví nào',
                        style: TextStyle(
                          fontFamily: AppFonts.body,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Nhấn dấu + để thêm ví đầu tiên của bạn.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: AppFonts.body, fontSize: 11, color: muted),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: addWallet,
                        icon: const Icon(Icons.add),
                        label: const Text('Thêm ví'),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  children: [
                    const Expanded(child: Text('DANH MỤC SỐ VÍ', style: AppTheme.monoLabel)),
                    Text(
                      '${wallets.length} ví',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final item in wallets) walletTile(item),
                const SizedBox(height: 4),
                const Text(
                  'ⓘ  Dòng tiền chuyển đổi giữa các ví nội bộ không được tính vào tổng ngân sách chi tiêu tháng.',
                  style: TextStyle(fontFamily: AppFonts.body, fontSize: 10, height: 1.5, color: muted),
                ),
              ],
            ],
          ),
  );

  Widget action(IconData icon, String label, bool enabled, VoidCallback callback) =>
      OutlinedButton.icon(onPressed: enabled ? callback : null, icon: Icon(icon, size: 16), label: Text(label));

  Widget walletTile(WalletRecord item) => InkWell(
    onTap: () => editWallet(item),
    borderRadius: BorderRadius.circular(8),
    child: Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: const Color(0xFFF0E9E2), borderRadius: BorderRadius.circular(7)),
            child: Icon(_walletIcon(item.type), color: muted, size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name),
                Text(
                  item.isDemoConnection
                      ? 'DEMO · ${item.connectionProvider} · ${item.connectionIdentifier}'
                      : item.type,
                  style: TextStyle(color: item.isDemoConnection ? const Color(0xFF96651E) : muted, fontSize: 10),
                ),
              ],
            ),
          ),
          Text(
            '${money(item.balance)} đ',
            style: const TextStyle(fontFamily: AppFonts.mono, fontWeight: FontWeight.bold),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
            tooltip: item.isDefault ? 'Không thể xóa ví mặc định' : 'Xóa ví',
            onPressed: item.isDefault || _deletingWalletIds.contains(item.id) ? null : () => deleteWallet(item),
            icon: _deletingWalletIds.contains(item.id)
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.delete_outline, color: red, size: 19),
          ),
          if (_accountId != null &&
              item.isDemoConnection &&
              item.connectionIdentifier.isNotEmpty &&
              (item.type == 'Ngân hàng' || (item.type == 'Ví điện tử' && item.connectionProvider == 'MoMo')))
            IconButton(
              tooltip: 'Hiện QR nhận tiền',
              onPressed: () => showReceiveQr(item),
              icon: const Icon(Icons.qr_code_2, color: red),
            ),
          const Icon(Icons.chevron_right, color: muted),
        ],
      ),
    ),
  );

  IconData _walletIcon(String type) => switch (type) {
    'Tiền mặt' => Icons.payments_outlined,
    'Ngân hàng' => Icons.account_balance_outlined,
    'Ví điện tử' => Icons.qr_code_2,
    _ => Icons.account_balance_wallet_outlined,
  };

  static String money(int amount) =>
      amount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
}

class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');

    final formatted = digits.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.');
    final digitsBeforeCursor = newValue.text
        .substring(0, newValue.selection.extentOffset.clamp(0, newValue.text.length).toInt())
        .replaceAll(RegExp(r'\D'), '')
        .length;
    var cursor = 0;
    var countedDigits = 0;
    while (cursor < formatted.length && countedDigits < digitsBeforeCursor) {
      if (RegExp(r'\d').hasMatch(formatted[cursor])) countedDigits++;
      cursor++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}
