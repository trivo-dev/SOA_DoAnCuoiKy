import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../services/api_exception.dart';
import '../../services/wallet_service.dart';

class IncomeDetailScreen extends StatefulWidget {
  const IncomeDetailScreen({super.key, required this.service, this.income, this.opening, this.startEditing = false})
    : assert((income == null) != (opening == null));

  final WalletService service;
  final WalletIncomeRecord? income;
  final WalletOpeningRecord? opening;
  final bool startEditing;

  @override
  State<IncomeDetailScreen> createState() => _IncomeDetailScreenState();
}

class _IncomeDetailScreenState extends State<IncomeDetailScreen> {
  late final TextEditingController _amountController = TextEditingController(
    text: _formatAmount(widget.income?.amount ?? widget.opening!.amount),
  );
  late final TextEditingController _descriptionController = TextEditingController(
    text: widget.income?.description ?? widget.opening!.walletName,
  );
  late DateTime _selectedDate = widget.income?.createdAt ?? widget.opening!.createdAt;
  List<WalletRecord> _wallets = const [];
  String? _selectedWalletId;
  bool _editing = false;
  bool _saving = false;
  bool _deleting = false;
  String? _error;

  bool get _isOpening => widget.opening != null;

  @override
  void initState() {
    super.initState();
    _selectedWalletId = widget.income?.walletId ?? widget.opening?.walletId;
    _editing = widget.startEditing;
    if (!_isOpening) _loadWallets();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadWallets() async {
    try {
      final wallets = await widget.service.getWallets();
      if (mounted) setState(() => _wallets = wallets);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được danh sách ví.');
    }
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      helpText: 'Chọn ngày giao dịch',
      cancelText: 'HỦY',
      confirmText: 'CHỌN',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(
        selected.year,
        selected.month,
        selected.day,
        _selectedDate.hour,
        _selectedDate.minute,
        _selectedDate.second,
      );
    });
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amountController.text.replaceAll(RegExp(r'\D'), ''));
    final income = widget.income;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Số tiền phải lớn hơn 0đ.');
      return;
    }
    if (!_isOpening && _selectedWalletId == null) {
      setState(() => _error = 'Chọn ví nhận khoản thu.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_isOpening) {
        await widget.service.updateOpeningBalance(
          walletId: widget.opening!.walletId,
          entryId: widget.opening!.id,
          name: _descriptionController.text.trim(),
          amount: amount,
          createdAt: _selectedDate,
        );
      } else {
        await widget.service.updateIncome(
          id: income!.id,
          walletId: _selectedWalletId,
          amount: amount,
          description: _descriptionController.text.trim(),
          createdAt: _selectedDate,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không lưu được thay đổi. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_isOpening ? 'Xóa số dư ban đầu?' : 'Xóa khoản thu?'),
        content: Text(
          _isOpening ? 'Ví sẽ được giữ lại và số dư hiện tại của ví sẽ trở về 0đ.' : 'Số tiền khoản thu sẽ bị trừ khỏi ví đã nhận khoản thu. Số dư ví có thể âm nếu số tiền đó đã được sử dụng.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Giữ lại')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      if (_isOpening) {
        await widget.service.deleteOpeningBalance(walletId: widget.opening!.walletId, entryId: widget.opening!.id);
      } else {
        await widget.service.deleteIncome(widget.income!.id);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không xóa được giao dịch. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  String _money(int value) => '${_formatAmount(value)} đ';

  static String _formatAmount(int value) =>
      value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

  @override
  Widget build(BuildContext context) {
    final income = widget.income;
    final opening = widget.opening;
    final date = _editing ? _selectedDate : income?.createdAt ?? opening!.createdAt;
    final walletName = income == null
        ? opening!.walletName
        : _wallets.where((wallet) => wallet.id == income.walletId).firstOrNull?.name ?? 'Ví';
    final amount = income?.amount ?? opening!.amount;

    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết khoản thu')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.paper,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: AppColors.cardBorder),
              boxShadow: AppTheme.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isOpening ? 'SỐ DƯ BAN ĐẦU' : 'KHOẢN THU', style: AppTheme.monoLabel),
                const SizedBox(height: 8),
                Text(
                  _isOpening ? walletName : (income!.description.trim().isEmpty ? 'Khoản thu' : income.description),
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text('${date.day}/${date.month}/${date.year}', style: const TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 13),
                Text(
                  '+${_money(amount)}',
                  style: const TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 21,
                    color: Color(0xFF39804D),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppColors.cardBorder),
                const SizedBox(height: 12),
                _detailRow('Ví', walletName),
                if (_isOpening)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Xóa giao dịch này sẽ giữ ví và đặt số dư hiện tại về 0đ.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
          if (_editing) ...[
            const SizedBox(height: 18),
            TextField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: _isOpening ? 'Tên ví' : 'Tên khoản thu',
                border: const OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [_IncomeAmountFormatter()],
              decoration: const InputDecoration(labelText: 'Số tiền', suffixText: 'đ', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            if (!_isOpening) ...[
              DropdownButtonFormField<String>(
                initialValue: _wallets.any((wallet) => wallet.id == _selectedWalletId) ? _selectedWalletId : null,
                decoration: const InputDecoration(labelText: 'Ví nhận khoản thu', border: OutlineInputBorder()),
                items: [for (final wallet in _wallets) DropdownMenuItem(value: wallet.id, child: Text(wallet.name))],
                onChanged: (value) => setState(() => _selectedWalletId = value),
              ),
            ],
          ],
          if (_editing) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text('Ngày giao dịch: ${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.ink)),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : (_editing ? _save : () => setState(() => _editing = true)),
            icon: Icon(_editing ? Icons.save_outlined : Icons.edit_outlined),
            label: Text(
              _saving ? 'Đang lưu…' : (_editing ? 'Lưu thay đổi' : (_isOpening ? 'Sửa thông tin ví' : 'Sửa khoản thu')),
            ),
          ),
          const SizedBox(height: 9),
          OutlinedButton.icon(
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: Text(_deleting ? 'Đang xóa…' : (_isOpening ? 'Xóa số dư ban đầu' : 'Xóa khoản thu')),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.ink),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) => Row(
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: AppColors.textSecondary)),
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}

class _IncomeAmountFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final formatted = digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
