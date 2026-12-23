import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import 'expense_form_screen.dart';

class ExpenseDetailScreen extends StatefulWidget {
  const ExpenseDetailScreen({super.key, required this.expense, this.expenseService});

  final ExpenseEntry expense;
  final ExpenseService? expenseService;

  @override
  State<ExpenseDetailScreen> createState() => _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends State<ExpenseDetailScreen> {
  late final ExpenseService _service = widget.expenseService ?? ExpenseService();
  late final Future<List<WalletChoice>> _wallets = _service.listWallets();
  late final Future<String?> _receiptUrl = _loadReceiptUrl();
  bool _actionInProgress = false;

  Future<String?> _loadReceiptUrl() async {
    final path = widget.expense.receiptImagePath.trim();
    if (path.isEmpty) return null;
    try {
      return await _service.imageDownloadUrl(path);
    } catch (_) {
      return null;
    }
  }

  String _money(int amount) =>
      amount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.');

  (String, Color) get _status {
    final expense = widget.expense;
    if (expense.pendingAction == 'update') return ('ĐANG SỬA', const Color(0xFF9B6A13));
    if (expense.pendingAction == 'delete') return ('ĐANG XÓA', const Color(0xFF9B6A13));
    return switch (expense.status) {
      'completed' => ('ĐÃ GHI NHẬN', const Color(0xFF377657)),
      'rejected' => ('BỊ TỪ CHỐI', AppColors.ink),
      'cancel_pending' => ('ĐANG HỦY', const Color(0xFF9B6A13)),
      'cancelled' => ('ĐÃ HỦY', AppColors.textSecondary),
      _ => ('ĐANG XỬ LÝ', const Color(0xFF9B6A13)),
    };
  }

  String get _formattedDate {
    final date = widget.expense.spentAt;
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Color _categoryColor(String name) {
    if (name.contains('Ăn')) return const Color(0xFFD36020);
    if (name.contains('Đi')) return const Color(0xFF4384A6);
    if (name.contains('Mua')) return const Color(0xFFA85B76);
    if (name.contains('Hóa')) return const Color(0xFF9A8435);
    if (name.contains('Giải')) return const Color(0xFFA03237);
    if (name.contains('Sức')) return const Color(0xFF398360);
    return const Color(0xFF7A736B);
  }

  IconData _categoryIcon(String name) {
    if (name.contains('Ăn')) return Icons.restaurant_outlined;
    if (name.contains('Đi')) return Icons.directions_bus_outlined;
    if (name.contains('Mua')) return Icons.shopping_bag_outlined;
    if (name.contains('Hóa')) return Icons.receipt_long_outlined;
    if (name.contains('Giải')) return Icons.movie_outlined;
    if (name.contains('Sức')) return Icons.medical_services_outlined;
    return Icons.category_outlined;
  }

  Future<void> _editExpense() async {
    if (!widget.expense.isEditable || _actionInProgress) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen(expenseService: _service, expense: widget.expense),
      ),
    );
    if (changed == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _deleteExpense() async {
    if (_actionInProgress) return;
    final expense = widget.expense;
    final isPendingCreate = expense.status == 'pending';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa khoản chi?'),
        content: Text(
          expense.status == 'completed' || isPendingCreate
              ? 'Yêu cầu xóa sẽ chờ ví xác nhận hoàn tiền.'
              : 'Khoản chi này sẽ bị xóa khỏi danh sách.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _actionInProgress = true);
    try {
      await _service.deleteExpense(expense);
      if (!mounted) return;
      final message = expense.status == 'completed'
          ? 'Đã gửi yêu cầu xóa đến ví.'
          : isPendingCreate
          ? 'Đã ghi nhận yêu cầu hủy, đang chờ kết quả từ ví.'
          : 'Đã xóa khoản chi.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _actionInProgress = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionInProgress = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không xóa được khoản chi. Vui lòng thử lại.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = widget.expense;
    final title = expense.merchant.trim().isEmpty ? expense.categoryName : expense.merchant.trim();
    final (statusLabel, statusColor) = _status;
    final categoryColor = _categoryColor(expense.categoryName);

    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết khoản chi')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
        children: [
          Card(
            color: AppColors.paper,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 27,
                    backgroundColor: categoryColor.withValues(alpha: 0.12),
                    child: Icon(_categoryIcon(expense.categoryName), color: categoryColor, size: 27),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(expense.categoryName, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  const SizedBox(height: 5),
                  Text(
                    '-${_money(expense.amount)} đ',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.expense.isEditable) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _actionInProgress ? null : _editExpense,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Chỉnh sửa'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _actionInProgress ||
                          (widget.expense.pendingAction.isNotEmpty &&
                              !(widget.expense.status == 'pending' && widget.expense.pendingAction == 'create'))
                      ? null
                      : _deleteExpense,
                  icon: _actionInProgress
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.delete_outline),
                  label: Text(_actionInProgress ? 'Đang xóa…' : 'Xóa khoản chi'),
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: AppColors.paper,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  _detailRow(Icons.category_outlined, 'Danh mục', expense.categoryName),
                  const Divider(height: 1),
                  _detailRow(Icons.calendar_today_outlined, 'Ngày chi', _formattedDate),
                  const Divider(height: 1),
                  FutureBuilder<List<WalletChoice>>(
                    future: _wallets,
                    builder: (context, snapshot) {
                      final wallet = snapshot.data?.where((item) => item.id == expense.walletId).firstOrNull;
                      final label = wallet?.name ?? (snapshot.hasError ? 'Ví #${expense.walletId}' : 'Đang tải…');
                      return _detailRow(Icons.account_balance_wallet_outlined, 'Trừ từ ví', label);
                    },
                  ),
                  if (expense.note.trim().isNotEmpty) ...[
                    const Divider(height: 1),
                    _detailRow(Icons.notes_outlined, 'Ghi chú', expense.note.trim(), multiline: true),
                  ],
                  if (expense.rejectionReason.trim().isNotEmpty) ...[
                    const Divider(height: 1),
                    _detailRow(Icons.info_outline, 'Lý do từ chối', expense.rejectionReason.trim(), multiline: true),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<String?>(
            future: _receiptUrl,
            builder: (context, snapshot) {
              if (expense.receiptImagePath.trim().isEmpty) return const SizedBox.shrink();
              return Card(
                color: AppColors.paper,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Text('ẢNH HÓA ĐƠN', style: AppTheme.monoLabel),
                    ),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()))
                    else if (snapshot.data == null)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 18),
                        child: Text('Không tải được ảnh hóa đơn.'),
                      )
                    else
                      InkWell(
                        onTap: () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => _ReceiptImageScreen(imageUrl: snapshot.data!))),
                        child: Image.network(
                          snapshot.data!,
                          width: double.infinity,
                          height: 260,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const SizedBox(height: 150, child: Center(child: Text('Không tải được ảnh hóa đơn.'))),
                        ),
                      ),
                    if (snapshot.data != null)
                      const Padding(
                        padding: EdgeInsets.all(10),
                        child: Center(
                          child: Text(
                            'Chạm vào ảnh để xem toàn màn hình',
                            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value, {bool multiline = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 19, color: AppColors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              const SizedBox(height: 3),
              Text(value, style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ReceiptImageScreen extends StatelessWidget {
  const _ReceiptImageScreen({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Ảnh hóa đơn')),
    body: Center(
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 4,
        child: Image.network(
          imageUrl,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Text('Không tải được ảnh.', style: TextStyle(color: Colors.white)),
        ),
      ),
    ),
  );
}
