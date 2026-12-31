import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/report_summary.dart';
import '../../services/report_service.dart';

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  final _service = ReportService();
  final _limitController = TextEditingController();
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  MonthlyBudget? _budget;
  double _spent = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        _service.getBudgets(_month),
        _service.getSummary(period: 'month', date: _month),
      ]);
      final budgets = values[0] as List<MonthlyBudget>;
      MonthlyBudget? totalBudget;
      for (final budget in budgets) {
        if (budget.categoryId.isEmpty) {
          totalBudget = budget;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _budget = totalBudget;
        _spent = (values[1] as ReportSummary).total;
        _limitController.text = totalBudget == null ? '' : _formatAmount(totalBudget.limit.round());
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Không tải được hạn mức. Kiểm tra kết nối rồi thử lại.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    final raw = _limitController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final limit = double.tryParse(raw);
    if (limit == null || limit <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập hạn mức lớn hơn 0đ.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.saveMonthlyBudget(month: _month, limit: limit, id: _budget?.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu hạn mức tháng.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không lưu được hạn mức. Vui lòng thử lại.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _changeMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  String _money(num value) =>
      '${value.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} đ';

  String _formatAmount(int value) =>
      value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]}.');

  @override
  Widget build(BuildContext context) {
    final limit = _budget?.limit ?? 0;
    final progress = limit <= 0 ? 0.0 : (_spent / limit).clamp(0.0, 1.0);
    final percentage = limit <= 0 ? 0 : (_spent * 100 / limit).round();
    final remaining = limit - _spent;
    return Scaffold(
      appBar: AppBar(title: const Text('Hạn mức chi tiêu')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Thử lại')),
                ]))
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      IconButton(onPressed: () => _changeMonth(-1), icon: const Icon(Icons.chevron_left)),
                      Text('${_month.month.toString().padLeft(2, '0')}/${_month.year}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      IconButton(onPressed: () => _changeMonth(1), icon: const Icon(Icons.chevron_right)),
                    ]),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            'Hạn mức chi tiêu tháng ${_month.month}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${_money(_spent)} / ${_money(limit)}',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 14),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 10,
                              color: const Color(0xFF18A558),
                              backgroundColor: const Color(0xFFEDEDED),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                limit <= 0 ? 'Chưa đặt hạn mức' : 'Đã sử dụng $percentage%',
                                style: TextStyle(
                                  color: limit > 0 && percentage >= 80
                                      ? const Color(0xFFBA3020)
                                      : const Color(0xFF287747),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                limit <= 0
                                    ? ''
                                    : remaining >= 0
                                        ? 'Còn ${_money(remaining)}'
                                        : 'Vượt ${_money(-remaining)}',
                                style: const TextStyle(color: Color(0xFF6F6F6F)),
                              ),
                            ],
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _limitController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [_ThousandsSeparatorInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Hạn mức chi tiêu tháng',
                        suffixText: 'đ',
                        border: OutlineInputBorder(),
                        helperText: 'Thông báo trong app và thông báo đẩy khi đạt 50%, 80%, 90% hoặc vượt hạn mức.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Đang lưu…' : 'Lưu hạn mức'),
                    ),
                  ],
                ),
    );
  }
}

class _ThousandsSeparatorInputFormatter extends TextInputFormatter {
  static final _nonDigits = RegExp(r'\D');
  static final _thousandsPattern = RegExp(r'(\d)(?=(\d{3})+(?!\d))');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(_nonDigits, '');
    if (digits.isEmpty) return const TextEditingValue(text: '');

    final formatted = digits.replaceAllMapped(_thousandsPattern, (match) => '${match[1]}.');
    final cursorOffset = newValue.selection.extentOffset.clamp(0, newValue.text.length).toInt();
    final digitsBeforeCursor = newValue.text.substring(0, cursorOffset).replaceAll(_nonDigits, '').length;
    var formattedCursor = 0;
    var countedDigits = 0;
    while (formattedCursor < formatted.length && countedDigits < digitsBeforeCursor) {
      if (!_nonDigits.hasMatch(formatted[formattedCursor])) countedDigits++;
      formattedCursor++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formattedCursor),
    );
  }
}
