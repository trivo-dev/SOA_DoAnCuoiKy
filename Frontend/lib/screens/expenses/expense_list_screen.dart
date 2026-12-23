import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import 'expense_detail_screen.dart';
import '../profile/profile_screen.dart';
import '../receipt_capture/receipt_capture_screen.dart';
import '../statistics/statistics_screen.dart';
import 'expense_form_screen.dart';

class ExpenseListScreen extends StatefulWidget {
  const ExpenseListScreen({super.key, this.expenseService});

  final ExpenseService? expenseService;

  @override
  State<ExpenseListScreen> createState() => _ExpenseListScreenState();
}

class _ExpenseListScreenState extends State<ExpenseListScreen> {
  late final ExpenseService _service = widget.expenseService ?? ExpenseService();
  final _searchController = TextEditingController();
  List<ExpenseCategory> _categories = const [];
  List<ExpenseEntry> _expenses = const [];
  String? _error;
  String? _status;
  int? _categoryId;
  DateTime? _from;
  DateTime? _to;
  int _page = 1;
  int _count = 0;
  bool _hasNext = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _showStatistics = false;
  Timer? _pendingTimer;
  Timer? _searchTimer;
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _loadExpenses(reset: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pendingTimer?.cancel();
    _searchTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _service.listCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {
      // The list remains usable if category metadata is temporarily unavailable.
    }
  }

