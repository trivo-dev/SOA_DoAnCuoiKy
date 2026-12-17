import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/wallet_service.dart';

typedef WalletEditResult = ({WalletRecord? wallet, bool archived});

class WalletEditScreen extends StatefulWidget {
  const WalletEditScreen({required this.wallet, super.key});

  final WalletRecord wallet;

  @override
  State<WalletEditScreen> createState() => _WalletEditScreenState();
}

class _WalletEditScreenState extends State<WalletEditScreen> {
  static const ink = Color(0xFF302923);
  static const muted = Color(0xFF93877E);
  static const red = Color(0xFFBA3020);
  static const line = Color(0xFFEDE6DD);

  final _service = WalletService();
  late final Future<List<WalletLedgerEntry>> _ledger = _service.getLedger(widget.wallet.id);
  late final _nameController = TextEditingController(text: widget.wallet.name);
  late final _balanceController = TextEditingController(text: widget.wallet.balance.toString());
  late final _noteController = TextEditingController(text: widget.wallet.note);
  late String _selectedType = widget.wallet.type;
  bool _saving = false;

  static const _types = [
    ('Tiền mặt', Icons.payments_outlined),
    ('Ngân hàng', Icons.account_balance_outlined),
    ('Ví điện tử', Icons.qr_code_2),
    ('Khác', Icons.account_balance_wallet_outlined),
  ];

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vui lòng nhập tên ví')));
      return;
    }
    final balance = int.tryParse(_balanceController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    setState(() => _saving = true);
    try {
      final wallet = await _service.updateWallet(
        id: widget.wallet.id,
        name: _nameController.text.trim(),
        type: _selectedType,
        balance: balance,
        note: _noteController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop<WalletEditResult>((wallet: wallet, archived: false));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Không lưu được thay đổi. Hãy thử lại.')));
    }
  }

  Future<void> _confirmArchive() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.archive_outlined, color: red),
            SizedBox(width: 9),
            Expanded(child: Text('Lưu trữ ví này?')),
          ],
        ),
        content: const Text(
          'Ví sẽ không còn xuất hiện trong danh sách ví đang sử dụng. Lịch sử giao dịch vẫn được giữ lại.',
          style: TextStyle(fontFamily: AppFonts.body, fontSize: 13, height: 1.5, color: ink),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Hủy')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.archive_outlined, size: 16),
            label: const Text('Lưu trữ'),
            style: FilledButton.styleFrom(backgroundColor: red),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await _service.archiveWallet(widget.wallet.id);
      if (mounted) Navigator.of(context).pop<WalletEditResult>((wallet: null, archived: true));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không lưu trữ được ví. Hãy thử lại.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF5),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFAF5),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back, color: ink),
        ),
        title: const Column(
          children: [
            Text(
              'MỤC 26 · SỔ QUỸ',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
            ),
            Text(
              'Chỉnh sửa ví',
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 17, fontWeight: FontWeight.bold, color: ink),
            ),
          ],
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Icon(Icons.receipt_long_outlined, color: muted, size: 20),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: line),
              boxShadow: AppTheme.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'MÃ VÍ: ${widget.wallet.id}',
                        style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
                      ),
                    ),
                    Text(
                      'CẬP NHẬT: $time',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _label('TÊN VÍ'),
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(vertical: 9)),
                ),
                const SizedBox(height: 18),
                _label('PHÂN LOẠI VÍ'),
                const SizedBox(height: 8),
                _typeSelector(),
                const SizedBox(height: 18),
                _label('SỐ DƯ HIỆN TẠI (VND)'),
                TextField(
                  controller: _balanceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(suffixText: 'đ', contentPadding: EdgeInsets.symmetric(vertical: 9)),
                ),
                const SizedBox(height: 18),
                _label('GHI CHÚ'),
                TextField(
                  controller: _noteController,
                  decoration: const InputDecoration(
                    hintText: 'Ghi chú cho ví này',
                    contentPadding: EdgeInsets.symmetric(vertical: 9),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _saving ? null : _saveChanges,
            style: FilledButton.styleFrom(backgroundColor: red),
            child: _saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('✓ Lưu thay đổi'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _saving ? null : _confirmArchive,
            icon: const Icon(Icons.archive_outlined, size: 15),
            label: const Text('Lưu trữ ví này'),
            style: TextButton.styleFrom(foregroundColor: muted),
          ),
          const SizedBox(height: 14),
          FutureBuilder<List<WalletLedgerEntry>>(
            future: _ledger,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()));
              }
              if (snapshot.hasError) return const Text('Không tải được lịch sử giao dịch.');
              final entries = snapshot.data ?? const <WalletLedgerEntry>[];
              if (entries.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFFFFDF9), borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
                  child: const Text('Ví chưa có giao dịch.', style: TextStyle(fontFamily: AppFonts.body, fontSize: 12, color: muted)),
                );
              }
              return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('SỔ CÁI', style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted)),
                const SizedBox(height: 10),
                for (final entry in entries.take(8))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(entry.description.isEmpty ? entry.kind : entry.description,
                      style: const TextStyle(fontFamily: AppFonts.body, fontSize: 11, color: ink)),
                    subtitle: Text(entry.createdAt?.toLocal().toString().substring(0, 16) ?? '',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: muted)),
                    trailing: Text('${entry.amount > 0 ? '+' : ''}${entry.amount} đ',
                      style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10,
                        color: entry.amount >= 0 ? const Color(0xFF39804D) : red)),
                  ),
              ],
            ));
            },
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, letterSpacing: 0.3, color: muted),
  );

  Widget _typeSelector() => Row(
    children: [
      for (final (name, icon) in _types)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: InkWell(
              onTap: () => setState(() => _selectedType = name),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 68,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: _selectedType == name ? const Color(0xFFFFE2DD) : const Color(0xFFF3EEE8),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 17, color: red),
                    const SizedBox(height: 3),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: AppFonts.body, fontSize: 8, color: ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
