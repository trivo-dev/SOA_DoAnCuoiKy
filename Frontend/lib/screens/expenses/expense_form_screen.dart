import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../models/expense.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';

class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key, this.expenseService, this.expense});

  final ExpenseService? expenseService;
  final ExpenseEntry? expense;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  late final ExpenseService _service = widget.expenseService ?? ExpenseService();
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _note = TextEditingController();
  final _picker = ImagePicker();
  List<ExpenseCategory> _categories = const [];
  List<WalletChoice> _wallets = const [];
  int? _categoryId;
  int? _walletId;
  DateTime _spentAt = DateUtils.dateOnly(DateTime.now());
  XFile? _image;
  bool _removeImage = false;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  bool get _isEditing => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    if (expense != null) {
      _amount.text = _formatAmount(expense.amount.round().toString());
      _merchant.text = expense.merchant;
      _note.text = expense.note;
      _categoryId = expense.categoryId;
      _walletId = expense.walletId;
      _spentAt = expense.spentAt;
    }
    _loadOptions();
  }

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final results = await Future.wait([_service.listCategories(), _service.listWallets()]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<ExpenseCategory>;
        _wallets = results[1] as List<WalletChoice>;
        _categoryId ??= _categories.firstOrNull?.id;
        if (_walletId != null && !_wallets.any((wallet) => wallet.id == _walletId)) _walletId = null;
        _walletId ??= _wallets.firstOrNull?.id;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _loadError = error.message);
    } catch (_) {
      if (mounted) setState(() => _loadError = 'Không tải được danh mục hoặc danh sách ví.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final selected = await _picker.pickImage(source: source, maxWidth: 1800, imageQuality: 85);
      if (selected != null && mounted) {
        setState(() {
          _image = selected;
          _removeImage = false;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không mở được ảnh. Vui lòng thử lại.')));
      }
    }
  }

  Future<void> _chooseImage() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Chọn từ thư viện'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Chụp ảnh'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _spentAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      helpText: 'Chọn ngày chi',
      cancelText: 'HỦY',
      confirmText: 'CHỌN',
    );
    if (selected != null && mounted) setState(() => _spentAt = DateUtils.dateOnly(selected));
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_walletId == null || _categoryId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cần có danh mục và ví để lưu khoản chi.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final amount = int.parse(_amount.text.replaceAll('.', ''));
      if (_isEditing) {
        await _service.updateExpense(
          expense: widget.expense!,
          walletId: _walletId,
          categoryId: _categoryId,
          amount: amount,
          spentAt: _spentAt,
          merchant: _merchant.text,
          note: _note.text,
          receiptImage: _image,
          removeReceiptImage: _removeImage,
        );
      } else {
        await _service.createExpense(
          walletId: _walletId!,
          categoryId: _categoryId!,
          amount: amount,
          spentAt: _spentAt,
          merchant: _merchant.text,
          note: _note.text,
          receiptImage: _image,
        );
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(content: Text(_isEditing ? 'Đã gửi yêu cầu sửa đến ví.' : 'Khoản chi đang chờ ví xác nhận.')),
      );
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không lưu được khoản chi. Vui lòng thử lại.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Sửa khoản chi' : 'Thêm khoản chi')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _loadError = null;
                        });
                        _loadOptions();
                      },
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  TextFormField(
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: [_ThousandsSeparatorInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Số tiền',
                      suffixText: 'đ',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
                    validator: (value) {
                      final parsed = int.tryParse((value ?? '').replaceAll('.', ''));
                      return parsed == null || parsed <= 0 ? 'Nhập số tiền lớn hơn 0.' : null;
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    initialValue: _categoryId,
                    decoration: const InputDecoration(labelText: 'Danh mục', prefixIcon: Icon(Icons.category_outlined)),
                    items: _categories
                        .map((category) => DropdownMenuItem(value: category.id, child: Text(category.name)))
                        .toList(),
                    onChanged: (value) => setState(() => _categoryId = value),
                    validator: (value) => value == null ? 'Chọn danh mục.' : null,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    initialValue: _walletId,
                    decoration: const InputDecoration(
                      labelText: 'Trừ từ ví',
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                    ),
                    items: _wallets
                        .map(
                          (wallet) => DropdownMenuItem(
                            value: wallet.id,
                            child: Text('${wallet.name} · ${_money(wallet.balance)}', overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _walletId = value),
                    validator: (value) => value == null ? 'Chọn ví.' : null,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      'Ngày chi: ${_spentAt.day.toString().padLeft(2, '0')}/${_spentAt.month.toString().padLeft(2, '0')}/${_spentAt.year}',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _merchant,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Cửa hàng / nơi chi',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _note,
                    maxLines: 3,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú',
                      alignLabelWithHint: true,
                      prefixIcon: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1,
                        child: Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Icon(Icons.notes_outlined),
                        ),
                      ),
                    ),
                    textAlign: TextAlign.start,
                    textAlignVertical: TextAlignVertical.top,
                  ),
                  const SizedBox(height: 8),
                  _buildImageCard(),
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      _saving
                          ? 'ĐANG LƯU'
                          : _isEditing
                          ? 'GỬI YÊU CẦU SỬA'
                          : 'LƯU KHOẢN CHI',
                    ),
                  ),
                  if (_isEditing && widget.expense!.status == 'rejected') ...[
                    const SizedBox(height: 10),
                    Text(
                      'Khoản chi từng bị từ chối. Lưu lại sẽ gửi yêu cầu ghi nhận mới.',
                      style: const TextStyle(color: AppColors.ink, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildImageCard() {
    final existingPath = widget.expense?.receiptImagePath ?? '';
    final showExisting = _image == null && !_removeImage && existingPath.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.paper,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('ẢNH HÓA ĐƠN', style: AppTheme.monoLabel),
          const SizedBox(height: 8),
          if (_image != null)
            FutureBuilder<Uint8List>(
              future: _image!.readAsBytes(),
              builder: (context, snapshot) => snapshot.hasData
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(snapshot.data!, height: 180, width: double.infinity, fit: BoxFit.cover),
                    )
                  : const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
            )
          else if (showExisting)
            FutureBuilder<String>(
              future: _service.imageDownloadUrl(existingPath),
              builder: (context, snapshot) => snapshot.hasData
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(snapshot.data!, height: 180, width: double.infinity, fit: BoxFit.cover),
                    )
                  : const SizedBox(height: 70, child: Center(child: Text('Ảnh hóa đơn đã lưu'))),
            )
          else
            const Text('Chưa đính kèm ảnh.', style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _chooseImage,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(_image == null && !showExisting ? 'Chọn ảnh' : 'Đổi ảnh'),
              ),
              if (_image != null || showExisting)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _image = null;
                    _removeImage = showExisting;
                  }),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Gỡ ảnh'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _money(int amount) =>
      '${amount.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} đ';

  String _formatAmount(String value) => value.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (match) => '${match[1]}.',
  );
}

class _ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');

    final formatted = digits.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]}.',
    );
    final cursorOffset = newValue.selection.extentOffset.clamp(0, newValue.text.length).toInt();
    final digitsBeforeCursor = newValue.text.substring(0, cursorOffset).replaceAll(RegExp(r'\D'), '').length;
    var cursor = 0;
    var countedDigits = 0;
    while (cursor < formatted.length && countedDigits < digitsBeforeCursor) {
      if (RegExp(r'\d').hasMatch(formatted[cursor])) countedDigits++;
      cursor++;
    }
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: cursor));
  }
}
