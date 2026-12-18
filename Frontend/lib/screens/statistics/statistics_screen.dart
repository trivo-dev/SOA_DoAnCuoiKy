import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/report_summary.dart';
import '../../models/receipt.dart';
import '../../services/api_exception.dart';
import '../../services/receipt_service.dart';
import '../../services/report_service.dart';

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
  String _period = 'month';
  DateTime _selectedDate = DateTime.now();
  ReportSummary? _summary;
  List<Receipt> _receipts = [];
  int _receiptCount = 0;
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
      final receiptsFuture = ReceiptService().getReceiptCount().catchError((_) => 0);
      final listFuture = ReceiptService().listReceipts().catchError((_) => <Receipt>[]);
      final results = await Future.wait([summaryFuture, receiptsFuture, listFuture]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as ReportSummary;
        _receiptCount = results[1] as int;
        _receipts = results[2] as List<Receipt>;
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

  void _selectPeriod(String value) {
    setState(() => _period = value);
    _load();
  }

  void _changeDate(int direction) {
    setState(() {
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
                  '$_receiptCount hóa đơn đã ghi nhận',
                  style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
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
                            centerSpaceRadius: 39,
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
                            Text(
                              _compactMoney(summary.total),
                              style: const TextStyle(
                                fontFamily: AppFonts.mono,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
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
    final interval = maxValue <= 0 ? 1.0 : maxValue / 2;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bar_chart, color: AppColors.primary, size: 23),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Nhịp chi tiêu', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              if (peak != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0EB),
                    border: Border.all(color: const Color(0xFFE9A497)),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Đỉnh: ${peak.label} (${_compactMoney(peak.amount)} ₫)',
                    style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 9, color: AppColors.ink),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(_chartCaption(), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 18),
          if (bars.isEmpty || maxValue == 0)
            const _EmptyChart(message: 'Chưa có dữ liệu theo ngày.')
          else
            SizedBox(
              height: 180,
              child: BarChart(
                BarChartData(
                  maxY: maxValue * 1.18,
                  barGroups: [
                    for (var i = 0; i < bars.length; i++)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: bars[i].amount,
                            color: bars[i] == peak ? AppColors.ink : const Color(0xFFE9E0D8),
                            width: _period == 'month' ? 9 : 18,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ],
                      ),
                  ],
                  gridData: FlGridData(
                    show: true,
                    horizontalInterval: interval,
                    getDrawingHorizontalLine: (_) => const FlLine(color: Color(0xFFEFE6E0), dashArray: [3, 3]),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 43,
                        getTitlesWidget: (value, meta) => Text(
                          _compactMoney(value),
                          style: const TextStyle(fontSize: 8, color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: _chartLabelInterval(bars.length),
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= bars.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              bars[index].label,
                              style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 8),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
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
              onPressed: _receipts.isEmpty ? null : _showAllReceipts,
              child: Text(
                'Xem tất cả $_receiptCount hóa đơn',
                style: const TextStyle(fontSize: 11, decoration: TextDecoration.underline),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_receipts.isEmpty)
          const _EmptyChart(message: 'Chưa có hóa đơn được lưu.')
        else
          _receiptTile(_receipts.first),
      ],
    ),
  );

  Widget _receiptTile(Receipt receipt) => Container(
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
          child: Image.network(
            receipt.imageUrl,
            width: 82,
            height: 88,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              width: 82,
              height: 88,
              color: AppColors.chip,
              child: const Icon(Icons.receipt_long_outlined, color: AppColors.textSecondary),
            ),
          ),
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
                      'HĐ: #VN-${receipt.id.toString().padLeft(6, '0')}',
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
              const Text(
                'Hóa đơn chi tiêu',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(_receiptDate(receipt.createdAt), style: AppTheme.monoLabel.copyWith(fontSize: 10)),
              const SizedBox(height: 3),
              const Text('Ảnh chứng từ đã lưu', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ],
    ),
  );

  void _showAllReceipts() {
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
                  itemCount: _receipts.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _receiptTile(_receipts[index]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _receiptDate(DateTime value) {
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} · $hour:$minute';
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
      return [for (var i = 0; i < monthly.length; i++) _ChartPoint('${i + 1}', monthly[i])];
    }
    final days = List.generate(
      summary.endDate.difference(summary.startDate).inDays + 1,
      (index) => summary.startDate.add(Duration(days: index)),
    );
    final amounts = {for (final item in summary.daily) _dayKey(item.date): item.amount};
    return [for (final day in days) _ChartPoint('${day.day}', amounts[_dayKey(day)] ?? 0)];
  }

  static String _dayKey(DateTime value) => '${value.year}-${value.month}-${value.day}';
  static int _percentage(double amount, double total) => total <= 0 ? 0 : (amount / total * 100).round();
  static double _chartLabelInterval(int count) => count > 20
      ? 5
      : count > 10
      ? 2
      : 1;
  static String _compactMoney(double value) =>
      value >= 1000000 ? '${(value / 1000000).toStringAsFixed(0)}tr' : '${(value / 1000).toStringAsFixed(0)}k';

  static String _money(double value) {
    final digits = value.round().toString();
    final grouped = digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return '$grouped ₫';
  }
}

class _ChartPoint {
  const _ChartPoint(this.label, this.amount);

  final String label;
  final double amount;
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
