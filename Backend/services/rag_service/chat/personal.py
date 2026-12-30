"""Các truy vấn chỉ đọc theo JWT của chính yêu cầu. Không lưu hoặc đưa dữ liệu này vào LLM."""
import re
from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation

import requests
from django.utils import timezone

from chat.responses import PERSONAL_UNAVAILABLE
from soa_common.registry_client import ServiceUnavailable, discover

ASK_PERIOD = 'Bạn muốn xem tổng chi hay khoản thu trong khoảng thời gian nào? Hãy ghi cả loại giao dịch và thời gian.'


def _get(request, service, path, **params):
    auth = request.headers['Authorization']
    reply = requests.get(
        discover(service) + path, headers={'Authorization': auth}, params=params,
        timeout=(1, 3), allow_redirects=False,
    )
    if reply.status_code != 200:
        raise ValueError('Service unavailable')
    return reply.json()


def _money(value):
    amount = Decimal(str(value))
    if not amount.is_finite() or amount != amount.to_integral_value():
        raise ValueError('Invalid VND')
    return f'{amount:,.0f} đ'.replace(',', '.')


def _period(text):
    today = timezone.localdate()
    if len(re.findall(r'\b(?:hom (?:qua|nay)|(?:tuan|thang|nam) (?:nay|truoc))\b', text)) != 1:
        return None
    if 'hom qua' in text:
        return 'day', today - timedelta(days=1), 'hôm qua'
    if 'hom nay' in text:
        return 'day', today, 'hôm nay'
    for word, period in [('tuan', 'week'), ('thang', 'month'), ('nam', 'year')]:
        if word + ' nay' in text:
            return period, today, {'week': 'tuần này', 'month': 'tháng này', 'year': 'năm nay'}[period]
    if 'thang truoc' in text:
        return 'month', today.replace(day=1) - timedelta(days=1), 'tháng trước'
    return None


def answer(query, request):
    if query.action == 'unsupported' or request is None or not request.user.is_authenticated or not request.auth:
        return PERSONAL_UNAVAILABLE
    text = query.normalized_query
    if re.search(r'\b(?:cua nguoi|cua ban|nguoi khac|user|ma nguoi dung|tai khoan khac|danh muc'
                 r'|an uong|di lai|mua sam|giai tri|tien mat|ngan hang|vi nao|tung vi|lon nhat|nhieu nhat)\b', text):
        return PERSONAL_UNAVAILABLE
    try:
        if query.action == 'balance':
            if re.search(r'\b(?:hom qua|truoc|ngay|tuan|thang|nam)\b', text):
                return PERSONAL_UNAVAILABLE
            result = _get(request, 'wallet-service', '/api/wallets/summary/')
            return f"Tổng số dư các ví đang hoạt động của bạn là {_money(result['total_balance'])}."
        selected = _period(text)
        if not selected:
            return ASK_PERIOD
        period, day, label = selected
        if query.action == 'spending':
            result = _get(request, 'report-service', '/api/summary/', period=period, date=day.isoformat())
            if result['period'] != period or not result['start_date'] <= day.isoformat() <= result['end_date']:
                return PERSONAL_UNAVAILABLE
            return f"Tổng chi đã ghi nhận {label} của bạn là {_money(result['total'])}."
        if query.action == 'income' and period in ('day', 'month', 'year'):
            rows = _get(request, 'wallet-service', '/api/incomes/')
            if not isinstance(rows, list):
                return PERSONAL_UNAVAILABLE
            length = {'day': 10, 'month': 7, 'year': 4}[period]
            total = sum(Decimal(str(row['amount'])) for row in rows if
                        timezone.localdate(datetime.fromisoformat(row['created_at'])).isoformat()[:length]
                        == day.isoformat()[:length])
            return f'Tổng khoản thu đã ghi nhận {label} của bạn là {_money(total)}.'
        if query.action == 'history' and period == 'day':
            result = _get(request, 'expense-service', '/api/expenses/', status='completed',
                          **{'from': day.isoformat(), 'to': day.isoformat()})
            rows = result['results']
            if not isinstance(rows, list) or not isinstance(result['count'], int) or result['count'] < len(rows):
                return PERSONAL_UNAVAILABLE
            if not rows and result['count'] != 0:
                return PERSONAL_UNAVAILABLE
            if not rows:
                return f'Không có khoản chi đã ghi nhận {label}.'
            details = []
            for row in rows[:5]:
                if row['spent_at'] != day.isoformat() or row['status'] != 'completed':
                    return PERSONAL_UNAVAILABLE
                details.append(f"{row['category_name']} · {_money(row['amount'])}")
            return f"Các khoản chi {label} ({len(details)}/{result['count']}) theo danh mục\n" + '\n'.join(details)
    except (requests.RequestException, ServiceUnavailable, ValueError, TypeError, KeyError, InvalidOperation, OverflowError):
        return PERSONAL_UNAVAILABLE
    return PERSONAL_UNAVAILABLE
