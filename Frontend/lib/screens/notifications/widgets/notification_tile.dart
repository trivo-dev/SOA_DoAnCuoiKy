import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_text.dart';
import '../../../models/app_notification.dart';

/// Một dòng trong hộp thư. Thông báo chưa đọc có nền trắng, tiêu đề đậm và chấm đỏ.
class NotificationTile extends StatelessWidget {
  const NotificationTile({super.key, required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  IconData get _icon => switch (notification.kind) {
    'budget_threshold' => Icons.pie_chart_outline,
    'scan_completed' => Icons.receipt_long_outlined,
    'scan_failed' => Icons.broken_image_outlined,
    'expense_rejected' => Icons.money_off_outlined,
    'wallet_negative' => Icons.account_balance_wallet_outlined,
    'wallet_transfer' => Icons.swap_horiz,
    'reminder' => Icons.edit_note_outlined,
    _ => Icons.notifications_none,
  };

  @override
  Widget build(BuildContext context) {
    final unread = !notification.isRead;
    return Material(
      color: unread ? Colors.white : AppColors.paper,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_icon, size: 22, color: unread ? AppColors.ink : AppColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(child: _buildText(unread)),
              if (unread)
                Semantics(
                  label: 'Chưa đọc',
                  child: Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(left: 8, top: 6),
                    decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildText(bool unread) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          notification.title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(notification.body, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Text(timeAgoText(notification.createdAt), style: AppTheme.monoLabel),
      ],
    );
  }
}
