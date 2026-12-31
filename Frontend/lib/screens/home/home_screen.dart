
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../models/report_summary.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import '../../services/report_service.dart';
import '../../services/push_service.dart';
import '../../widgets/chibi_ai_mascot.dart';
import '../../widgets/notification_bell.dart';
import '../chat/chat_screen.dart';
import '../budget/budget_screen.dart';
import '../notifications/notification_navigator.dart';
import '../expenses/expense_detail_screen.dart';
import '../expenses/expense_form_screen.dart';
import '../expenses/expense_list_screen.dart';
import '../receipt_capture/receipt_capture_screen.dart';
import '../profile/profile_screen.dart';
import '../statistics/statistics_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialSelectedIndex = 0});

  final int initialSelectedIndex;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  final ExpenseService _expenseService = ExpenseService();
  final ReportService _reportService = ReportService();
  ReportSummary? _monthlySummary;
  ReportSummary? _weeklySummary;
  MonthlyBudget? _monthlyBudget;
  bool _loadingHomeStats = true;
  List<ExpenseEntry> _recentExpenses = const [];
  bool _loadingRecent = true;
  String? _recentError;
  int _recentCount = 0;
  Timer? _recentRefreshTimer;
  int _recentRequestVersion = 0;
  final Map<String, Future<String>> _receiptUrlCache = {};

  static const Color red = Color(0xFFBA3020);
  static const Color ink = Color(0xFF302923);
  static const Color muted = Color(0xFF93877E);
  static const Color paper = Color(0xFFFFFDF9);
  static const Color canvas = Color(0xFFF8F5EF);
  static const Color border = Color(0xFFEDE6DD);

  final List<String> _titles = const [
    'Trang chủ',
    'Giao dịch',
    'Chụp hóa đơn',
    'Thống kê',
    'Cá nhân',
  ];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialSelectedIndex;
    _loadRecentExpenses();
    _loadHomeStats();
    // Chỉ tới được màn hình này khi đã đăng nhập, nên đây là lúc đăng ký nhận thông báo đẩy
    PushService.instance.start(onOpened: NotificationNavigator.openPush);
  }

  @override
  void dispose() {
    _recentRefreshTimer?.cancel();
    super.dispose();
  }

  // Mở chức năng chụp hóa đơn 
  void _openReceiptCapture() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ReceiptCaptureScreen(),
      ),
    );
  }

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ProfileScreen(),
      ),
    );
  }

  void _openChat() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ChatScreen()),
    );
  }

  void _openExpenses() {
    setState(() => _selectedIndex = 1);
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ExpenseListScreen()))
        .then((_) {
          if (mounted) {
            setState(() => _selectedIndex = 0);
            _refreshHomeData();
          }
        });
  }

  Future<void> _loadRecentExpenses() async {
    final requestVersion = ++_recentRequestVersion;
    setState(() {
      _loadingRecent = true;
      _recentError = null;
    });
    try {
      final page = await _expenseService.listExpenses(page: 1);
      if (!mounted || requestVersion != _recentRequestVersion) return;
      // Keep active/completed expenses in the home feed; hide rejected and cancelled entries.
      final recent = page.items
          .where((expense) => expense.status != 'rejected' && expense.status != 'cancelled')
          .take(4)
          .toList();
      final reportStatusChanged = recent.any((expense) =>
          expense.status == 'completed' &&
          !_recentExpenses.any((previous) => previous.id == expense.id && previous.status == 'completed'));
      setState(() {
        _recentExpenses = recent;
        _recentCount = recent.length;
        _loadingRecent = false;
      });
      if (reportStatusChanged) {
        Future<void>.delayed(const Duration(seconds: 1), () {
          if (mounted) _loadHomeStats();
        });
      }
      if (recent.any((expense) => expense.isPending)) {
        _recentRefreshTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted && !_loadingRecent) _loadRecentExpenses();
        });
      } else {
        _recentRefreshTimer?.cancel();
        _recentRefreshTimer = null;
      }
    } on ApiException catch (error) {
      if (mounted && requestVersion == _recentRequestVersion) {
        setState(() {
          _recentError = error.message;
          _loadingRecent = false;
        });
      }
    } catch (_) {
      if (mounted && requestVersion == _recentRequestVersion) {
        setState(() {
          _recentError = 'Không tải được khoản chi gần đây.';
          _loadingRecent = false;
        });
      }
    }
  }

  Future<ReportSummary?> _tryLoadSummary(String period, DateTime date) async {
    try {
      return await _reportService.getSummary(period: period, date: date);
    } catch (_) {
      return null;
    }
  }

  Future<MonthlyBudget?> _tryLoadMonthlyBudget(DateTime month) async {
    try {
      final budgets = await _reportService.getBudgets(month);
      for (final budget in budgets) {
        if (budget.categoryId.isEmpty) return budget;
      }
    } catch (_) {
      // Keep the home screen usable if budget data is unavailable.
    }
    return null;
  }

  Future<void> _loadHomeStats() async {
    final now = DateTime.now();
    final summaries = await Future.wait<Object?>([
      _tryLoadSummary('month', now),
      _tryLoadSummary('week', now),
      _tryLoadMonthlyBudget(now),
    ]);
    if (!mounted) return;
    setState(() {
      _monthlySummary = summaries[0] as ReportSummary?;
      _weeklySummary = summaries[1] as ReportSummary?;
      _monthlyBudget = summaries[2] as MonthlyBudget?;
      _loadingHomeStats = false;
    });
  }

  Future<void> _openMonthlyBudget() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const BudgetScreen()));
    if (mounted) await _loadHomeStats();
  }

  Widget _buildMonthlyBudgetProgress() {
    if (_loadingHomeStats) return const SizedBox.shrink();
    final budget = _monthlyBudget;
    if (budget == null || budget.limit <= 0) {
      return InkWell(
        onTap: _openMonthlyBudget,
        borderRadius: BorderRadius.circular(7),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.tune, size: 14, color: red),
              SizedBox(width: 6),
              Expanded(child: Text('Chưa đặt hạn mức chi tiêu tháng', style: TextStyle(fontSize: 10, color: muted))),
              Text('Đặt mức', style: TextStyle(fontSize: 10, color: red)),
            ],
          ),
        ),
      );
    }

    final spent = _monthlySummary?.total ?? budget.spent;
    final percentage = (spent * 100 / budget.limit).round();
    final remaining = budget.limit - spent;
    return InkWell(
      onTap: _openMonthlyBudget,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF5EF),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFF0DED4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Hạn mức chi tiêu tháng', style: TextStyle(fontSize: 10, color: muted))),
                Text(
                  '${_formatMoney(spent)} / ${_formatMoney(budget.limit)} đ',
                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, fontWeight: FontWeight.w700, color: ink),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(
                value: (spent / budget.limit).clamp(0.0, 1.0),
                minHeight: 7,
                color: const Color(0xFF18A558),
                backgroundColor: const Color(0xFFE8E5E1),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Đã sử dụng $percentage%',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600,
                      color: percentage >= 80 ? red : const Color(0xFF287747)),
                  ),
                ),
                Text(
                  remaining >= 0 ? 'Còn ${_formatMoney(remaining)} đ' : 'Vượt ${_formatMoney(-remaining)} đ',
                  style: const TextStyle(fontSize: 10, color: muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshHomeData() async {
    await Future.wait([_loadRecentExpenses(), _loadHomeStats()]);
  }

  Future<void> _openExpenseForm() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
    );
    if (changed == true && mounted) await _refreshHomeData();
  }

  Future<void> _openExpenseDetail(ExpenseEntry expense) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ExpenseDetailScreen(expense: expense, expenseService: _expenseService),
    ));
    if (changed == true && mounted) await _refreshHomeData();
  }

  void _onTabSelected(int index) {
    if (index == 2) {
      _openReceiptCapture();
      return;
    }
    if (index == 4) {
      _openProfile();
      return;
    }
    if (index == 1) {
      _openExpenses();
      return;
    }
    if (index == 0) {
      setState(() => _selectedIndex = 0);
      return;
    }
    if (index == 3) {
      setState(() => _selectedIndex = 3);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Chức năng ${_titles[index]} sẽ được phát triển ở Sprint sau.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: canvas,
      body: SafeArea(
        child: Column(
          children: [
            if (_selectedIndex != 3) _buildHeader(),

            Expanded(
              child: _selectedIndex == 3
                  ? const StatisticsScreen()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        16, 14, 16, 24,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSummaryCard(),
                          const SizedBox(height: 18),
                          _buildSuggestionCard(),
                          const SizedBox(height: 20),
                          _buildRecentHeader(),
                          const SizedBox(height: 10),
                          _buildRecentTransactions(),
                          const SizedBox(height: 17),
                          _buildManualButton(),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'home-chat-assistant',
        tooltip: 'Hỏi trợ lý AI',
        onPressed: _openChat,
        backgroundColor: Colors.white,
        foregroundColor: red,
        elevation: 4,
        shape: const CircleBorder(side: BorderSide(color: Color(0xFFE8B8AD))),
        child: const ChibiAiMascot(),
      ),
      bottomNavigationBar: _buildBottomNavigation(),
    );
  }

  // ================= HEADER =================

  Widget _buildHeader() {
    final user = FirebaseAuth.instance.currentUser;
    final name = user?.displayName?.trim();
    final greeting = name != null && name.isNotEmpty
        ? name
        : (user?.email?.split('@').first ?? 'Bạn');

    return Container(
      padding: const EdgeInsets.fromLTRB(17, 12, 17, 12),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFAF5),
        border: Border(
          bottom: BorderSide(color: border),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.receipt_long,
            color: red,
            size: 20,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Sổ Hóa Đơn',
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: ink,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Chào $greeting',
                style: const TextStyle(
                  fontFamily: AppFonts.body,
                  fontSize: 10,
                  color: muted,
                ),
              ),
              Text(
                'Tháng ${DateTime.now().month}',
                style: const TextStyle(
                  fontFamily: AppFonts.body,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
            ],
          ),
          const NotificationBell(onOpenPush: NotificationNavigator.openPush),
          InkWell(
            onTap: _openProfile,
            borderRadius: BorderRadius.circular(30),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: Color(0xFFF0E8DF),
                  child: Icon(
                    Icons.account_circle_outlined,
                    size: 23,
                    color: ink,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: red,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ================= SUMMARY =================

  String _formatMoney(num amount) => amount.round().toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (match) => '${match[1]}.',
  );

  Widget _buildSummaryCard() {
    final now = DateTime.now();
    final summary = _monthlySummary;
    final previous = summary?.previousTotal ?? 0;
    final comparison = summary == null
        ? 'Chưa tải được thống kê tháng này'
        : 'Tháng trước: ${_formatMoney(previous)} đ';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(8), border: Border.all(color: border), boxShadow: AppTheme.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('TỔNG CHI TIÊU · THÁNG ${now.month}/${now.year}', style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted))),
            const Text('EXPENSESNAP', style: TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: muted)),
          ]),
          const SizedBox(height: 15),
          const Divider(color: border, height: 1),
          const SizedBox(height: 17),
          const Text('Tổng đã chi trong tháng', style: TextStyle(fontFamily: AppFonts.body, fontSize: 12, color: muted)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _loadingHomeStats ? 'Đang tải…' : summary == null ? 'Chưa có dữ liệu' : '${_formatMoney(summary.total)} đ',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: summary == null ? 20 : 35, fontWeight: FontWeight.bold, color: red),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Icon(summary != null && summary.total > previous ? Icons.trending_up : Icons.trending_down, size: 15, color: ink),
            const SizedBox(width: 5),
            Expanded(child: Text(comparison, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: AppFonts.body, fontSize: 10, color: ink))),
          ]),
          const SizedBox(height: 12),
          _buildMonthlyBudgetProgress(),
          const SizedBox(height: 25),
          const Divider(color: border, height: 1),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(
              child: Text(
                'Chi tiêu theo thứ trong tuần',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: AppFonts.body, fontSize: 12, fontWeight: FontWeight.w600, color: ink),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              constraints: const BoxConstraints(maxWidth: 142),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF0EC),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _weekPeakText(),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: red),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          _buildWeekChart(),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  List<(DateTime, double)> _weekChartValues() {
    final today = DateTime.now();
    final monday = DateTime(today.year, today.month, today.day).subtract(Duration(days: today.weekday - 1));
    final totals = <String, double>{};
    for (final day in _weeklySummary?.daily ?? const <DailySpending>[]) {
      totals['${day.date.year}-${day.date.month}-${day.date.day}'] = day.amount;
    }
    return List.generate(7, (index) {
      final date = monday.add(Duration(days: index));
      return (date, totals['${date.year}-${date.month}-${date.day}'] ?? 0);
    });
  }

  String _weekDayLabel(DateTime date) => const ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'][date.weekday - 1];

  String _weekChartAmount(double amount) {
    if (amount >= 1000000) {
      final millions = amount / 1000000;
      return '${millions == millions.roundToDouble() ? millions.toStringAsFixed(0) : millions.toStringAsFixed(1)}tr';
    }
    if (amount >= 1000) return '${(amount / 1000).round()}k';
    return amount.round().toString();
  }

  String _weekPeakText() {
    if (_loadingHomeStats) return 'Đang tải…';
    if (_weeklySummary == null) return 'Chưa có dữ liệu';
    final peak = _weekChartValues().reduce((a, b) => a.$2 >= b.$2 ? a : b);
    return peak.$2 <= 0 ? 'Chưa phát sinh chi' : 'Đỉnh ${_formatMoney(peak.$2)} đ · ${_weekDayLabel(peak.$1)}';
  }

  Widget _buildWeekChart() {
    if (_loadingHomeStats) {
      return const SizedBox(height: 145, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (_weeklySummary == null) {
      return const SizedBox(height: 145, child: Center(child: Text('Chưa tải được dữ liệu biểu đồ', style: TextStyle(fontSize: 11, color: muted))));
    }
    const todayColor = Color(0xFF278B62);
    const pastColor = Color(0xFFE49A39);
    const futureColor = Color(0xFFE4DED6);
    final values = _weekChartValues();
    final maximum = values.fold<double>(0, (current, item) => item.$2 > current ? item.$2 : current);
    final peakIndex = maximum <= 0 ? -1 : values.indexWhere((item) => item.$2 == maximum);
    final today = DateTime.now();

    return Column(
      children: [
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(values.length, (index) {
              final (date, amount) = values[index];
              final isToday = date.year == today.year && date.month == today.month && date.day == today.day;
              final isPast = date.isBefore(DateTime(today.year, today.month, today.day));
              final isPeak = index == peakIndex;
              final color = isPeak ? red : isToday ? todayColor : isPast ? pastColor : futureColor;
              final barHeight = maximum <= 0 ? 4.0 : (amount / maximum * 78).clamp(4.0, 78.0).toDouble();
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Column(
                    children: [
                      const Spacer(),
                      if (amount > 0) ...[
                        SizedBox(
                          height: 20,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _weekChartAmount(amount),
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: AppFonts.mono,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: isPeak || isToday ? color : ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                      ],
                      Tooltip(
                        message: '${_formatMoney(amount)} đ',
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          width: 17,
                          height: barHeight,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [color, color.withValues(alpha: 0.78)],
                            ),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                            boxShadow: [
                              BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 5, offset: const Offset(0, 2)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _weekDayLabel(date),
                        style: TextStyle(
                          fontFamily: AppFonts.mono,
                          fontSize: 10,
                          color: color,
                          fontWeight: isPeak || isToday ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      Text('${date.day}', style: const TextStyle(fontSize: 9, color: muted)),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            _weekLegendItem(todayColor, 'Hôm nay'),
            _weekLegendItem(red, 'Chi cao nhất'),
            _weekLegendItem(pastColor, 'Ngày đã qua'),
          ],
        ),
      ],
    );
  }

  Widget _weekLegendItem(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontFamily: AppFonts.body, fontSize: 9, color: muted)),
    ],
  );
  // ================= GỢI Ý =================

  Widget _buildSuggestionCard() {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(15, 20, 15, 16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFEBD3),
            border: Border.all(
              color: const Color(0xFFF4CEA4),
            ),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Transform.rotate(
                    angle: -0.1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xFFB87A2A),
                        ),
                      ),
                      child: const Text(
                        'GỢI Ý',
                        style: TextStyle(
                          fontFamily: AppFonts.mono,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFB87A2A),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Ghi lại các khoản chi mỗi ngày '
                      'để theo dõi ngân sách hiệu quả hơn.',
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 12,
                        height: 1.5,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '#NhậtKýChiTiêu · ExpenseSnap',
                  style: TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 9,
                    color: Color(0xFFB87A2A),
                  ),
                ),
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
              angle: -0.03,
              child: Container(
                width: 65,
                height: 15,
                color: const Color(0x99E7DFD1),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ================= GIAO DỊCH GẦN ĐÂY =================

  Widget _buildRecentHeader() {
    return Row(
      children: [
        const Text(
          'Gần đây',
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(width: 7),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFECE7DF),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$_recentCount mục',
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 9,
              color: muted,
            ),
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: () => _onTabSelected(1),
          child: const Text(
            'Xem tất cả ›',
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontSize: 11,
              color: muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRecentTransactions() {
    if (_loadingRecent && _recentExpenses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: _recentCardDecoration(),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_recentError != null && _recentExpenses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: _recentCardDecoration(),
        child: Column(
          children: [
            Text(_recentError!, textAlign: TextAlign.center, style: const TextStyle(color: red, fontSize: 12)),
            TextButton(onPressed: _loadRecentExpenses, child: const Text('Thử tải lại')),
          ],
        ),
      );
    }
    if (_recentExpenses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 28),
        decoration: _recentCardDecoration(),
        child: const Column(
          children: [
            Icon(Icons.receipt_long_outlined, size: 34, color: muted),
            SizedBox(height: 12),
            Text(
              'Chưa có khoản chi nào',
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 14, fontWeight: FontWeight.w600, color: ink),
            ),
            SizedBox(height: 6),
            Text(
              'Khoản chi mới sẽ xuất hiện ở đây, kể cả khi đang chờ ví xác nhận.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 11, color: muted),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: _recentCardDecoration(),
      child: Column(children: [
        for (var index = 0; index < _recentExpenses.length; index++) ...[
          _buildRecentExpense(_recentExpenses[index]),
          if (index < _recentExpenses.length - 1) const Divider(height: 1, indent: 14, endIndent: 14),
        ],
      ]),
    );
  }

  BoxDecoration _recentCardDecoration() => BoxDecoration(
    color: paper,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(color: border),
    boxShadow: AppTheme.cardShadow,
  );

  Widget _buildRecentExpense(ExpenseEntry expense) {
    final isCompleted = expense.status == 'completed';
    final (statusLabel, statusColor) = expense.pendingAction == 'update'
        ? ('ĐANG SỬA', const Color(0xFF9B6A13))
        : expense.pendingAction == 'delete'
        ? ('ĐANG XÓA', const Color(0xFF9B6A13))
        : switch (expense.status) {
            'completed' => ('ĐÃ GHI NHẬN', const Color(0xFF377657)),
            'rejected' => ('BỊ TỪ CHỐI', AppColors.ink),
            'cancel_pending' => ('ĐANG HỦY', const Color(0xFF9B6A13)),
            _ => ('ĐANG XỬ LÝ', const Color(0xFF9B6A13)),
          };
    final amount = expense.amount.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]}.',
    );
    final title = expense.merchant.trim().isEmpty ? expense.categoryName : expense.merchant.trim();
    final imagePath = expense.receiptImagePath.trim();
    final categoryColor = _recentCategoryColor(expense.categoryName);

    return InkWell(
      onTap: () => _openExpenseDetail(expense),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: categoryColor.withValues(alpha: 0.12),
              child: Icon(_recentCategoryIcon(expense.categoryName), size: 20, color: categoryColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ink)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${expense.spentAt.day}/${expense.spentAt.month}/${expense.spentAt.year}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10, color: muted),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: statusColor),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (imagePath.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _buildReceiptThumbnail(imagePath, categoryColor),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    '-$amount đ',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isCompleted ? AppColors.ink : statusColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptThumbnail(String path, Color statusColor) {
    Widget fallback() => Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
      child: Icon(Icons.receipt_long_outlined, size: 22, color: statusColor),
    );

    if (path.isEmpty) return fallback();
    final imageUrl = _receiptUrlCache.putIfAbsent(path, () => _expenseService.imageDownloadUrl(path));
    return FutureBuilder<String>(
      future: imageUrl,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return fallback();
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            snapshot.data!,
            width: 44,
            height: 44,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => fallback(),
          ),
        );
      },
    );
  }

  static IconData _recentCategoryIcon(String name) {
    if (name.contains('Ăn')) return Icons.restaurant_outlined;
    if (name.contains('Đi')) return Icons.directions_bus_outlined;
    if (name.contains('Mua')) return Icons.shopping_bag_outlined;
    if (name.contains('Hóa')) return Icons.receipt_long_outlined;
    if (name.contains('Giải')) return Icons.movie_outlined;
    if (name.contains('Sức')) return Icons.medical_services_outlined;
    return Icons.more_horiz;
  }

  static Color _recentCategoryColor(String name) {
    if (name.contains('Ăn')) return const Color(0xFFD36020);
    if (name.contains('Đi')) return const Color(0xFF4384A6);
    if (name.contains('Mua')) return const Color(0xFFA85B76);
    if (name.contains('Hóa')) return const Color(0xFF9A8435);
    if (name.contains('Giải')) return const Color(0xFFA03237);
    if (name.contains('Sức')) return const Color(0xFF398360);
    return const Color(0xFF7A736B);
  }

  // ================= NHẬP TAY =================

  Widget _buildManualButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _openExpenseForm,
        icon: const Icon(
          Icons.add_circle_outline,
          size: 16,
        ),
        label: const Text(
          'NHẬP TAY HÓA ĐƠN KHÔNG CÓ BILL',
          style: TextStyle(
            fontFamily: AppFonts.mono,
            fontSize: 10,
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: muted,
          backgroundColor: Colors.white,
          side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(
            vertical: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      ),
    );
  }

  // ================= BOTTOM NAVIGATION =================

  Widget _buildBottomNavigation() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFFFAF5),
        border: Border(
          top: BorderSide(color: border),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _navItem(0, Icons.receipt_long_outlined),
              _navItem(1, Icons.account_balance_wallet_outlined),
              _cameraNavItem(),
              _navItem(3, Icons.bar_chart_outlined),
              _navItem(4, Icons.person_outline),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon) {
    final selected = _selectedIndex == index;

    return Expanded(
      child: InkWell(
        onTap: () => _onTabSelected(index),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected ? red : muted,
            ),
            const SizedBox(height: 5),
            Text(
              _titles[index],
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 9,
                fontWeight: selected
                    ? FontWeight.bold
                    : FontWeight.normal,
                color: selected ? red : muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cameraNavItem() {
    return Expanded(
      child: InkWell(
        onTap: _openReceiptCapture,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(
                color: red,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.camera_alt_outlined,
                color: Colors.white,
                size: 23,
              ),
            ),
            const SizedBox(height: 3),
            const Text(
              'Chụp hóa đơn',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 9,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
