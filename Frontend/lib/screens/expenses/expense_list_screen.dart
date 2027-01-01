import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import '../../services/wallet_service.dart';
import 'expense_detail_screen.dart';
import '../profile/profile_screen.dart';
import '../receipt_capture/receipt_capture_screen.dart';
import '../statistics/statistics_screen.dart';
import 'expense_form_screen.dart';
import 'income_detail_screen.dart';

class ExpenseListScreen extends StatefulWidget {
  const ExpenseListScreen({super.key, this.expenseService});

  final ExpenseService? expenseService;

  @override
  State<ExpenseListScreen> createState() => _ExpenseListScreenState();
}

class _ExpenseListScreenState extends State<ExpenseListScreen> {
  late final ExpenseService _service = widget.expenseService ?? ExpenseService();
  final WalletService _walletService = WalletService();
  final _searchController = TextEditingController();
  List<ExpenseCategory> _categories = const [];
  List<ExpenseEntry> _expenses = const [];
  List<WalletIncomeRecord> _incomes = const [];
  List<WalletOpeningRecord> _openingBalances = const [];
  List<ExpenseEntry> _summaryExpenses = const [];
  int _totalWalletBalance = 0;
  late DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String? _error;
  String? _status;
  int? _categoryId;
  String _flowType = 'all';
  DateTime? _from;
  DateTime? _to;
  int _page = 1;
  int _count = 0;
  bool _hasNext = false;
  bool _loading = true;
  bool _loadingIncomes = true;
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
    _loadIncomes();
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

  Future<void> _loadIncomes() async {
    try {
      final values = await Future.wait([
        _walletService.getIncomes().catchError((_) => <WalletIncomeRecord>[]),
        _walletService.getOpeningBalances().catchError((_) => <WalletOpeningRecord>[]),
        _walletService.getWallets().catchError((_) => <WalletRecord>[]),
      ]);
      if (mounted) {
        setState(() {
          _incomes = values[0] as List<WalletIncomeRecord>;
          _openingBalances = values[1] as List<WalletOpeningRecord>;
          _totalWalletBalance = (values[2] as List<WalletRecord>).fold<int>(0, (sum, wallet) => sum + wallet.balance);
        });
      }
    } catch (_) {
      // Expense history still works if the income endpoint is unavailable.
    } finally {
      if (mounted) setState(() => _loadingIncomes = false);
    }
  }

  Future<void> _refreshTransactions() async {
    await Future.wait([_loadExpenses(reset: true), _loadIncomes()]);
  }

