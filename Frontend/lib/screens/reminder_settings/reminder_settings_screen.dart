import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/reminder_setting.dart';
import '../../services/api_exception.dart';
import '../../services/notification_service.dart';
import '../../widgets/status_message.dart';

/// Cài đặt nhắc ghi chép hằng ngày và các loại thông báo muốn nhận (FR-44). Mỗi thay đổi được lưu ngay.
class ReminderSettingsScreen extends StatefulWidget {
  const ReminderSettingsScreen({super.key, this.notificationService});

  final NotificationService? notificationService;

  @override
  State<ReminderSettingsScreen> createState() => _ReminderSettingsScreenState();
}

class _ReminderSettingsScreenState extends State<ReminderSettingsScreen> {
  /// Các loại thông báo tắt được, khớp với NotificationKind của notification-service.
  static const Map<String, String> _kindLabels = {
    'budget_threshold': 'Cảnh báo ngân sách',
    'scan_completed': 'Đọc hóa đơn xong',
    'scan_failed': 'Đọc hóa đơn thất bại',
    'expense_rejected': 'Khoản chi bị từ chối',
    'wallet_negative': 'Ví bị âm',
    'wallet_transfer': 'Chuyển tiền',
  };

  late final NotificationService _service = widget.notificationService ?? NotificationService();

  ReminderSetting? _setting;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final setting = await _service.loadReminderSetting();
      if (mounted) setState(() => _setting = setting);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  /// Hiện giá trị mới ngay, lưu thất bại thì trả về giá trị cũ.
  Future<void> _save(ReminderSetting updated) async {
    final previous = _setting;
    setState(() {
      _setting = updated;
      _saving = true;
    });
    try {
      final saved = await _service.saveReminderSetting(updated);
      if (mounted) setState(() => _setting = saved);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _setting = previous);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickTime(ReminderSetting setting) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: setting.remindAt,
      helpText: 'Giờ nhắc ghi chép',
      cancelText: 'Hủy',
      confirmText: 'Chọn',
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked != null && picked != setting.remindAt && mounted) await _save(setting.copyWith(remindAt: picked));
  }

  void _toggleKind(ReminderSetting setting, String kind, bool enabled) {
    final disabledKinds = {...setting.disabledKinds};
    enabled ? disabledKinds.remove(kind) : disabledKinds.add(kind);
    _save(setting.copyWith(disabledKinds: disabledKinds));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nhắc nhở ghi chép')),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    final setting = _setting;
    if (setting != null) return _buildForm(setting);
    if (_error == null) return const Center(child: CircularProgressIndicator());
    return Center(
      child: StatusMessage(
        icon: Icons.cloud_off_outlined,
        title: 'Không tải được cài đặt',
        message: _error,
        actionLabel: 'Thử lại',
        onAction: _retry,
      ),
    );
  }

  Widget _buildForm(ReminderSetting setting) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        _buildCard('NHẮC HẰNG NGÀY', [
          SwitchListTile(
            title: const Text('Nhắc khi chưa ghi khoản chi'),
            subtitle: const Text('Mỗi ngày tối đa một lần, chỉ khi hôm đó chưa có khoản chi nào.'),
            value: setting.enabled,
            onChanged: _saving ? null : (value) => _save(setting.copyWith(enabled: value)),
          ),
          ListTile(
            title: const Text('Giờ nhắc'),
            trailing: Text(
              setting.remindAtText,
              style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            enabled: setting.enabled && !_saving,
            onTap: () => _pickTime(setting),
          ),
        ]),
        const SizedBox(height: 18),
        _buildCard('LOẠI THÔNG BÁO MUỐN NHẬN', [
          for (final MapEntry(key: kind, value: label) in _kindLabels.entries)
            SwitchListTile(
              title: Text(label),
              value: !setting.disabledKinds.contains(kind),
              onChanged: _saving ? null : (value) => _toggleKind(setting, kind, value),
            ),
        ]),
      ],
    );
  }

  Widget _buildCard(String title, List<Widget> children) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppColors.chip,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(title, style: AppTheme.monoLabel),
          ),
          ...children,
        ],
      ),
    );
  }
}
