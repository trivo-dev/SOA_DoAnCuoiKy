import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../services/expense_service.dart';
import '../../services/login_service.dart';
import '../../services/receipt_service.dart';
import 'edit_personal_info_screen.dart';
import 'security_screen.dart';
import '../login/login_screen.dart';
import '../receipt_capture/receipt_capture_screen.dart';
import '../expenses/expense_list_screen.dart';
import '../home/home_screen.dart';
import '../reminder_settings/reminder_settings_screen.dart';
import '../wallet/wallet_screen.dart';
import '../budget/budget_screen.dart';

enum _ExportPeriod { day, week, month }

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const red = Color(0xFFBD3324);
  static const ink = Color(0xFF302B27);
  static const grey = Color(0xFF817970);
  static const cream = Color(0xFFFFF8F2);
  static const line = Color(0xFFECE5DF);

  bool _loggingOut = false;
  bool _exportingReceipts = false;

  Future<void> _editPersonalInfo() async {
    final updated = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const EditPersonalInfoScreen()));
    if (updated == true && mounted) setState(() {});
  }

  Future<void> _openSecurity() async {
    final passwordChanged = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const SecurityScreen()));
    if (passwordChanged == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Mật khẩu đã được cập nhật thành công.')));
    }
  }

  void _openReminderSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReminderSettingsScreen()));
  }

  void _openWallets() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WalletScreen()));
  }

  void _openBudget() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BudgetScreen()));
  }

  DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _periodLabel(_ExportPeriod period, DateTime date) => switch (period) {
    _ExportPeriod.day => 'Ngày ${_formatDate(date)}',
    _ExportPeriod.week => () {
      final monday = _dateOnly(date).subtract(Duration(days: date.weekday - 1));
      final sunday = monday.add(const Duration(days: 6));
      return 'Tuần ${_formatDate(monday)} – ${_formatDate(sunday)}';
    }(),
    _ExportPeriod.month => 'Tháng ${date.month.toString().padLeft(2, '0')}/${date.year}',
  };

  Future<({_ExportPeriod period, DateTime date})?> _chooseExportPeriod() async {
    var period = _ExportPeriod.month;
    var date = DateTime.now();
    return showDialog<({_ExportPeriod period, DateTime date})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Chọn kỳ xuất dữ liệu'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButton<_ExportPeriod>(
                value: period,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: _ExportPeriod.day, child: Text('Theo ngày')),
                  DropdownMenuItem(value: _ExportPeriod.week, child: Text('Theo tuần')),
                  DropdownMenuItem(value: _ExportPeriod.month, child: Text('Theo tháng')),
                ],
                onChanged: (value) {
                  if (value != null) refresh(() => period = value);
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) refresh(() => date = picked);
                },
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(_periodLabel(period, date)),
              ),
              const SizedBox(height: 6),
              const Text('Chọn một ngày bất kỳ trong tuần hoặc tháng cần xuất.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (period: period, date: date)),
              child: const Text('Xuất CSV'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportReceiptData() async {
    if (_exportingReceipts) return;
    final selection = await _chooseExportPeriod();
    if (selection == null || !mounted) return;

    final DateTime from;
    final DateTime untilExclusive;
    switch (selection.period) {
      case _ExportPeriod.day:
        from = _dateOnly(selection.date);
        untilExclusive = from.add(const Duration(days: 1));
      case _ExportPeriod.week:
        from = _dateOnly(selection.date).subtract(Duration(days: selection.date.weekday - 1));
        untilExclusive = from.add(const Duration(days: 7));
      case _ExportPeriod.month:
        from = DateTime(selection.date.year, selection.date.month);
        untilExclusive = DateTime(selection.date.year, selection.date.month + 1);
    }
    final to = untilExclusive.subtract(const Duration(days: 1));

    setState(() => _exportingReceipts = true);
    try {
      final allReceipts = await ReceiptService().listReceipts();
      final receipts = allReceipts.where((receipt) {
        final savedDate = _dateOnly(receipt.createdAt.toLocal());
        return !savedDate.isBefore(from) && savedDate.isBefore(untilExclusive);
      }).toList();
      final expenses = <ExpenseEntry>[];
      var page = 1;
      while (true) {
        final result = await ExpenseService().listExpenses(page: page, from: from, to: to);
        expenses.addAll(result.items);
        if (!result.hasNext) break;
        page++;
      }
      if (!mounted) return;
      if (receipts.isEmpty && expenses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không có hóa đơn hoặc khoản chi trong ${_periodLabel(selection.period, selection.date)}.'),
          ),
        );
        return;
      }

      String csvCell(String value) => '"${value.replaceAll('"', '""')}"';
      final rows = <List<String>>[
        [
          'Loại dữ liệu',
          'Mã',
          'Ngày',
          'Danh mục',
          'Số tiền (VND)',
          'Nơi bán',
          'Ghi chú',
          'ID ví',
          'Trạng thái',
          'Đường dẫn ảnh hóa đơn',
        ],
        for (final expense in expenses)
          [
            'Khoản chi',
            expense.id.toString(),
            expense.spentAt.toIso8601String(),
            expense.categoryName,
            expense.amount.toString(),
            expense.merchant,
            expense.note,
            expense.walletId.toString(),
            expense.status,
            expense.receiptImagePath,
          ],
        for (final receipt in receipts)
          [
            'Ảnh hóa đơn đã lưu',
            receipt.id.toString(),
            receipt.createdAt.toLocal().toIso8601String(),
            '',
            '',
            '',
            '',
            '',
            '',
            receipt.imageUrl,
          ],
      ];
      final csv = '\uFEFF${rows.map((row) => row.map(csvCell).join(',')).join('\r\n')}';
      final fromLabel = '${from.year}${from.month.toString().padLeft(2, '0')}${from.day.toString().padLeft(2, '0')}';
      final toLabel = '${to.year}${to.month.toString().padLeft(2, '0')}${to.day.toString().padLeft(2, '0')}';
      final filename = 'expensesnap_${selection.period.name}_${fromLabel}_$toLabel.csv';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(Uint8List.fromList(utf8.encode(csv)), name: filename, mimeType: 'text/csv')],
          fileNameOverrides: [filename],
          subject: 'Dữ liệu hóa đơn ExpenseSnap: ${_periodLabel(selection.period, selection.date)}',
          text: 'Dữ liệu hóa đơn và khoản chi dạng CSV, có thể mở bằng Excel.',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không xuất được dữ liệu hóa đơn: $error')));
      }
    } finally {
      if (mounted) setState(() => _exportingReceipts = false);
    }
  }

  void _comingSoon() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Chức năng sẽ được phát triển ở Sprint sau.'), duration: Duration(seconds: 2)),
    );
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Đăng xuất'),
        content: const Text('Bạn có chắc chắn muốn đăng xuất khỏi ExpenseSnap?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Hủy')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Đăng xuất', style: TextStyle(color: red)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _loggingOut = true);

    try {
      await LoginService().logout();

      if (!mounted) return;

      Navigator.of(context)
          .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (route) => false);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đăng xuất thất bại: $e')));
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    final displayName = user?.displayName?.trim();
    final name = displayName != null && displayName.isNotEmpty
        ? displayName
        : (user?.email?.split('@').first ?? 'Người dùng');

    final email = user?.email ?? 'Chưa có email';

    final photo = user?.photoURL;

    return Scaffold(
      backgroundColor: cream,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle(),
                    const SizedBox(height: 14),
                    _profileCard(name, email, photo),
                    const SizedBox(height: 18),
                    _settingsCard(),
                    const SizedBox(height: 24),
                    _footer(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomNav(),
    );
  }

  Widget _header() {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFAF6),
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back, color: ink),
          ),
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Sổ Hóa Đơn',
                  style: TextStyle(fontFamily: AppFonts.body, fontSize: 17, fontWeight: FontWeight.bold, color: ink),
                ),
                SizedBox(height: 2),
                Text(
                  'HỒ SƠ CÁ NHÂN',
                  style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, letterSpacing: 1, color: grey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 48, child: Icon(Icons.account_circle, color: red, size: 23)),
        ],
      ),
    );
  }

  Widget _sectionTitle() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'MỤC THIẾT LẬP',
          style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: grey, letterSpacing: 0.8),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Cá nhân',
                style: TextStyle(fontFamily: AppFonts.body, fontSize: 23, fontWeight: FontWeight.bold, color: ink),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE9E3),
                border: Border.all(color: const Color(0xFFF1B9AC)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'THẺ THÀNH VIÊN',
                style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, letterSpacing: 0.6, color: red),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Divider(color: line, height: 1),
      ],
    );
  }

  Widget _profileCard(String name, String email, String? photo) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(15, 24, 15, 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: line),
            boxShadow: AppTheme.cardShadow,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      border: Border.all(color: line, width: 3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: photo != null && photo.isNotEmpty
                          ? Image.network(
                              photo,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(Icons.person, color: grey, size: 35),
                            )
                          : const Icon(Icons.person, color: grey, size: 35),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppFonts.body,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: grey),
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          '● Sổ cái: Thành viên',
                          style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: Color(0xFF806044)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(color: line, height: 1),
              const SizedBox(height: 17),
              Row(
                children: [
                  _stat('—', 'Hóa đơn đã lưu'),
                  _statDivider(),
                  _stat('—', 'Chuỗi ghi chép'),
                  _statDivider(),
                  _stat('—', 'Chi tiêu tháng'),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          top: -7,
          left: 0,
          right: 0,
          child: Center(
            child: Transform.rotate(
              angle: -0.025,
              child: Container(width: 93, height: 18, color: const Color(0xB2E9E3D5)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stat(String value, String title) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 19, fontWeight: FontWeight.bold, color: ink),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: AppFonts.body, fontSize: 10, color: grey),
          ),
        ],
      ),
    );
  }

  Widget _statDivider() {
    return Container(width: 1, height: 46, color: line);
  }

  Widget _settingsCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            color: const Color(0xFFF2ECE6),
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    'DANH MỤC CÀI ĐẶT',
                    style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: grey),
                  ),
                ),
              ],
            ),
          ),
          _settingItem(Icons.person_outline, 'Chỉnh sửa thông tin', onTap: _editPersonalInfo),
          _settingItem(Icons.account_balance_wallet_outlined, 'Ví của tôi', onTap: _openWallets),
          _settingItem(Icons.notifications_none, 'Nhắc nhở ghi chép', onTap: _openReminderSettings),
          _settingItem(
            Icons.cloud_download_outlined,
            'Xuất dữ liệu hóa đơn',
            subtitle: 'Định dạng bảng tính Excel / CSV',
            onTap: _exportReceiptData,
            trailing: _exportingReceipts ? 'Đang xuất…' : null,
          ),
          _settingItem(Icons.category_outlined, 'Đổi hạn mức chi tiêu', onTap: _openBudget),
          _settingItem(Icons.lock_outline, 'Đổi mật khẩu', onTap: _openSecurity),
          _settingItem(Icons.help_outline, 'Trợ giúp & Phản hồi'),
          _settingItem(Icons.logout, 'Đăng xuất', isLogout: true),
        ],
      ),
    );
  }

  Widget _settingItem(
    IconData icon,
    String title, {
    String? subtitle,
    String? trailing,
    bool isLogout = false,
    VoidCallback? onTap,
  }) {
    return Column(
      children: [
        InkWell(
          onTap: _loggingOut
              ? null
              : isLogout
              ? _logout
              : onTap ?? _comingSoon,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 21, color: isLogout ? red : grey),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: AppFonts.body,
                          fontSize: 13,
                          fontWeight: isLogout ? FontWeight.bold : FontWeight.normal,
                          color: isLogout ? red : ink,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: grey),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null)
                  Flexible(
                    child: Text(
                      trailing,
                      textAlign: TextAlign.end,
                      style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: isLogout ? red : grey),
                    ),
                  ),
                const SizedBox(width: 5),
                Icon(Icons.chevron_right, size: 18, color: isLogout ? red : grey),
              ],
            ),
          ),
        ),
        if (!isLogout) const Divider(height: 1, color: line, indent: 14, endIndent: 14),
      ],
    );
  }

  Widget _footer() {
    return const Center(
      child: Text(
        'ExpenseSnap · Hồ sơ cá nhân\n'
        'Lưu trữ cục bộ mã hóa an toàn tại thiết bị',
        textAlign: TextAlign.center,
        style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, height: 1.8, color: grey),
      ),
    );
  }

  Widget _bottomNav() {
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 8, 5, 5),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            _navItem(Icons.receipt_long_outlined, 'Trang chủ', () {
              Navigator.of(context).pop();
            }),
            _navItem(
              Icons.account_balance_wallet_outlined,
              'Giao dịch',
              () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExpenseListScreen())),
            ),
            _cameraNav(),
            _navItem(Icons.bar_chart_outlined, 'Thống kê', _openStatisticsTab),
            _navItem(Icons.person, 'Cá nhân', () {}, selected: true),
          ],
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, VoidCallback onTap, {bool selected = false}) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: selected ? red : grey, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 9,
                color: selected ? red : grey,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openStatisticsTab() {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => const HomeScreen(initialSelectedIndex: 3)));
  }

  Widget _cameraNav() {
    return Expanded(
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReceiptCaptureScreen()));
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: const BoxDecoration(color: red, shape: BoxShape.circle),
              child: const Icon(Icons.camera_alt_outlined, color: Colors.white),
            ),
            const SizedBox(height: 3),
            const Text(
              'Chụp hóa đơn',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 9, color: red),
            ),
          ],
        ),
      ),
    );
  }
}
