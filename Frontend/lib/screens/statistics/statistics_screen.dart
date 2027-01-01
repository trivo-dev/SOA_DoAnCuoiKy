import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../models/report_summary.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import '../../services/report_service.dart';
import '../../services/wallet_service.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  static const _periods = ['day', 'week', 'month', 'year'];
  static const _periodNames = ['Ngày', 'Tuần', 'Tháng', 'Năm'];
  static const _palette = [
    Color(0xFFA96D00),
    Color(0xFF5C7F93),
    Color(0xFF8B607A),
    Color(0xFF4E8066),
    Color(0xFF92766F),
    Color(0xFFD64933),
    Color(0xFF8C8D59),
  ];

  final _service = ReportService();
  final _expenseService = ExpenseService();
  final _walletService = WalletService();
  final Map<String, Future<String>> _imageUrlCache = {};
  String _period = 'month';
  DateTime _selectedDate = DateTime.now();
  ReportSummary? _summary;
  List<ExpenseEntry> _expenseReceipts = [];
  double _monthIncomeTotal = 0;
  double _monthOpeningBalanceTotal = 0;
  int? _touchedMonthIndex;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summaryFuture = _service.getSummary(period: _period, date: _selectedDate);
      final receiptsFuture = _loadExpenseReceipts().catchError((_) => <ExpenseEntry>[]);
      final incomesFuture = _period == 'month'
          ? _walletService.getIncomes().catchError((_) => <WalletIncomeRecord>[])
          : Future.value(<WalletIncomeRecord>[]);
      final openingBalancesFuture = _period == 'month'
          ? _walletService.getOpeningBalances().catchError((_) => <WalletOpeningRecord>[])
          : Future.value(<WalletOpeningRecord>[]);
      final results = await Future.wait([summaryFuture, receiptsFuture, incomesFuture, openingBalancesFuture]);
      if (!mounted) return;
      final start = DateTime(_selectedDate.year, _selectedDate.month);
      final end = DateTime(_selectedDate.year, _selectedDate.month + 1);
      final incomes = results[2] as List<WalletIncomeRecord>;
      final openingBalances = results[3] as List<WalletOpeningRecord>;
      final monthIncome = incomes
          .where((income) => !income.createdAt.isBefore(start) && income.createdAt.isBefore(end))
          .fold<double>(0, (total, income) => total + income.amount);
      final monthOpeningBalance = openingBalances
          .where((opening) => !opening.createdAt.isBefore(start) && opening.createdAt.isBefore(end))
          .fold<double>(0, (total, opening) => total + opening.amount);
      setState(() {
        _summary = results[0] as ReportSummary;
        _expenseReceipts = results[1] as List<ExpenseEntry>;
        _monthIncomeTotal = monthIncome;
        _monthOpeningBalanceTotal = monthOpeningBalance;
        _touchedMonthIndex = null;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Không tải được dữ liệu thống kê.';
          _loading = false;
        });
      }
    }
  }

  Future<List<ExpenseEntry>> _loadExpenseReceipts() async {
    final receipts = <ExpenseEntry>[];
    var pageNumber = 1;
    while (true) {
      final page = await _expenseService.listExpenses(page: pageNumber, status: 'completed', hasReceipt: true);
      receipts.addAll(page.items.where((expense) => expense.receiptImagePath.isNotEmpty));
      if (!page.hasNext) break;
      pageNumber++;
    }
    return receipts;
  }

  void _selectPeriod(String value) {
    setState(() {
      _period = value;
      _touchedMonthIndex = null;
    });
    _load();
  }

  void _changeDate(int direction) {
    setState(() {
      _touchedMonthIndex = null;
      _selectedDate = switch (_period) {
        'day' => _selectedDate.add(Duration(days: direction)),
        'week' => _selectedDate.add(Duration(days: 7 * direction)),
        'year' => DateTime(_selectedDate.year + direction, 1, 1),
        _ => DateTime(_selectedDate.year, _selectedDate.month + direction, 1),
      };
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Thử lại')),
            ],
          ),
        ),
      );
    }

    final summary = _summary!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 30),
        children: [
          _pageHeading(),
          const SizedBox(height: 16),
          _periodPicker(),
          const SizedBox(height: 12),
          _dateNavigator(),
          const SizedBox(height: 20),
          _totalCard(summary),
          if (_period == 'month') ...[const SizedBox(height: 14), _netIncomeCard(summary.total)],
          const SizedBox(height: 18),
          _categoryCard(summary),
          const SizedBox(height: 18),
          _dailyCard(summary),
          const SizedBox(height: 18),
          _receiptsCard(),
        ],
      ),
    );
  }

  Widget _pageHeading() => Row(
    children: [
      const Expanded(
        child: Text(
          'Thống kê',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
      ),
      _stamp('TỔNG HỢP', color: AppColors.textSecondary),
    ],
  );

  Widget _periodPicker() => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(
      color: const Color(0xFFF3EBE5),
      border: Border.all(color: const Color(0xFFEAD9D0)),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Row(
      children: [
        for (var i = 0; i < _periods.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => _selectPeriod(_periods[i]),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _period == _periods[i] ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: _period == _periods[i] ? AppTheme.cardShadow : null,
                ),
                child: Text(
                  _periodNames[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: _period == _periods[i] ? FontWeight.w700 : FontWeight.w400,
                    color: _period == _periods[i] ? AppColors.ink : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _dateNavigator() => Container(
    height: 48,
    decoration: BoxDecoration(
      color: const Color(0xFFFAF2ED),
      border: Border.all(color: const Color(0xFFEEDDD4)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        IconButton(onPressed: () => _changeDate(-1), icon: const Icon(Icons.chevron_left, size: 22)),
        const Icon(Icons.calendar_month_outlined, size: 18, color: AppColors.primary),
        Expanded(
          child: Text(
            _dateLabel(),
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(onPressed: () => _changeDate(1), icon: const Icon(Icons.chevron_right, size: 22)),
      ],
    ),
  );

  Widget _totalCard(ReportSummary summary) {
    final change = summary.previousTotal == 0
        ? null
        : ((summary.total - summary.previousTotal) / summary.previousTotal * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFEEDDD4)),
        borderRadius: BorderRadius.circular(13),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_totalLabel(), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ),
              Transform.rotate(angle: -0.09, child: _stamp('ĐÃ ĐỐI SOÁT', color: AppColors.primary)),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _money(summary.total),
              style: const TextStyle(
                fontFamily: AppFonts.mono,
                fontSize: 38,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (change != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: change > 0 ? const Color(0xFFFFEBD3) : const Color(0xFFE7F0E9),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    '${change > 0 ? '↗' : '↘'}${change.abs()}%',
                    style: TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: change > 0 ? const Color(0xFF9C6200) : const Color(0xFF3E7556),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  change == null ? 'Chưa có dữ liệu kỳ trước' : 'so với kỳ trước (${_money(summary.previousTotal)})',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.cardBorder),
          ),
          Row(
            children: [
              const Icon(Icons.receipt_long_outlined, size: 17, color: AppColors.textSecondary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Số chứng từ hóa đơn', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFFF4EAE4), borderRadius: BorderRadius.circular(5)),
                child: Text(
                  '${_expenseReceipts.length} hóa đơn đã ghi nhận',
                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _netIncomeCard(double expenseTotal) {
    final moneyInTotal = _monthIncomeTotal + _monthOpeningBalanceTotal;
    final net = moneyInTotal - expenseTotal;
    final maximum = math.max(moneyInTotal, expenseTotal);

    Widget flow(String label, double amount, Color color) {
      final progress = maximum <= 0 ? 0.0 : (amount / maximum).clamp(0.0, 1.0).toDouble();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _money(amount),
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 12, color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                height: 20,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFFECE5DF)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: progress > 0.25 ? Colors.white : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Thu nhập ròng', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              Tooltip(
                message: 'Tiền vào gồm khoản thu và số dư ban đầu của ví mới tạo trong tháng, trừ tổng khoản chi.',
                child: Icon(Icons.info_outline, size: 17, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${net >= 0 ? '+' : '-'}${_money(net.abs())}',
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: net >= 0 ? const Color(0xFF39804D) : AppColors.primary,
            ),
          ),
          flow('Khoản thu + số dư ví mới', moneyInTotal, const Color(0xFF5C7F93)),
          flow('Khoản chi', expenseTotal, AppColors.primary),
        ],
      ),
    );
  }

  Widget _categoryCard(ReportSummary summary) {
    final categories = summary.categories;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.pie_chart_outline, color: AppColors.primary, size: 22),
              const SizedBox(width: 9),
              const Expanded(
                child: Text('Phân bổ khoản mục', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              Text('${categories.length} DANH MỤC', style: AppTheme.monoLabel),
            ],
          ),
          const SizedBox(height: 22),
          if (categories.isEmpty)
            const _EmptyChart(message: 'Chưa có khoản chi trong kỳ này.')
          else ...[
            SizedBox(
              height: 170,
              child: Row(
                children: [
                  SizedBox(
                    width: 158,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        PieChart(
                          PieChartData(
                            sectionsSpace: 1,
                            centerSpaceRadius: 46,
                            sections: [
                              for (var i = 0; i < categories.length; i++)
                                PieChartSectionData(
                                  value: categories[i].amount,
                                  color: _palette[i % _palette.length],
                                  title: '',
                                  radius: 22,
                                ),
                            ],
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'TỔNG CHI',
                              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: AppColors.textSecondary),
                            ),
                            SizedBox(
                              width: 90,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _groupedNumber(summary.total),
                                  style: const TextStyle(
                                    fontFamily: AppFonts.mono,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const Text('₫', style: TextStyle(color: AppColors.primary, fontSize: 10)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < math.min(categories.length, 6); i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _palette[i % _palette.length],
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${categories[i].name} (${_percentage(categories[i].amount, summary.total)}%)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 13),
              child: Divider(height: 1, color: AppColors.cardBorder),
            ),
            for (var i = 0; i < categories.length; i++)
              _categoryRow(categories[i], summary.total, _palette[i % _palette.length]),
          ],
        ],
      ),
    );
  }

  Widget _categoryRow(CategorySpending item, double total, Color color) {
    final percentage = _percentage(item.amount, total);
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  item.name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: color),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
              Text(
                _money(item.amount),
                style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: percentage / 100,
                    minHeight: 6,
                    color: color,
                    backgroundColor: const Color(0xFFF0E9E3),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 32,
                child: Text(
                  '$percentage%',
                  textAlign: TextAlign.right,
                  style: AppTheme.monoLabel.copyWith(fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: AppColors.cardBorder),
        ],
      ),
    );
  }

  Widget _dailyCard(ReportSummary summary) {
    final bars = _chartData(summary);
    final peak = bars.isEmpty ? null : bars.reduce((a, b) => a.amount >= b.amount ? a : b);
    final maxValue = bars.fold<double>(0, (value, item) => math.max(value, item.amount));
    final peakIndex = peak == null ? -1 : bars.indexOf(peak);
    final todayIndex = bars.indexWhere((item) => item.isToday);
    final todayAmount = todayIndex < 0 ? null : bars[todayIndex].amount;
    final dailyAmount = _period == 'day' ? summary.total : todayAmount;
    final dailyAmountLabel = _period == 'day' && todayIndex < 0 ? 'Ngày đã chọn chi:' : 'Hôm nay đã chi:';
    final periodDays = summary.endDate.difference(summary.startDate).inDays + 1;
    final averagePerDay = periodDays <= 0 ? 0.0 : summary.total / periodDays;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF0E2DC)),
        boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bar_chart, color: AppColors.primary, size: 23),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Nhịp chi tiêu ngày',
                  maxLines: 2,
                  style: TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w700),
                ),
              ),
              if (peak != null)
                Container(
                  constraints: const BoxConstraints(maxWidth: 164),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0EB),
                    border: Border.all(color: const Color(0xFFEBA49B)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Icon(Icons.push_pin_outlined, size: 12, color: AppColors.primary),
                        ),
                        TextSpan(text: ' Đỉnh: ${peak.dateLabel} (${_money(peak.amount).replaceAll('₫', 'đ')})'),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 10,
                      height: 1.25,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(_chartCaption(), style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.textSecondary)),
          const SizedBox(height: 14),
          if (bars.isEmpty || maxValue == 0)
            const _EmptyChart(message: 'Chưa có dữ liệu theo ngày.')
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final chartWidth = constraints.maxWidth;
                final selectedIndex = _period == 'month' ? _touchedMonthIndex : null;
                final plotWidth = math.max(1.0, chartWidth - 57);
                final centerX = selectedIndex == null ? 0.0 : 4 + plotWidth * (selectedIndex + 0.5) / bars.length;
                final tooltipLeft = selectedIndex == null
                    ? 0.0
                    : (centerX - 85).clamp(0.0, math.max(0.0, chartWidth - 174)).toDouble();
                return SizedBox(
                  height: 196,
                  width: double.infinity,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: _period == 'month'
                        ? (details) => _selectChartDay(details.localPosition.dx, chartWidth, bars.length)
                        : null,
                    onPanDown: _period == 'month'
                        ? (details) => _selectChartDay(details.localPosition.dx, chartWidth, bars.length)
                        : null,
                    onPanUpdate: _period == 'month'
                        ? (details) => _selectChartDay(details.localPosition.dx, chartWidth, bars.length)
                        : null,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _DailySpendingChartPainter(
                              bars: bars,
                              maxY: _chartMaximum(maxValue),
                              peakIndex: peakIndex,
                              period: _period,
                              selectedIndex: selectedIndex,
                            ),
                          ),
                        ),
                        if (selectedIndex != null)
                          Positioned(
                            left: tooltipLeft,
                            top: 0,
                            child: IgnorePointer(
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 174),
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF393634).withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(5),
                                  boxShadow: const [BoxShadow(color: Color(0x18000000), blurRadius: 5)],
                                ),
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '${bars[selectedIndex].dateLabel}/${_selectedDate.year}: ',
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                      TextSpan(
                                        text: _money(bars[selectedIndex].amount).replaceAll('₫', 'đ'),
                                        style: const TextStyle(color: Color(0xFFFF8170), fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7EEE8),
              border: Border.all(color: const Color(0xFFEEDDD4)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Chi tiêu trung bình ngày:',
                        style: TextStyle(fontFamily: AppFonts.mono, fontSize: 10, color: AppColors.textSecondary),
                      ),
                    ),
                    Text(
                      '${_money(averagePerDay).replaceAll('₫', 'đ')}/ngày',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                if (dailyAmount != null && (_period == 'day' || todayIndex >= 0)) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const DecoratedBox(
                        decoration: BoxDecoration(color: Color(0xFF4F8A78), shape: BoxShape.circle),
                        child: SizedBox(width: 8, height: 8),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          dailyAmountLabel,
                          style: const TextStyle(
                            fontFamily: AppFonts.mono,
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        _money(dailyAmount).replaceAll('₫', 'đ'),
                        style: const TextStyle(
                          fontFamily: AppFonts.mono,
                          fontSize: 11,
                          color: Color(0xFF4F8A78),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _selectChartDay(double localX, double width, int barCount) {
    if (barCount == 0 || width <= 57) return;
    const plotLeft = 4.0;
    final plotWidth = width - 57;
    final index = ((localX - plotLeft) / (plotWidth / barCount)).floor().clamp(0, barCount - 1);
    if (_touchedMonthIndex == index) return;
    setState(() => _touchedMonthIndex = index);
  }

  Widget _receiptsCard() => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.photo_camera_outlined, size: 21, color: AppColors.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Chứng từ tiêu biểu', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: _expenseReceipts.isEmpty ? null : _showAllExpenseReceipts,
              child: Text(
                'Xem tất cả ${_expenseReceipts.length} chứng từ',
                style: const TextStyle(fontSize: 11, decoration: TextDecoration.underline),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_expenseReceipts.isEmpty)
          const _EmptyChart(message: 'Chưa có khoản chi đã ghi nhận kèm ảnh.')
        else
          _expenseReceiptTile(_expenseReceipts.first),
      ],
    ),
  );

  Widget _expenseReceiptTile(ExpenseEntry expense) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFEEDDD4)),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: _expenseReceiptImage(expense.receiptImagePath, width: 82, height: 88),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'HĐ: #VN-${expense.id.toString().padLeft(6, '0')}',
                      style: AppTheme.monoLabel.copyWith(fontSize: 10),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFFFE8C6), borderRadius: BorderRadius.circular(4)),
                    child: const Text(
                      'ĐÃ LƯU',
                      style: TextStyle(fontFamily: AppFonts.mono, fontSize: 8, color: Color(0xFF915C08)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                expense.merchant.isNotEmpty ? expense.merchant : expense.categoryName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${expense.categoryName} · ${_expenseDate(expense.spentAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoLabel.copyWith(fontSize: 9),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _money(expense.amount.toDouble()).replaceAll('₫', 'đ'),
                    style: const TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 11,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _expenseReceiptImage(String path, {required double width, required double height}) => FutureBuilder<String>(
    future: _imageUrlCache.putIfAbsent(path, () => _expenseService.imageDownloadUrl(path)),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _receiptImagePlaceholder(width, height);
      }
      if (!snapshot.hasData) {
        return Container(
          width: width,
          height: height,
          color: AppColors.chip,
          alignment: Alignment.center,
          child: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return Image.network(
        snapshot.data!,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _receiptImagePlaceholder(width, height),
      );
    },
  );

  Widget _receiptImagePlaceholder(double width, double height) => Container(
    width: width,
    height: height,
    color: AppColors.chip,
    child: const Icon(Icons.receipt_long_outlined, color: AppColors.textSecondary),
  );

  void _showAllExpenseReceipts() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 12, 10),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Tất cả chứng từ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: _expenseReceipts.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _expenseReceiptTile(_expenseReceipts[index]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _expenseDate(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    return '$day/$month/${value.year}';
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFAF2ED),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: const Color(0xFFEEDDD4)),
      boxShadow: AppTheme.cardShadow,
    ),
    child: child,
  );

  Widget _stamp(String label, {required Color color}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      border: Border.all(color: color.withValues(alpha: 0.8), width: 1.5),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontFamily: AppFonts.mono,
        fontSize: 9,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: color,
      ),
    ),
  );

  String _dateLabel() => switch (_period) {
    'day' => '${_selectedDate.day} Tháng ${_selectedDate.month}, ${_selectedDate.year}',
    'week' =>
      'Tuần ${_summary?.startDate.day ?? _selectedDate.day} – ${_summary?.endDate.day ?? _selectedDate.day}, ${_selectedDate.year}',
    'year' => 'Năm ${_selectedDate.year}',
    _ => 'Tháng ${_selectedDate.month}, ${_selectedDate.year}',
  };

  String _totalLabel() => switch (_period) {
    'day' => 'TỔNG CHI TIÊU NGÀY NÀY',
    'week' => 'TỔNG CHI TIÊU TUẦN NÀY',
    'year' => 'TỔNG CHI TIÊU NĂM NÀY',
    _ => 'TỔNG CHI TIÊU THÁNG NÀY',
  };

  String _chartCaption() => _period == 'month'
      ? 'Biểu đồ cột mô phỏng mức chi từng ngày trong tháng ${_selectedDate.month}.'
      : _period == 'year'
      ? 'Mức chi từng tháng trong năm ${_selectedDate.year}.'
      : _period == 'week'
      ? 'Mức chi từng ngày trong tuần này.'
      : 'Mức chi trong ngày đã chọn.';

  List<_ChartPoint> _chartData(ReportSummary summary) {
    if (_period == 'year') {
      final monthly = List<double>.filled(12, 0);
      for (final item in summary.daily) {
        monthly[item.date.month - 1] += item.amount;
      }
      return [for (var i = 0; i < monthly.length; i++) _ChartPoint('${i + 1}', monthly[i], 'Tháng ${i + 1}')];
    }
    final days = List.generate(
      summary.endDate.difference(summary.startDate).inDays + 1,
      (index) => summary.startDate.add(Duration(days: index)),
    );
    final amounts = {for (final item in summary.daily) _dayKey(item.date): item.amount};
    return [
      for (final day in days)
        _ChartPoint(
          '${day.day}',
          amounts[_dayKey(day)] ?? 0,
          '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}',
          isToday: _isSameDate(day, DateTime.now()),
        ),
    ];
  }

  static double _chartMaximum(double value) {
    if (value <= 0) return 1;
    final step = value >= 200000
        ? 250000.0
        : value >= 100000
        ? 100000.0
        : 50000.0;
    return (value / step).ceil() * step;
  }

  static String _dayKey(DateTime value) => '${value.year}-${value.month}-${value.day}';
  static bool _isSameDate(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  static int _percentage(double amount, double total) => total <= 0 ? 0 : (amount / total * 100).round();
  static String _groupedNumber(double value) {
    final digits = value.round().toString();
    return digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  }

  static String _money(double value) => '${_groupedNumber(value)} ₫';
}

