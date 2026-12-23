import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/wallet_service.dart';
import 'wallet_receive_qr.dart' show WalletRecipient;

typedef QrTransferDetails = ({String source, int amount, String note});

class WalletQrTransferFlow extends StatefulWidget {
  const WalletQrTransferFlow({super.key, required this.recipient, required this.wallets});

  final WalletRecipient recipient;
  final List<WalletRecord> wallets;

  @override
  State<WalletQrTransferFlow> createState() => _WalletQrTransferFlowState();
}

class _WalletQrTransferFlowState extends State<WalletQrTransferFlow> {
  static const red = Color(0xFFBA3020);
  static const canvas = Color(0xFFF8F5EF);
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  String? _selectedWalletId;
  int _step = 0;

  String get _recipientName {
    final name = widget.recipient.accountName.trim();
    return name.isEmpty ? widget.recipient.walletName : name;
  }

  int get _amount => int.tryParse(_amountController.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  @override
  void initState() {
    super.initState();
    _selectedWalletId = widget.wallets.isEmpty ? null : widget.wallets.first.id;
    _amountController.addListener(_refresh);
    _noteController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _amountController.removeListener(_refresh);
    _noteController.removeListener(_refresh);
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _money(int value) => value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');

  void _continue() {
    if (_amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vui lòng nhập số tiền hợp lệ.')));
      return;
    }
    if (widget.wallets.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _step = 1);
  }

  void _confirm() {
    final source = _selectedWalletId;
    final wallet = widget.wallets.where((item) => item.id == source).firstOrNull;
    if (source == null || _amount <= 0 || wallet == null || wallet.balance < _amount) return;
    Navigator.pop<QrTransferDetails>(context, (source: source, amount: _amount, note: _noteController.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.wallets.where((wallet) => wallet.id == _selectedWalletId).firstOrNull;
    final canConfirm = selected != null && _amount > 0 && selected.balance >= _amount;
    return Scaffold(
      backgroundColor: canvas,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFAF5),
        title: Text(
          _step == 0
              ? 'Đến ${widget.recipient.provider.isEmpty ? 'người nhận' : widget.recipient.provider}'
              : 'Xác nhận chuyển tiền',
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _step == 0 ? Navigator.pop(context) : setState(() => _step = 0),
        ),
      ),
      body: _step == 0 ? _amountPage() : _walletPage(selected),
      bottomNavigationBar: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.viewInsetsOf(context).bottom + 16),
        child: SizedBox(
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: red, foregroundColor: Colors.white),
            onPressed: _step == 0 ? _continue : (canConfirm ? _confirm : null),
            child: Text(
              _step == 0 ? 'Tiếp tục' : 'Xác nhận · ${_money(_amount)} đ',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }

  Widget _recipientCard() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: const Color(0xFF9E2A20), borderRadius: BorderRadius.circular(18)),
    child: Row(
      children: [
        const CircleAvatar(
          backgroundColor: Colors.white,
          child: Icon(Icons.person_outline, color: red),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _recipientName,
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.recipient.provider} · ${widget.recipient.walletName}',
                style: const TextStyle(color: Colors.white70),
              ),
              if (widget.recipient.identifier.isNotEmpty)
                Text(widget.recipient.identifier, style: const TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _amountPage() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      _recipientCard(),
      const SizedBox(height: 18),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Số tiền chuyển *', style: TextStyle(color: Colors.black54)),
            TextField(
              controller: _amountController,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [_ThousandsFormatter()],
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(hintText: '0', suffixText: 'đ', border: InputBorder.none),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lời nhắn', style: TextStyle(color: Colors.black54)),
            TextField(
              controller: _noteController,
              maxLength: 70,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Nhập nội dung chuyển tiền',
                border: InputBorder.none,
                counterText: '',
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text('${_noteController.text.length}/70', style: const TextStyle(color: Colors.black45)),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _walletPage(WalletRecord? selected) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      _card(
        child: Column(
          children: [
            _summary('Người nhận', _recipientName),
            const Divider(height: 26),
            _summary('Số tiền', '${_money(_amount)} đ'),
            const SizedBox(height: 16),
            _summary('Tin nhắn', _noteController.text.isEmpty ? 'Không có' : _noteController.text),
            const SizedBox(height: 16),
            _summary('Phí giao dịch', 'Miễn phí'),
          ],
        ),
      ),
      const SizedBox(height: 18),
      const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text('Chọn ví thanh toán', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ),
      for (final wallet in widget.wallets)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _selectedWalletId = wallet.id),
            child: _card(
              child: Row(
                children: [
                  Icon(
                    wallet.type == 'Ngân hàng' ? Icons.account_balance_outlined : Icons.account_balance_wallet_outlined,
                    color: red,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(wallet.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('Số dư ${_money(wallet.balance)} đ', style: const TextStyle(color: Colors.black54)),
                      ],
                    ),
                  ),
                  Radio<String>(
                    value: wallet.id,
                    groupValue: _selectedWalletId,
                    activeColor: red,
                    onChanged: (value) => setState(() => _selectedWalletId = value),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (selected != null && _amount > selected.balance)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Số dư ví không đủ. Hãy chọn ví khác.', style: TextStyle(color: Colors.deepOrange)),
        ),
    ],
  );

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFEDE6DD)),
    ),
    child: child,
  );

  Widget _summary(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 105,
        child: Text(label, style: const TextStyle(color: Colors.black54)),
      ),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');
    final text = digits.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