  Future<void> _loadExpenses({bool reset = false}) async {
    if (!reset && (_loadingMore || _loading)) return;
    final requestVersion = ++_requestVersion;
    final query = _searchController.text;
    setState(() {
      if (reset) {
        _loading = true;
        _loadingMore = false;
        _page = 1;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final result = await _service.listExpenses(
        page: reset ? 1 : _page + 1,
        query: query,
        categoryId: _categoryId,
        status: _status,
        from: _from,
        to: _to,
      );
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _expenses = reset ? result.items : [..._expenses, ...result.items];
        _count = result.count;
        _page = result.page;
        _hasNext = result.hasNext;
      });
      if (_expenses.any((expense) => expense.isPending)) {
        _pendingTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted && !_loading && !_loadingMore && _expenses.any((expense) => expense.isPending)) {
            _loadExpenses(reset: true);
          }
        });
      } else {
        _pendingTimer?.cancel();
        _pendingTimer = null;
      }
    } on ApiException catch (error) {
      if (mounted && requestVersion == _requestVersion) setState(() => _error = error.message);
    } catch (_) {
      if (mounted && requestVersion == _requestVersion) {
        setState(() => _error = 'Không tải được danh sách khoản chi. Vui lòng thử lại.');
      }
    } finally {
      if (mounted && requestVersion == _requestVersion) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadExpenses(reset: true);
    });
  }

  void _submitSearch() {
    _searchTimer?.cancel();
    _loadExpenses(reset: true);
  }

  Future<void> _openForm({ExpenseEntry? expense}) async {
    if (expense != null && !expense.isEditable) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen(expenseService: _service, expense: expense),
      ),
    );
    if (changed == true && mounted) await _loadExpenses(reset: true);
  }

  Future<void> _openDetail(ExpenseEntry expense) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ExpenseDetailScreen(expense: expense, expenseService: _service),
    ));
    if (changed == true && mounted) await _loadExpenses(reset: true);
  }

  Future<void> _delete(ExpenseEntry expense) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa khoản chi?'),
        content: Text(
          expense.status == 'completed' || expense.status == 'pending'
              ? 'Yêu cầu xóa sẽ chờ ví xác nhận hoàn tiền.'
              : 'Khoản chi này sẽ bị xóa khỏi danh sách.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.deleteExpense(expense);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            expense.status == 'completed'
                ? 'Đã gửi yêu cầu xóa đến ví.'
                : expense.status == 'pending'
                ? 'Đã ghi nhận yêu cầu hủy, đang chờ kết quả từ ví.'
                : 'Đã xóa khoản chi.',
          ),
        ),
      );
      await _loadExpenses(reset: true);
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _chooseDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: _from != null && _to != null ? DateTimeRange(start: _from!, end: _to!) : null,
      helpText: 'Lọc khoảng ngày chi',
      cancelText: 'HỦY',
      confirmText: 'ÁP DỤNG',
    );
    if (range == null || !mounted) return;
    setState(() {
      _from = range.start;
      _to = range.end;
    });
    await _loadExpenses(reset: true);
  }

  String _money(int amount) =>
      '${amount.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} đ';

  String _statusText(ExpenseEntry expense) {
    if (expense.pendingAction == 'update') return 'ĐANG SỬA';
    if (expense.pendingAction == 'delete') return 'ĐANG XÓA';
    switch (expense.status) {
      case 'pending':
        return 'ĐANG XỬ LÝ';
      case 'completed':
        return 'ĐÃ GHI NHẬN';
      case 'cancel_pending':
        return 'ĐANG HỦY';
      default:
        return 'BỊ TỪ CHỐI';
    }
  }

  Color _statusColor(ExpenseEntry expense) {
    if (expense.isPending) return const Color(0xFF9B6A13);
    return expense.status == 'completed' ? const Color(0xFF377657) : AppColors.ink;
  }

  void _onNavigationTap(int index) {
    if (index == 1 || index == 3) {
      setState(() => _showStatistics = index == 3);
      return;
    }
    if (index == 0) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else if (index == 2) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReceiptCaptureScreen()));
    } else if (index == 4) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
    }
  }

  Widget _buildBottomNavigation() => Container(
    decoration: const BoxDecoration(
      color: Color(0xFFFFFAF5),
      border: Border(top: BorderSide(color: AppColors.headerBorder)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _navItem(0, Icons.receipt_long_outlined, 'Trang chủ'),
            _navItem(1, Icons.account_balance_wallet_outlined, 'Giao dịch'),
            Expanded(
              child: InkWell(
                onTap: () => _onNavigationTap(2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                      child: const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 23),
                    ),
                    const SizedBox(height: 3),
                    const Text('Chụp hóa đơn', style: TextStyle(fontSize: 9, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ),
            _navItem(3, Icons.bar_chart_outlined, 'Thống kê'),
            _navItem(4, Icons.person_outline, 'Cá nhân'),
          ],
        ),
      ),
    ),
  );

  Widget _navItem(int index, IconData icon, String label) {
    final selected = _showStatistics ? index == 3 : index == 1;
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    return Expanded(
      child: InkWell(
        onTap: () => _onNavigationTap(index),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 9, fontWeight: selected ? FontWeight.bold : FontWeight.normal, color: color),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_showStatistics ? 'Thống kê' : 'Khoản chi'),
        actions: _showStatistics
            ? const []
            : [
                IconButton(onPressed: () => _loadExpenses(reset: true), tooltip: 'Tải lại', icon: const Icon(Icons.refresh)),
              ],
      ),
      floatingActionButton: _showStatistics
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Thêm khoản chi'),
            ),
      bottomNavigationBar: _buildBottomNavigation(),
      body: _showStatistics
          ? const StatisticsScreen()
          : RefreshIndicator(
        onRefresh: () => _loadExpenses(reset: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          children: [
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
              onSubmitted: (_) => _submitSearch(),
              decoration: InputDecoration(
                hintText: 'Tìm cửa hàng hoặc ghi chú',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Xóa tìm kiếm',
                        onPressed: () => _searchController.clear(),
                        icon: const Icon(Icons.close),
                      ),
                    IconButton(onPressed: _chooseDateRange, icon: const Icon(Icons.calendar_month_outlined)),
                  ],
                ),
                filled: true,
                fillColor: AppColors.paper,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            _buildFilters(),
            const SizedBox(height: 14),
            if (_from != null && _to != null)
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text('${_from!.day}/${_from!.month} – ${_to!.day}/${_to!.month}'),
                  onDeleted: () {
                    setState(() {
                      _from = null;
                      _to = null;
                    });
                    _loadExpenses(reset: true);
                  },
                ),
              ),
            if (_loading && _expenses.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 72),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _expenses.isEmpty)
              _buildError()
            else if (_expenses.isEmpty)
              _buildEmpty()
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('$_count khoản chi', style: AppTheme.monoLabel),
              ),
              ..._expenses.map(_buildExpenseCard),
              if (_hasNext)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : () => _loadExpenses(),
                    child: _loadingMore
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Tải thêm'),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: AppColors.ink)),
                ),
            ],
          ],
        ),
            ),
    );
  }

  Widget _buildFilters() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      FilterChip(
        label: const Text('Tất cả'),
        selected: _status == null && _categoryId == null,
        onSelected: (_) {
          setState(() {
            _status = null;
            _categoryId = null;
          });
          _loadExpenses(reset: true);
        },
      ),
      ...[
        ('pending', 'Đang xử lý'),
        ('completed', 'Đã ghi nhận'),
        ('cancel_pending', 'Đang hủy'),
        ('rejected', 'Bị từ chối'),
      ].map(
        (option) => FilterChip(
          label: Text(option.$2),
          selected: _status == option.$1,
          onSelected: (_) {
            setState(() => _status = _status == option.$1 ? null : option.$1);
            _loadExpenses(reset: true);
          },
        ),
      ),
      if (_categories.isNotEmpty)
        PopupMenuButton<int?>(
          tooltip: 'Lọc danh mục',
          initialValue: _categoryId,
          onSelected: (value) {
            setState(() => _categoryId = value);
            _loadExpenses(reset: true);
          },
          itemBuilder: (context) => [
            const PopupMenuItem(value: null, child: Text('Mọi danh mục')),
            ..._categories.map((category) => PopupMenuItem(value: category.id, child: Text(category.name))),
          ],
          child: Chip(
            avatar: const Icon(Icons.tune, size: 16),
            label: Text(
              _categoryId == null
                  ? 'Danh mục'
                  : _categories.where((item) => item.id == _categoryId).firstOrNull?.name ?? 'Danh mục',
            ),
          ),
        ),
    ],
  );

  Widget _buildExpenseCard(ExpenseEntry expense) => Card(
    color: AppColors.paper,
    margin: const EdgeInsets.only(bottom: 9),
    child: InkWell(
      onTap: () => _openDetail(expense),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 8, 10),
        child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: _categoryColor(expense.categoryName).withValues(alpha: 0.12),
                child: Icon(_categoryIcon(expense.categoryName), color: _categoryColor(expense.categoryName)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.merchant.isEmpty ? expense.categoryName : expense.merchant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    Text(
                      '${expense.categoryName} · ${expense.spentAt.day}/${expense.spentAt.month}/${expense.spentAt.year}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                '-${_money(expense.amount)}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ],
          ),
          if (expense.note.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 52, top: 4),
                child: Text(
                  expense.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ),
          const SizedBox(height: 7),
          Row(
            children: [
              const SizedBox(width: 52),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: _statusColor(expense).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _statusText(expense),
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: _statusColor(expense)),
                ),
              ),
              if (expense.lastOperationError.isNotEmpty && expense.rejectionReason.isEmpty)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: Text(
                      expense.lastOperationError,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, color: AppColors.ink),
                    ),
                  ),
                ),
              const Spacer(),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (expense.isEditable)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      tooltip: 'Sửa',
                      onPressed: () => _openForm(expense: expense),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                  if (expense.status != 'completed' || expense.isEditable || expense.pendingAction.isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      tooltip: 'Xóa',
                      onPressed: expense.pendingAction.isEmpty ||
                              (expense.status == 'pending' && expense.pendingAction == 'create')
                          ? () => _delete(expense)
                          : null,
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                ],
              ),
            ],
          ),
        ],
        ),
      ),
    ),
  );

  Widget _buildEmpty() => Padding(
    padding: const EdgeInsets.only(top: 68),
    child: Column(
      children: [
        const Icon(Icons.receipt_long_outlined, size: 46, color: AppColors.textSecondary),
        const SizedBox(height: 12),
        const Text('Chưa có khoản chi phù hợp', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextButton.icon(onPressed: () => _openForm(), icon: const Icon(Icons.add), label: const Text('Thêm khoản chi')),
      ],
    ),
  );

  Widget _buildError() => Padding(
    padding: const EdgeInsets.only(top: 64),
    child: Column(
      children: [
        Text(
          _error ?? 'Có lỗi xảy ra',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.ink),
        ),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => _loadExpenses(reset: true), child: const Text('Thử lại')),
      ],
    ),
  );

  static IconData _categoryIcon(String name) {
    if (name.contains('Ăn')) return Icons.restaurant_outlined;
    if (name.contains('Đi')) return Icons.directions_bus_outlined;
    if (name.contains('Mua')) return Icons.shopping_bag_outlined;
    if (name.contains('Hóa')) return Icons.receipt_long_outlined;
    if (name.contains('Giải')) return Icons.movie_outlined;
    if (name.contains('Sức')) return Icons.medical_services_outlined;
    return Icons.more_horiz;
  }

  static Color _categoryColor(String name) {
    if (name.contains('Ăn')) return const Color(0xFFD36020);
    if (name.contains('Đi')) return const Color(0xFF4384A6);
    if (name.contains('Mua')) return const Color(0xFFA85B76);
    if (name.contains('Hóa')) return const Color(0xFF9A8435);
    if (name.contains('Giải')) return const Color(0xFFA03237);
    if (name.contains('Sức')) return const Color(0xFF398360);
    return const Color(0xFF7A736B);
  }
}