class _ChartPoint {
  const _ChartPoint(this.label, this.amount, this.dateLabel, {this.isToday = false});

  final String label;
  final double amount;
  final String dateLabel;
  final bool isToday;
}

class _DailySpendingChartPainter extends CustomPainter {
  const _DailySpendingChartPainter({
    required this.bars,
    required this.maxY,
    required this.peakIndex,
    required this.period,
    this.selectedIndex,
  });

  final List<_ChartPoint> bars;
  final double maxY;
  final int peakIndex;
  final String period;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty || size.width <= 0 || size.height <= 0) return;
    const left = 4.0;
    const right = 53.0;
    const top = 18.0;
    const bottom = 31.0;
    final plotRight = math.max(left + 1, size.width - right);
    final plotBottom = size.height - bottom;
    final plotHeight = math.max(1.0, plotBottom - top);
    final plotWidth = plotRight - left;
    final interval = maxY / 2;

    for (var tick = 1; tick <= 2; tick++) {
      final value = interval * tick;
      final y = plotBottom - (value / maxY) * plotHeight;
      _drawDashedLine(canvas, Offset(left, y), Offset(plotRight, y));
      _drawText(
        canvas,
        '${_compact(value)} đ',
        Offset(plotRight + 7, y - 7),
        const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: AppColors.textSecondary),
      );
    }

    canvas.drawLine(Offset(left, plotBottom), Offset(plotRight, plotBottom), Paint()..color = const Color(0xFFD8D0CA));

    final groupWidth = plotWidth / bars.length;
    final barWidth = math.min(12.0, groupWidth * 0.68);
    for (var i = 0; i < bars.length; i++) {
      final amount = bars[i].amount;
      final isToday = bars[i].isToday;
      if (amount <= 0 && !isToday) continue;
      final centerX = left + groupWidth * (i + 0.5);
      final barTop = amount <= 0 ? plotBottom : plotBottom - (amount / maxY).clamp(0.0, 1.0).toDouble() * plotHeight;
      final rect = Rect.fromLTRB(centerX - barWidth / 2, barTop, centerX + barWidth / 2, plotBottom);
      final isPeak = i == peakIndex;
      if (isPeak && amount > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(2), const Radius.circular(2)),
          Paint()
            ..color = const Color(0xFFE6A19A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
      if (amount > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2)),
          Paint()
            ..color = isToday
                ? const Color(0xFF4F8A78)
                : isPeak
                ? const Color(0xFFB92F1D)
                : const Color(0xFFD98A32),
        );
      }
      final showAmount = period == 'month' ? isPeak : isToday || isPeak;
      if (showAmount) {
        final amountLabel = amount.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
        final labelPainter = TextPainter(
          text: TextSpan(
            text: amountLabel,
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: isPeak ? const Color(0xFFB92F1D) : const Color(0xFF4F8A78),
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final labelX = (centerX - labelPainter.width / 2).clamp(left, plotRight - labelPainter.width).toDouble();
        labelPainter.paint(canvas, Offset(labelX, math.max(0, barTop - labelPainter.height - 5)));
      }
    }

    if (selectedIndex != null && selectedIndex! >= 0 && selectedIndex! < bars.length) {
      final index = selectedIndex!;
      final centerX = left + groupWidth * (index + 0.5);
      final amount = bars[index].amount;
      final markerY = amount <= 0 ? plotBottom : plotBottom - (amount / maxY).clamp(0.0, 1.0).toDouble() * plotHeight;
      canvas.drawLine(
        Offset(centerX, top),
        Offset(centerX, plotBottom),
        Paint()
          ..color = const Color(0xFF635E56).withValues(alpha: 0.72)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(Offset(centerX, markerY), 4.2, Paint()..color = Colors.white);
      canvas.drawCircle(
        Offset(centerX, markerY),
        3,
        Paint()
          ..color = const Color(0xFFB92F1D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    for (final index in _labelIndexes(groupWidth)) {
      final centerX = left + groupWidth * (index + 0.5);
      final isPeak = index == peakIndex;
      final label = period == 'month'
          ? bars[index].label.padLeft(2, '0')
          : period == 'year'
          ? bars[index].label
          : bars[index].dateLabel;
      _drawText(
        canvas,
        label,
        Offset(centerX, plotBottom + 7),
        TextStyle(
          fontFamily: AppFonts.mono,
          fontSize: 9,
          fontWeight: isPeak || bars[index].isToday ? FontWeight.w700 : FontWeight.normal,
          color: bars[index].isToday
              ? const Color(0xFF4F8A78)
              : isPeak
              ? const Color(0xFFB92F1D)
              : AppColors.textSecondary,
        ),
        centered: true,
      );
    }
  }

  List<int> _labelIndexes(double groupWidth) {
    if (bars.length == 1) return const [0];
    if (period == 'week') return List.generate(bars.length, (index) => index);
    if (period != 'month') {
      final indexes = <int>{0, bars.length - 1, peakIndex};
      if (period == 'year') indexes.addAll([3, 6, 9].where((index) => index < bars.length));
      indexes.removeWhere((index) => index < 0 || index >= bars.length);
      return indexes.toList()..sort();
    }

    final anchors = <int>{0, bars.length - 1};
    for (final day in ['10', '20']) {
      final index = bars.indexWhere((item) => item.label == day);
      if (index >= 0) anchors.add(index);
    }
    anchors.removeWhere((index) => index < 0 || index >= bars.length);

    // Keep today's label first, then the peak, so nearby month-end labels never collide.
    final todayIndex = bars.indexWhere((item) => item.isToday);
    final candidates = <int>{if (todayIndex >= 0) todayIndex, if (peakIndex >= 0) peakIndex, ...anchors};
    final ordered = <int>[if (todayIndex >= 0) todayIndex, if (peakIndex >= 0) peakIndex];
    ordered.addAll(anchors.where((index) => !ordered.contains(index)).toList()..sort());

    final accepted = <int>[];
    for (final index in ordered) {
      if (!candidates.contains(index)) continue;
      final text = period == 'month'
          ? bars[index].label.padLeft(2, '0')
          : period == 'year'
          ? bars[index].label
          : bars[index].dateLabel;
      final width = _textWidth(text);
      final overlaps = accepted.any((other) {
        final otherText = period == 'month'
            ? bars[other].label.padLeft(2, '0')
            : period == 'year'
            ? bars[other].label
            : bars[other].dateLabel;
        final minimumDistance = (width + _textWidth(otherText)) / 2 + 4;
        return (index - other).abs() * groupWidth < minimumDistance;
      });
      if (!overlaps) accepted.add(index);
    }
    return accepted..sort();
  }

  double _textWidth(String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  void _drawDashedLine(Canvas canvas, Offset start, Offset end) {
    const dash = 3.0;
    const gap = 4.0;
    final paint = Paint()..color = const Color(0xFFF0E1DC);
    for (var x = start.dx; x < end.dx; x += dash + gap) {
      canvas.drawLine(Offset(x, start.dy), Offset(math.min(x + dash, end.dx), end.dy), paint);
    }
  }

  void _drawText(Canvas canvas, String text, Offset position, TextStyle style, {bool centered = false}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(canvas, Offset(centered ? position.dx - painter.width / 2 : position.dx, position.dy));
  }

  static String _compact(double amount) {
    if (amount >= 1000000) {
      final value = (amount / 1000000)
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
      return '${value.replaceAll('.', ',')}tr';
    }
    return '${(amount / 1000).toStringAsFixed(0)}k';
  }

  @override
  bool shouldRepaint(covariant _DailySpendingChartPainter oldDelegate) =>
      oldDelegate.bars != bars ||
      oldDelegate.maxY != maxY ||
      oldDelegate.peakIndex != peakIndex ||
      oldDelegate.period != period;
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 120,
    child: Center(
      child: Text(message, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
    ),
  );
}
