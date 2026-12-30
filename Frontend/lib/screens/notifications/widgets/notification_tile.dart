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
    final budgetAlert = notification.kind == 'budget_threshold';
    return Material(
      color: budgetAlert
          ? const Color(0xFFFFF5F1)
          : unread
          ? Colors.white
          : AppColors.paper,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: budgetAlert ? const Color(0xFFE7A092) : AppColors.cardBorder,
          width: budgetAlert ? 1.2 : 1,
        ),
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
              if (budgetAlert)
                Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFE5DC),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.account_balance_wallet_outlined, size: 22, color: AppColors.ink),
                )
              else
                Icon(_icon, size: 22, color: unread ? AppColors.ink : AppColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(child: _buildText(unread, budgetAlert)),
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

  Widget _buildText(bool unread, bool budgetAlert) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (budgetAlert) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFFFE5DC),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'CẢNH BÁO NGÂN SÁCH',
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 7),
        ],
        Text(
          notification.title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: budgetAlert || unread ? FontWeight.w700 : FontWeight.w500,
            color: budgetAlert ? AppColors.ink : AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(notification.body, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
        if (budgetAlert) ...[
          const SizedBox(height: 8),
          const Row(
            children: [
              Text(
                'Chạm để xem hạn mức',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
              SizedBox(width: 3),
              Icon(Icons.arrow_forward, size: 13, color: AppColors.ink),
            ],
          ),
        ],
        const SizedBox(height: 6),
        Text(timeAgoText(notification.createdAt), style: AppTheme.monoLabel),
      ],
    );
  }
}
