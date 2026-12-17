import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

typedef WalletDraft = ({String name, String type, int balance, String note,
  String connectionProvider, String connectionIdentifier, bool isDemoConnection});

class WalletCreationScreen extends StatefulWidget {
  const WalletCreationScreen({super.key});

  @override
  State<WalletCreationScreen> createState() => _WalletCreationScreenState();
}

class _WalletCreationScreenState extends State<WalletCreationScreen> {
  static const ink = Color(0xFF302923);
  static const muted = Color(0xFF93877E);
  static const red = Color(0xFFBA3020);
  static const line = Color(0xFFEDE6DD);

  final _nameController = TextEditingController();
  final _balanceController = TextEditingController();
  final _noteController = TextEditingController();
  final _institutionIdController = TextEditingController();

  String _selectedType = 'Tiền mặt';
  String _selectedInstitution = 'Vietcombank';
  bool _demoConnected = false;
  int _demoBalance = 0;

  static const _institutions = ['Vietcombank', 'BIDV', 'Techcombank', 'MB Bank', 'MoMo'];

  static const _types = [
    ('Tiền mặt', 'Ví cầm tay, bóp', Icons.payments_outlined),
    ('Ngân hàng', 'Techcom, Vietcom...', Icons.account_balance_outlined),
    ('Ví điện tử', 'Momo, ZaloPay', Icons.qr_code_2),
    ('Khác', 'Sổ nợ, hỗn hợp', Icons.account_balance_wallet_outlined),
  ];

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _noteController.dispose();
    _institutionIdController.dispose();
    super.dispose();
  }

  void _createWallet() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vui lòng nhập tên ví')));
      return;
    }

    final balance = int.tryParse(_balanceController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    Navigator.of(context).pop<WalletDraft>((
      name: name,
      type: _selectedType,
      balance: _demoConnected ? _demoBalance : balance,
      note: _noteController.text.trim(),
      connectionProvider: _demoConnected ? _selectedInstitution : '',
      connectionIdentifier: _demoConnected ? _maskIdentifier(_institutionIdController.text) : '',
      isDemoConnection: _demoConnected,
    ));
  }

  String _maskIdentifier(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final visible = digits.length > 4 ? digits.substring(digits.length - 4) : digits;
    final hidden = List.filled(digits.length - visible.length, '•').join();
    return '$hidden$visible';
  }

  void _disconnectDemo() {
    if (!_demoConnected) return;
    _demoConnected = false;
    _demoBalance = 0;
    _balanceController.clear();
  }

  Future<void> _connectDemo() async {
    final digits = _institutionIdController.text.replaceAll(RegExp(r'\D'), '');
    final isMomo = _selectedInstitution == 'MoMo';
    if ((isMomo && digits.length != 10) || (!isMomo && digits.length < 6)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isMomo ? 'Nhập số điện thoại MoMo demo hợp lệ.' : 'Nhập số tài khoản demo hợp lệ.')),
      );
      return;
    }
    final suggestedBalance = isMomo ? 1280000 : 8450000;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kết nối tài khoản demo?'),
        content: Text('Ứng dụng sẽ không kết nối ngân hàng/MoMo thật. Demo sẽ hiển thị số dư mẫu ${_money(suggestedBalance)} đ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Tiếp tục demo')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    setState(() {
      _demoConnected = true;
      _demoBalance = suggestedBalance;
      _balanceController.text = suggestedBalance.toString();
    });
  }

  static String _money(int amount) => amount.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF5),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFAF5),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back, color: ink),
        ),
        title: const Column(
          children: [
            Text(
              'MẪU SỐ #025',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
            ),
            Text(
              'Tạo ví',
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 17, fontWeight: FontWeight.bold, color: ink),
            ),
          ],
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Icon(Icons.account_balance_wallet_outlined, color: muted, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Container(
                width: double.infinity,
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
                    _intro(),
                    const SizedBox(height: 20),
                    _sectionDivider('THÔNG TIN VÍ'),
                    const SizedBox(height: 17),
                    _label('TÊN VÍ'),
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Ví tiền tiêu vặt',
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _label('PHÂN LOẠI NGUỒN TIỀN'),
                    const SizedBox(height: 8),
                    _typeGrid(),
                    if (_selectedType == 'Ngân hàng' || _selectedType == 'Ví điện tử') ...[
                      const SizedBox(height: 16),
                      _demoConnectionPanel(),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(child: _label(_demoConnected ? 'SỐ DƯ DEMO (VND)' : 'SỐ DƯ BAN ĐẦU (VND)')),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFE9E3),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'VND',
                            style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: red),
                          ),
                        ),
                      ],
                    ),
                    TextField(
                      controller: _balanceController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '0',
                        suffixText: 'đ',
                        hintStyle: TextStyle(
                          fontFamily: AppFonts.mono,
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 13, color: muted),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _demoConnected
                                ? 'Đây là số dư mẫu để trình diễn, không phải dữ liệu lấy từ ngân hàng/MoMo.'
                                : 'Số dư ban đầu sẽ được ghi nhận làm bút toán khởi tạo của ví.',
                            style: const TextStyle(fontFamily: AppFonts.body, fontSize: 10, height: 1.4, color: muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _label('GHI CHÚ (TÙY CHỌN)'),
                    TextField(
                      controller: _noteController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Theo dõi các khoản thu và chi của ví này',
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'NGÀY LẬP SỔ:',
                            style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
                          ),
                        ),
                        Text(
                          '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} · ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            fontFamily: AppFonts.mono,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _createWallet,
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text('Tạo ví'),
                  style: FilledButton.styleFrom(backgroundColor: red),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _intro() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'VÍ TIỀN SỐ TAY',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
            ),
            SizedBox(height: 5),
            Text(
              'Ghi nhận tài sản & nguồn tiền cá nhân',
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 10, color: muted),
            ),
          ],
        ),
      ),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFFFF4EF), borderRadius: BorderRadius.circular(8)),
        child: const Column(
          children: [
            Icon(Icons.payments_outlined, color: red),
            SizedBox(height: 3),
            Text(
              'TIỀN MẶT',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: ink),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _sectionDivider(String text) => Row(
    children: [
      const Expanded(child: Divider(color: line)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Text(
          text,
          style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted),
        ),
      ),
      const Expanded(child: Divider(color: line)),
    ],
  );

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, letterSpacing: 0.3, color: muted),
  );

  Widget _typeGrid() => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    itemCount: _types.length,
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      mainAxisExtent: 58,
    ),
    itemBuilder: (context, index) {
      final (name, subtitle, icon) = _types[index];
      final selected = _selectedType == name;
      return InkWell(
        onTap: () => setState(() {
          _disconnectDemo();
          _selectedType = name;
          _selectedInstitution = name == 'Ví điện tử' ? 'MoMo' : 'Vietcombank';
        }),
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFE2DD) : const Color(0xFFF3EEE8),
            border: Border.all(color: selected ? const Color(0xFFF2B7AC) : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 14,
                color: selected ? red : muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: AppFonts.body, fontSize: 8, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _demoConnectionPanel() {
    final isMomo = _selectedType == 'Ví điện tử';
    final availableInstitutions = isMomo ? const ['MoMo'] : _institutions.where((name) => name != 'MoMo').toList();
    final selectedInstitution = availableInstitutions.contains(_selectedInstitution)
        ? _selectedInstitution : availableInstitutions.first;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: const Color(0xFFFFFAF3), borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE9D5BB))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.science_outlined, size: 17, color: Color(0xFF96651E)),
          const SizedBox(width: 7),
          const Expanded(child: Text('KẾT NỐI GIẢ LẬP', style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: Color(0xFF96651E)))),
          if (_demoConnected) const Icon(Icons.check_circle, size: 18, color: Color(0xFF39804D)),
        ]),
        const SizedBox(height: 5),
        const Text('Chỉ dùng dữ liệu mẫu để trình diễn, không đăng nhập vào tài khoản thật.',
          style: TextStyle(fontFamily: AppFonts.body, fontSize: 10, height: 1.4, color: muted)),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: selectedInstitution,
          decoration: const InputDecoration(labelText: 'Ngân hàng / dịch vụ'),
          items: availableInstitutions.map((name) => DropdownMenuItem(value: name, child: Text(name))).toList(),
          onChanged: (value) => setState(() { if (value != null) { _disconnectDemo(); _selectedInstitution = value; } }),
        ),
        TextField(
          controller: _institutionIdController,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: isMomo ? 'Số điện thoại demo' : 'Số tài khoản demo',
            hintText: isMomo ? '0901234567' : '0123456789'),
          onChanged: (_) { if (_demoConnected) setState(_disconnectDemo); },
        ),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(
          onPressed: _connectDemo,
          icon: Icon(_demoConnected ? Icons.refresh : Icons.link),
          label: Text(_demoConnected ? 'Tạo lại kết nối demo' : 'Kết nối demo'),
        )),
        if (_demoConnected) ...[
          const SizedBox(height: 8),
          Text('ĐÃ KẾT NỐI DEMO · SỐ DƯ MẪU: ${_money(_demoBalance)} đ',
            style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: Color(0xFF39804D))),
        ],
      ]),
    );
  }
}
