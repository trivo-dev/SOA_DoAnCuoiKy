"""Pure text parser for Vietnamese purchase receipts."""

import re
from datetime import date

TOTAL_LABEL = re.compile(
    r'\b(?:tong\s*(?:cong|tien)?|thanh\s*tien|da\s*thanh\s*toan|phai\s*tra|khach\s*tra|'
    r'total(?:\s*amount)?|grand\s*total|amount\s*due|amount\s*paid|payment)\b',
    re.IGNORECASE,
)
IDENTIFIER_LABEL = re.compile(r'\b(?:ticket|barcode|pos|mst|hotline|phone|tel|member|loyalty)\b', re.IGNORECASE)
DATE_RE = re.compile(r'(?<!\d)(\d{1,4})[./-](\d{1,2})[./-](\d{2,4})(?!\d)')
MONEY_RE = re.compile(r'(?<!\d)(\d[\d.,\s]{1,18}\d|\d{1,3})(?:\s*(k|nghin|ngan|trieu))?(?!\w)', re.IGNORECASE)


def _fold(value):
    import unicodedata

    normalized = unicodedata.normalize('NFKD', value)
    return ''.join(char for char in normalized if not unicodedata.combining(char))


def _coerce_lines(lines):
    normalized = []
    for item in lines:
        if isinstance(item, dict):
            text = str(item.get('text', '')).strip()
            score = item.get('score', 0.5)
        elif isinstance(item, (tuple, list)) and item:
            text = str(item[0]).strip()
            score = item[1] if len(item) > 1 else 0.5
        else:
            text = str(item).strip()
            score = 0.5
        if not text:
            continue
        try:
            confidence = max(0.0, min(1.0, float(score)))
        except (TypeError, ValueError):
            confidence = 0.5
        normalized.append((text, confidence))
    return normalized


def _amount_from_token(token):
    token = re.sub(r'\s+', '', token).replace(' ', '')
    multiplier = 1
    lowered = token.lower()
    for suffix, factor in (('nghin', 1000), ('ngan', 1000), ('trieu', 1000000), ('k', 1000)):
        if lowered.endswith(suffix):
            token = token[:-len(suffix)]
            multiplier = factor
            break

    if not token or not any(char.isdigit() for char in token):
        return None
    separators = [index for index, char in enumerate(token) if char in '.,']
    digits = re.sub(r'\D', '', token)
    if not digits:
        return None
    if separators:
        tail = len(token) - separators[-1] - 1
        # Vietnamese receipts normally use dot/comma as thousands separators.
        if tail == 3 or len(separators) > 1:
            amount = int(digits)
        elif tail in (1, 2):
            left = re.sub(r'\D', '', token[:separators[-1]])
            right = re.sub(r'\D', '', token[separators[-1] + 1:])
            amount = int(left or '0') * (10 ** len(right)) + int(right or '0')
        else:
            amount = int(digits)
    else:
        amount = int(digits)
    amount *= multiplier
    # Large digit-only values are usually ticket numbers or barcode fragments on receipts.
    return amount if 0 < amount <= 100_000_000 else None


def _parse_date(text):
    match = DATE_RE.search(text)
    if not match:
        return None
    first, second, third = (int(part) for part in match.groups())
    try:
        if first >= 1900:
            return date(first, second, third)
        year = third + (2000 if third < 100 else 0)
        return date(year, second, first)
    except ValueError:
        return None


def parse_receipt_text(lines):
    """Return extracted fields and confidence scores from OCR text and line scores."""
    normalized = _coerce_lines(lines)
    amount_candidates = []
    total_label_indexes = []
    dates = []
    for index, (text, score) in enumerate(normalized):
        folded = _fold(text).lower()
        is_total = bool(TOTAL_LABEL.search(folded))
        if is_total:
            total_label_indexes.append(index)
        parsed_date = _parse_date(folded)
        amount_text = DATE_RE.sub(' ', folded)
        previous_text = _fold(normalized[index - 1][0]).lower() if index > 0 else ''
        next_text = _fold(normalized[index + 1][0]).lower() if index + 1 < len(normalized) else ''
        if IDENTIFIER_LABEL.search(f'{previous_text} {folded} {next_text}'):
            if parsed_date:
                dates.append((parsed_date, score, index))
            continue
        for match in MONEY_RE.finditer(amount_text):
            amount = _amount_from_token(match.group(0))
            if amount is not None and amount >= 1000:
                nearby_label = next(
                    (label_index for label_index in total_label_indexes if 0 <= index - label_index <= 2),
                    None,
                )
                amount_candidates.append((amount, score, is_total or nearby_label is not None, nearby_label, index))
        if parsed_date:
            dates.append((parsed_date, score, index))

    total_amount = None
    amount_confidence = 0.0
    if amount_candidates:
        # Labels and adjacent total values outrank unrelated large identifiers and line items.
        frequencies = {candidate[0]: sum(other[0] == candidate[0] for other in amount_candidates) for candidate in amount_candidates}
        amount, score, labeled, nearby_label, _ = max(
            amount_candidates,
            key=lambda candidate: (
                candidate[2],
                -(candidate[3] is not None and candidate[4] - candidate[3] or 0),
                candidate[1] + (0.12 if candidate[2] else 0),
                frequencies[candidate[0]],
                candidate[0],
            ),
        )
        total_amount = amount
        amount_confidence = min(0.99, score + (0.12 if labeled else -0.12) + (0.04 if frequencies[amount] > 1 else 0))

    spent_at = dates[0][0] if dates else None
    date_confidence = dates[0][1] if dates else 0.0

    ignored = re.compile(
        r'^(?:hoa\s*don|receipt|invoice|ma\s*so|mst|tax|tel|phone|date|ngay|www\.|https?://)',
        re.IGNORECASE,
    )
    merchant = ''
    merchant_confidence = 0.0
    for text, score in normalized[:10]:
        folded = _fold(text).strip()
        if len(folded) < 3 or ignored.search(folded):
            continue
        if re.fullmatch(r'[\d\s.,:/-]+', folded):
            continue
        merchant = text[:160]
        merchant_confidence = score
        break

    confidence = {
        'total_amount': round(max(0.0, amount_confidence), 3),
        'spent_at': round(max(0.0, date_confidence), 3),
        'merchant': round(max(0.0, merchant_confidence), 3),
    }
    needs_review = []
    if total_amount is None or confidence['total_amount'] < 0.72:
        needs_review.append('total_amount')
    if spent_at is None or confidence['spent_at'] < 0.65:
        needs_review.append('spent_at')
    if not merchant or confidence['merchant'] < 0.65:
        needs_review.append('merchant')

    return {
        'merchant': merchant,
        'total_amount': total_amount,
        'spent_at': spent_at.isoformat() if spent_at else None,
        'confidence': confidence,
        'needs_review': needs_review,
        'raw_text': [text for text, _ in normalized],
    }
