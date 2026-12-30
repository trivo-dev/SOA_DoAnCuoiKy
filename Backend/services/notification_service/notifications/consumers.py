"""Đổi sự kiện của các service khác thành thông báo cho người dùng (FR-43)."""

from datetime import datetime

from django.utils import timezone

from notifications.inbox import format_vnd, notify
from notifications.models import Device, LastExpenseDay, Notification, NotificationKind, ReminderSetting, SentMarker
from soa_common.messaging import EventConsumer


def local_day(value):
    """Ngày theo giờ Việt Nam của chuỗi ISO 8601 (chỉ có ngày, hoặc ngày giờ có/không có múi giờ)."""
    moment = datetime.fromisoformat(value)
    return timezone.localtime(moment).date() if timezone.is_aware(moment) else moment.date()


class NotificationConsumer(EventConsumer):
    handlers = {
        'budget.threshold_reached': 'on_budget_threshold_reached',
        'scan.completed': 'on_scan_completed',
        'scan.failed': 'on_scan_failed',
        'expense.rejected': 'on_expense_rejected',
        'expense.created': 'on_expense_created',
        'wallet.balance_negative': 'on_wallet_balance_negative',
        'wallet.transfer_completed': 'on_wallet_transfer_completed',
        'user.deleted': 'on_user_deleted',
    }

    def on_budget_threshold_reached(self, event):
        data = event['data']
        threshold = int(data['threshold'])
        budget_name = f"Ngân sách {data['category_name']}" if data.get('category_name') else 'Ngân sách tháng'
        notify(
            event['user_id'],
            NotificationKind.BUDGET_THRESHOLD,
            f"{data['budget_id']}:{data['month']}:{threshold}:{event['event_id']}",
            title=f'{budget_name} đã vượt hạn mức' if threshold >= 100 else f'{budget_name} đã dùng {threshold}%',
            body=f"Bạn đã chi {format_vnd(data['spent'])} trên hạn mức {format_vnd(data['limit'])}.",
            data={'screen': 'budget', 'budget_id': data['budget_id'], 'month': data['month']},
        )

    def on_scan_completed(self, event):
        data = event['data']
        details = []
        if data.get('merchant'):
            details.append(data['merchant'])
        if data.get('total_amount') is not None:
            details.append(format_vnd(data['total_amount']))
        summary = f"{' · '.join(details)}. " if details else ''
        notify(
            event['user_id'],
            NotificationKind.SCAN_COMPLETED,
            str(data['scan_id']),
            title='Đã đọc xong hóa đơn',
            body=f'{summary}Chạm để kiểm tra và lưu khoản chi.',
            data={'screen': 'scan', 'scan_id': data['scan_id']},
        )

    def on_scan_failed(self, event):
        data = event['data']
        notify(
            event['user_id'],
            NotificationKind.SCAN_FAILED,
            str(data['scan_id']),
            title='Không đọc được hóa đơn',
            body=data.get('reason') or 'Ảnh chưa rõ. Hãy chụp lại hoặc nhập tay khoản chi.',
            data={'screen': 'scan', 'scan_id': data['scan_id']},
        )

    def on_expense_rejected(self, event):
        data = event['data']
        amount = f" {format_vnd(data['amount'])}" if data.get('amount') is not None else ''
        notify(
            event['user_id'],
            NotificationKind.EXPENSE_REJECTED,
            str(data['expense_id']),
            title='Khoản chi không được ghi nhận',
            body=f"Khoản chi{amount} bị từ chối: {data.get('reason') or 'ví không hợp lệ.'}",
            data={'screen': 'expense', 'expense_id': data['expense_id']},
        )

    def on_wallet_balance_negative(self, event):
        data = event['data']
        wallet_name = f"Ví {data['wallet_name']}" if data.get('wallet_name') else 'Ví của bạn'
        notify(
            event['user_id'],
            NotificationKind.WALLET_NEGATIVE,
            # Mỗi ví báo tối đa một lần một ngày, không báo lại theo từng khoản chi trong lúc ví đang âm
            f"{data['wallet_id']}:{local_day(event['occurred_at'])}",
            title=f'{wallet_name} đang bị âm',
            body=f"Số dư hiện tại là {format_vnd(data['balance'])}. Hãy nạp thêm hoặc kiểm tra lại các khoản chi.",
            data={'screen': 'wallet', 'wallet_id': data['wallet_id']},
        )

    def on_wallet_transfer_completed(self, event):
        data = event['data']
        transfer_id = str(data['transfer_id'])
        sender_id = int(data['sender_user_id'])
        recipient_id = int(data['recipient_user_id'])
        sender_name = data.get('sender_name') or f'Người dùng {sender_id}'
        recipient_name = data.get('recipient_name') or f'Người dùng {recipient_id}'
        amount = format_vnd(data['amount'])
        source_wallet = data.get('source_wallet_name') or 'ví của bạn'
        destination_wallet = data.get('destination_wallet_name') or 'ví nhận'
        provider = data.get('destination_provider')
        destination = f'{destination_wallet} ({provider})' if provider else destination_wallet
        note = data.get('note', '').strip()
        note_text = f' Kèm lời nhắn: "{note}".' if note else ''

        notify(
            sender_id,
            NotificationKind.WALLET_TRANSFER,
            f'{transfer_id}:sent',
            title='Chuyển tiền thành công',
            body=f'Bạn đã chuyển {amount} từ ví {source_wallet} đến {recipient_name} ({destination}).{note_text}',
            data={'screen': 'wallet', 'transfer_id': transfer_id, 'transfer_side': 'sent'},
        )
        notify(
            recipient_id,
            NotificationKind.WALLET_TRANSFER,
            f'{transfer_id}:received',
            title=f'Nhận tiền chuyển khoản từ {sender_name}',
            body=f'Số tiền {amount} đã vào ví {destination}.{note_text}',
            data={'screen': 'wallet', 'transfer_id': transfer_id, 'transfer_side': 'received'},
        )

    def on_expense_created(self, event):
        """Chỉ ghi nhận ngày có khoản chi, phục vụ nhắc ghi chép (BR-10). Không tạo thông báo."""
        day = local_day(event['data'].get('spent_at') or event['occurred_at'])
        if day > timezone.localdate():
            return  # khoản chi ghi trước cho tương lai không chứng tỏ hôm nay đã ghi chép
        last, created = LastExpenseDay.objects.select_for_update().get_or_create(
            user_id=event['user_id'], defaults={'day': day}
        )
        if not created and day > last.day:
            last.day = day
            last.save(update_fields=['day'])

    def on_user_deleted(self, event):
        for model in (Device, Notification, ReminderSetting, SentMarker, LastExpenseDay):
            model.objects.filter(user_id=event['user_id']).delete()
