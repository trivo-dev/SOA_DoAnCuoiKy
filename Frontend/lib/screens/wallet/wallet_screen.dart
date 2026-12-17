import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../services/wallet_service.dart';
import 'wallet_creation_screen.dart';
import 'wallet_edit_screen.dart';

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
  bool _loading = true;
  String? _loadError;
  int? _accountId;

  int get total => wallets.fold(0, (sum, item) => sum + item.balance);

  @override
  void initState() {
    super.initState();
    _loadWallets();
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

  Future<void> addWallet() async {
    final draft = await Navigator.of(context)
        .push<WalletDraft>(MaterialPageRoute(builder: (_) => const WalletCreationScreen()));
    if (draft == null || !mounted) return;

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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã tạo ví thành công')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Không lưu được ví. Hãy kiểm tra kết nối rồi thử lại.')));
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

  Future<void> addIncome() async {
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    String selectedId = wallets.first.id;
    final data = await showDialog<({String walletId, int amount, String note})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => AlertDialog(
        title: const Text('Ghi nhận khoản thu'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(value: selectedId, decoration: const InputDecoration(labelText: 'Ví nhận'),
            items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
            onChanged: (value) { if (value != null) refresh(() => selectedId = value); }),
          TextField(controller: amountController, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Số tiền (VND)')),
          TextField(controller: noteController, decoration: const InputDecoration(labelText: 'Mô tả')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Hủy')),
          FilledButton(onPressed: () {
            final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), ''));
            if (amount == null || amount <= 0) return;
            Navigator.pop(dialogContext, (walletId: selectedId, amount: amount, note: noteController.text.trim()));
          }, child: const Text('Lưu'))],
      )),
    );
    amountController.dispose(); noteController.dispose();
    if (data == null || !mounted) return;
    try {
      await _service.addIncome(
        walletId: data.walletId,
        amount: data.amount,
        description: data.note,
        idempotencyKey: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await _loadWallets();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã ghi nhận khoản thu.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không ghi được khoản thu: $error')));
    }
  }

  Future<void> transferMoney() async {
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final recipientUserController = TextEditingController();
    final recipientWalletController = TextEditingController();
    String sourceId = wallets.first.id;
    String destinationId = wallets.length > 1 ? wallets[1].id : wallets.first.id;
    bool crossAccount = false;
    final data = await showDialog<({String source, String destination, int? recipientUserId, int amount, String note})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => AlertDialog(
        scrollable: true,
        title: const Text('Chuyển tiền'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<bool>(value: crossAccount,
            decoration: const InputDecoration(labelText: 'Hình thức'),
            items: const [
              DropdownMenuItem(value: false, child: Text('Giữa các ví của tôi')),
              DropdownMenuItem(value: true, child: Text('Đến tài khoản khác')),
            ], onChanged: (value) { if (value != null) refresh(() => crossAccount = value); }),
          DropdownButtonFormField<String>(value: sourceId, decoration: const InputDecoration(labelText: 'Từ ví'),
            items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
            onChanged: (value) { if (value != null) refresh(() => sourceId = value); }),
          if (!crossAccount)
            DropdownButtonFormField<String>(value: destinationId, decoration: const InputDecoration(labelText: 'Đến ví'),
              items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
              onChanged: (value) { if (value != null) refresh(() => destinationId = value); })
          else ...[
            TextField(controller: recipientUserController, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'ID tài khoản người nhận')),
            TextField(controller: recipientWalletController, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'ID ví người nhận')),
          ],
          TextField(controller: amountController, keyboardType: TextInputType.number,
            inputFormatters: [ThousandsSeparatorInputFormatter()],
            decoration: const InputDecoration(labelText: 'Số tiền (VND)')),
          TextField(controller: noteController, decoration: const InputDecoration(labelText: 'Ghi chú')),
        ]),
        actions: [TextButton(onPressed: () {
          FocusScope.of(dialogContext).unfocus();
          Navigator.pop(dialogContext);
        }, child: const Text('Hủy')),
          FilledButton(onPressed: () {
            final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), ''));
            final recipientUserId = crossAccount ? int.tryParse(recipientUserController.text.trim()) : null;
            final recipientWalletId = crossAccount
                ? int.tryParse(recipientWalletController.text.trim())?.toString()
                : destinationId;
            if (amount == null || amount <= 0 || recipientWalletId == null
                || (!crossAccount && sourceId == recipientWalletId)
                || (crossAccount && (recipientUserId == null || recipientUserId == _accountId))) return;
            FocusScope.of(dialogContext).unfocus();
            Navigator.pop(dialogContext, (source: sourceId, destination: recipientWalletId,
              recipientUserId: recipientUserId, amount: amount, note: noteController.text.trim()));
          }, child: const Text('Chuyển'))],
      )),
    );
    // Let the dialog's reverse animation unmount its text fields before disposing their controllers.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    amountController.dispose(); noteController.dispose();
    recipientUserController.dispose(); recipientWalletController.dispose();
    if (data == null || !mounted) return;
    try {
      await _service.transfer(sourceWalletId: data.source, destinationWalletId: data.destination,
        recipientUserId: data.recipientUserId, amount: data.amount, note: data.note,
        idempotencyKey: DateTime.now().microsecondsSinceEpoch.toString());
      await _loadWallets();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã chuyển tiền thành công.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Chuyển tiền thất bại: $error')));
    }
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
                  child: Row(children: [
                    Expanded(child: Text('ID tài khoản nhận tiền: $_accountId',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: muted))),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Sao chép ID tài khoản',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: '$_accountId'));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã sao chép ID tài khoản.')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 16, color: muted),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(child: action(Icons.add_circle_outline, 'Thêm khoản thu', wallets.isNotEmpty, addIncome)),
                  const SizedBox(width: 10),
                  Expanded(child: action(Icons.swap_horiz, 'Chuyển tiền', wallets.isNotEmpty, transferMoney)),
                ],
              ),
              const SizedBox(height: 22),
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

  Widget action(IconData icon, String label, bool enabled, VoidCallback callback) => OutlinedButton.icon(
    onPressed: enabled ? callback : null,
    icon: Icon(icon, size: 16),
    label: Text(label),
  );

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

    final formatted = digits.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]}.',
    );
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
