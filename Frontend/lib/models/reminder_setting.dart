import 'package:flutter/material.dart' show TimeOfDay;

/// Cài đặt nhắc ghi chép và các loại thông báo bị tắt.
class ReminderSetting {
  const ReminderSetting({required this.enabled, required this.remindAt, required this.disabledKinds});

  final bool enabled;
  final TimeOfDay remindAt;
  final Set<String> disabledKinds;

  String get remindAtText =>
      '${remindAt.hour.toString().padLeft(2, '0')}:${remindAt.minute.toString().padLeft(2, '0')}';

  ReminderSetting copyWith({bool? enabled, TimeOfDay? remindAt, Set<String>? disabledKinds}) {
    return ReminderSetting(
      enabled: enabled ?? this.enabled,
      remindAt: remindAt ?? this.remindAt,
      disabledKinds: disabledKinds ?? this.disabledKinds,
    );
  }

  factory ReminderSetting.fromJson(Map<String, dynamic> json) {
    final parts = (json['remind_at'] as String).split(':');
    return ReminderSetting(
      enabled: json['enabled'] as bool,
      remindAt: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      disabledKinds: (json['disabled_kinds'] as List<dynamic>).cast<String>().toSet(),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'remind_at': remindAtText,
    'disabled_kinds': disabledKinds.toList(),
  };
}