  DateTime get _monthStart => DateTime(_selectedMonth.year, _selectedMonth.month);
  DateTime get _monthEnd => DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);

  void _selectMonth(DateTime month) {
    setState(() {
      _selectedMonth = DateTime(month.year, month.month);
      _from = null;
      _to = null;
    });
    _loadExpenses(reset: true);
  }

  List<DateTime> _monthChoices() {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final firstMonth = DateTime(currentMonth.year, currentMonth.month - 12);
    final monthCount = (currentMonth.year - firstMonth.year) * 12 + currentMonth.month - firstMonth.month;
    return [for (var offset = 0; offset <= monthCount; offset++) DateTime(firstMonth.year, firstMonth.month + offset)];
  }

  String _monthTabLabel(DateTime month) {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final difference = (month.year - current.year) * 12 + month.month - current.month;
    if (difference == -1) return 'THÁNG TRƯỚC';
    if (difference == 0) return 'THÁNG NÀY';
    return '${month.month.toString().padLeft(2, '0')}/${month.year}';
  }

  Widget _buildMonthSelector() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final month in _monthChoices())
          InkWell(
            onTap: () => _selectMonth(month),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: _sameMonth(month, _selectedMonth) ? AppColors.primary : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              child: Text(
                _monthTabLabel(month),
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontSize: 11,
                  fontWeight: _sameMonth(month, _selectedMonth) ? FontWeight.w700 : FontWeight.normal,
                  color: _sameMonth(month, _selectedMonth) ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  static bool _sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

  Future<void> _loadExpenses({bool reset = false}) async {
    if (!reset && (_loadingMore || _loading)) return;
    final requestVersion = ++_requestVersion;
    final query = _searchController.text;
    setState(() {
      if (reset) {
        _loading = true;
        _loadingMore = false;
        _page = 1;
        _summaryExpenses = const [];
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
        from: _from ?? _monthStart,
        to: _to ?? _monthEnd,
      );
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _expenses = reset ? result.items : [..._expenses, ...result.items];
        _count = result.count;
        _page = result.page;
        _hasNext = result.hasNext;
      });
      if (reset) unawaited(_loadSummaryExpenses(requestVersion, query));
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

  Future<void> _loadSummaryExpenses(int requestVersion, String query) async {
    try {
      final all = <ExpenseEntry>[];
      var page = 1;
      var hasNext = true;
      while (hasNext) {
        final result = await _service.listExpenses(
          page: page,
          query: query,
          categoryId: _categoryId,
          status: _status,
          from: _from ?? _monthStart,
          to: _to ?? _monthEnd,
        );
        all.addAll(result.items);
        hasNext = result.hasNext;
        page++;
      }
      if (mounted && requestVersion == _requestVersion) {
        setState(() => _summaryExpenses = all);
      }
    } catch (_) {
      // Keep the summary based on currently loaded rows if pagination fails.
      if (mounted && requestVersion == _requestVersion) {
        setState(() => _summaryExpenses = _expenses);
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
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExpenseDetailScreen(expense: expense, expenseService: _service),
      ),
    );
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

  List<WalletIncomeRecord> _visibleIncomes() {
    if (_flowType == 'expense' || (_flowType == 'all' && (_status != null || _categoryId != null))) {
      return const [];
    }
    final from = _from ?? _monthStart;
    final to = _to ?? _monthEnd;
    final fromDay = DateTime(from.year, from.month, from.day);
    final toDay = DateTime(to.year, to.month, to.day);
    final query = _searchController.text.trim().toLowerCase();
    return _incomes.where((income) {
      final day = DateTime(income.createdAt.year, income.createdAt.month, income.createdAt.day);
      final inRange = !day.isBefore(fromDay) && !day.isAfter(toDay);
      final matchesQuery = query.isEmpty || income.description.toLowerCase().contains(query);
      return inRange && matchesQuery;
    }).toList();
  }

  List<WalletOpeningRecord> _visibleOpeningBalances() {
    if (_flowType == 'expense' || (_flowType == 'all' && (_status != null || _categoryId != null))) {
      return const [];
    }
    final from = _from ?? _monthStart;
    final to = _to ?? _monthEnd;
    final fromDay = DateTime(from.year, from.month, from.day);
    final toDay = DateTime(to.year, to.month, to.day);
    final query = _searchController.text.trim().toLowerCase();
    return _openingBalances.where((opening) {
      final day = DateTime(opening.createdAt.year, opening.createdAt.month, opening.createdAt.day);
      final inRange = !day.isBefore(fromDay) && !day.isAfter(toDay);
      final matchesQuery = query.isEmpty || opening.walletName.toLowerCase().contains(query);
      return inRange && matchesQuery;
    }).toList();
  }

  Map<DateTime, List<_DayTransaction>> _groupTransactions(
    List<WalletIncomeRecord> incomes,
    List<WalletOpeningRecord> openings,
  ) {
    final groups = <DateTime, List<_DayTransaction>>{};
    for (final expense in _flowType == 'income' ? const <ExpenseEntry>[] : _expenses) {
      final date = DateTime(expense.spentAt.year, expense.spentAt.month, expense.spentAt.day);
      groups
          .putIfAbsent(date, () => [])
          .add(_DayTransaction(occurredAt: expense.spentAt, amount: expense.amount, expense: expense));
    }
    for (final income in incomes) {
      final date = DateTime(income.createdAt.year, income.createdAt.month, income.createdAt.day);
      groups
          .putIfAbsent(date, () => [])
          .add(_DayTransaction(occurredAt: income.createdAt, amount: income.amount, income: income));
    }
    for (final opening in openings) {
      final date = DateTime(opening.createdAt.year, opening.createdAt.month, opening.createdAt.day);
      groups
          .putIfAbsent(date, () => [])
          .add(_DayTransaction(occurredAt: opening.createdAt, amount: opening.amount, opening: opening));
    }
    for (final rows in groups.values) {
      rows.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    }
    return groups;
  }

  String _dayHeading(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final difference = today.difference(date).inDays;
    if (difference == 0) return 'Hôm nay';
    if (difference == 1) return 'Hôm qua';
    return const ['', 'Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'][date.weekday];
  }

  Widget _buildDayHeader(DateTime date, List<_DayTransaction> rows) {
    final income = rows
        .where((row) => row.income != null || row.opening != null)
        .fold<int>(0, (sum, row) => sum + row.amount);
    final expense = rows
        .where((row) => row.expense?.status == 'completed')
        .fold<int>(0, (sum, row) => sum + row.amount);
    final net = income - expense;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 13, 2, 7),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Text(
              '${date.day}',
              style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 25, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_dayHeading(date), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                Text(
                  'tháng ${date.month} ${date.year}',
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${net < 0 ? '-' : ''}${_money(net.abs())}',
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: net < 0 ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
              if (income > 0)
                Text(
                  '+${_money(income)}',
                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: Color(0xFF39804D)),
                ),
              if (expense > 0)
                Text(
                  '-${_money(expense)}',
                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: AppColors.primary),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionOverview(List<WalletIncomeRecord> incomes, List<WalletOpeningRecord> openings) {
    final incomeTotal =
        incomes.fold<int>(0, (sum, row) => sum + row.amount) + openings.fold<int>(0, (sum, row) => sum + row.amount);
    final expenseTotal = (_flowType == 'income' ? const <ExpenseEntry>[] : _summaryExpenses)
        .where((expense) => expense.status == 'completed')
        .fold<int>(0, (sum, expense) => sum + expense.amount);
    final net = incomeTotal - expenseTotal;

    Widget summaryLine(String label, String amount, Color color, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: bold ? AppColors.textPrimary : AppColors.textSecondary,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          Text(
            amount,
            style: TextStyle(fontFamily: AppFonts.mono, fontSize: 13, color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        children: [
          const Text('Số dư ví', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 3),
          Text(
            _money(_totalWalletBalance),
            style: const TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          _buildMonthSelector(),
          const Divider(height: 1, color: AppColors.line),
          const SizedBox(height: 8),
          summaryLine('Tiền vào', '+${_money(incomeTotal)}', const Color(0xFF39804D)),
          summaryLine('Tiền ra', '-${_money(expenseTotal)}', AppColors.primary),
          const Divider(height: 12, color: AppColors.line, indent: 0, endIndent: 0),
          summaryLine(
            'Chênh lệch',
            '${net < 0 ? '-' : ''}${_money(net.abs())}',
            net < 0 ? AppColors.primary : AppColors.textPrimary,
            bold: true,
          ),
        ],
      ),
    );
  }

  Widget _buildIncomeCard(WalletIncomeRecord income) => Card(
    color: AppColors.paper,
    margin: const EdgeInsets.only(bottom: 9),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(13, 13, 8, 7),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openIncomeDetail(income: income),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFE5F0E8),
                  child: Icon(Icons.savings_outlined, color: Color(0xFF39804D)),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        income.description.trim().isEmpty ? 'Khoản thu' : income.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      const Text('Khoản thu', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                Text(
                  '+${_money(income.amount)}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF39804D)),
                ),
              ],
            ),
          ),
          Align(
            child: Row(
              children: [
                const SizedBox(width: 49),
                _incomeStatusBadge(),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  tooltip: 'Sửa khoản thu',
                  onPressed: () => _openIncomeDetail(income: income, startEditing: true),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  tooltip: 'Xóa khoản thu',
                  onPressed: () => _deleteIncome(income),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildOpeningCard(WalletOpeningRecord opening) => Card(
    color: AppColors.paper,
    margin: const EdgeInsets.only(bottom: 9),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(13, 13, 8, 7),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openIncomeDetail(opening: opening),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFFFF0DF),
                  child: Icon(Icons.account_balance_wallet_outlined, color: Color(0xFFA96D00)),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opening.walletName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      const Text('Số dư ban đầu', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                Text(
                  '+${_money(opening.amount)}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF39804D)),
                ),
              ],
            ),
          ),
          Align(
            child: Row(
              children: [
                const SizedBox(width: 49),
                _incomeStatusBadge(),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  tooltip: 'Sửa số dư ban đầu',
                  onPressed: () => _openIncomeDetail(opening: opening, startEditing: true),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  tooltip: 'Xóa số dư ban đầu',
                  onPressed: () => _deleteOpening(opening),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _incomeStatusBadge() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFF377657).withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Text(
      'ĐÃ GHI NHẬN',
      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF377657)),
    ),
  );

  Future<void> _deleteOpening(WalletOpeningRecord opening) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa số dư ban đầu?'),
        content: const Text('Giao dịch sẽ biến mất khỏi danh sách. Ví vẫn được giữ lại và số dư hiện tại sẽ về 0đ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Giữ lại')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _walletService.deleteOpeningBalance(walletId: opening.walletId, entryId: opening.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa giao dịch số dư ban đầu; ví được giữ lại với số dư 0đ.')));
      await _refreshTransactions();
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không xóa được giao dịch. Vui lòng thử lại.')));
      }
    }
  }

  Future<void> _openIncomeDetail({
    WalletIncomeRecord? income,
    WalletOpeningRecord? opening,
    bool startEditing = false,
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            IncomeDetailScreen(service: _walletService, income: income, opening: opening, startEditing: startEditing),
      ),
    );
    if (changed == true && mounted) await _refreshTransactions();
  }

  Future<void> _deleteIncome(WalletIncomeRecord income) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa khoản thu?'),
        content: Text('Số tiền ${_money(income.amount)} sẽ bị trừ khỏi ví đã nhận khoản thu.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Giữ lại')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _walletService.deleteIncome(income.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa khoản thu và trừ tiền khỏi ví.')));
      await _refreshTransactions();
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không xóa được khoản thu. Vui lòng thử lại.')));
      }
    }
  }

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
    if (index == 1) {
      setState(() => _showStatistics = false);
      _refreshTransactions();
      return;
    }
    if (index == 3) {
      setState(() => _showStatistics = true);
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

  void _selectFlowType(String value) {
    setState(() {
      _flowType = value;
      if (value != 'all') {
        _status = null;
        _categoryId = null;
      }
    });
    _loadExpenses(reset: true);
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
    final incomeRows = _visibleIncomes();
    final openingRows = _visibleOpeningBalances();
    final groups = _groupTransactions(incomeRows, openingRows);
    final dates = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final transactionCount = switch (_flowType) {
      'income' => incomeRows.length + openingRows.length,
      'expense' => _count,
      _ => _count + incomeRows.length + openingRows.length,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(_showStatistics ? 'Thống kê' : 'Giao dịch'),
        actions: _showStatistics
            ? const []
            : [IconButton(onPressed: _refreshTransactions, tooltip: 'Tải lại', icon: const Icon(Icons.refresh))],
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
              onRefresh: _refreshTransactions,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                children: [
                  _buildTransactionOverview(incomeRows, openingRows),
                  const SizedBox(height: 8),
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
                  if (_loading && _expenses.isEmpty && _loadingIncomes)
                    const Padding(
                      padding: EdgeInsets.only(top: 72),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null && _expenses.isEmpty && incomeRows.isEmpty && !_loadingIncomes)
                    _buildError()
                  else if (transactionCount == 0 && !_loadingIncomes)
                    _buildEmpty()
                  else ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('$transactionCount giao dịch', style: AppTheme.monoLabel),
                    ),
                    for (final date in dates) ...[
                      _buildDayHeader(date, groups[date]!),
                      for (final row in groups[date]!)
                        if (row.expense != null)
                          _buildExpenseCard(row.expense!, showDate: false)
                        else if (row.income != null)
                          _buildIncomeCard(row.income!)
                        else if (row.opening != null)
                          _buildOpeningCard(row.opening!),
                    ],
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
      for (final option in const [('all', 'Tất cả giao dịch'), ('income', 'Tiền vào'), ('expense', 'Tiền ra')])
        FilterChip(
          avatar: option.$1 == 'income'
              ? const Icon(Icons.south_west, size: 15, color: Color(0xFF39804D))
              : option.$1 == 'expense'
              ? const Icon(Icons.north_east, size: 15, color: AppColors.primary)
              : null,
          label: Text(option.$2),
          selected: _flowType == option.$1,
          onSelected: (_) => _selectFlowType(option.$1),
        ),
      const SizedBox(width: 4),
      if (_flowType != 'income') ...[
        ...[('completed', 'Đã ghi nhận'), ('rejected', 'Bị từ chối')].map(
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
    ],
  );

  Widget _buildExpenseCard(ExpenseEntry expense, {bool showDate = true}) => Card(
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
                        showDate
                            ? '${expense.categoryName} · ${expense.spentAt.day}/${expense.spentAt.month}/${expense.spentAt.year}'
                            : expense.categoryName,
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
                        onPressed:
                            expense.pendingAction.isEmpty ||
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
        const Text('Chưa có giao dịch phù hợp', style: TextStyle(fontWeight: FontWeight.w600)),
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

class _DayTransaction {
  const _DayTransaction({required this.occurredAt, required this.amount, this.expense, this.income, this.opening});

  final DateTime occurredAt;
  final int amount;
  final ExpenseEntry? expense;
  final WalletIncomeRecord? income;
  final WalletOpeningRecord? opening;
}
