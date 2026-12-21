"""Extract only the payable total from Vietnamese and English receipts."""

import re
import unicodedata


MONEY_RE = re.compile(
    r'(?<!\d)(\d{1,3}(?:[.,]\d{3})+|\d{1,3}(?:\s\d{3})+|\d{4,12})'
    r'(?:\s*(vnd|vnđ|dong|đ))?(?!\d)',
    re.IGNORECASE,
)
STRONG_LABELS = (
    (5, re.compile(r'\b(?:tong\s*thanh\s*toan|con\s*phai\s*thu|so\s*tien\s*(?:phai\s*tra|thanh\s*toan)|amount\s*due|total\s*due|total\s*payment)\b')),
    (4, re.compile(r'\b(?:tong\s*(?:cong|tien)|grand\s*total|total(?:\s*amount)?)\b')),
    (3, re.compile(r'\b(?:da\s*thanh\s*toan|thanh\s*toan|phai\s*(?:tra|thu)|khach\s*(?:can\s*)?tra|payment)\b')),
)
MAX_TOTAL_VND = 100_000_000


def _fold(text):
    normalized = unicodedata.normalize('NFKD', text)
    return ''.join(char for char in normalized if not unicodedata.combining(char)).lower()


def _coerce_lines(lines):
    result = []
    for line in lines:
        if isinstance(line, dict):
            text = str(line.get('text', '')).strip()
            score = line.get('score', 0.5)
        elif isinstance(line, (tuple, list)) and line:
            text = str(line[0]).strip()
            score = line[1] if len(line) > 1 else 0.5
        else:
            text = str(line).strip()
            score = 0.5
        if not text:
            continue
        try:
            score = max(0.0, min(1.0, float(score)))
        except (TypeError, ValueError):
            score = 0.5
        result.append((text, _fold(text), score))
    return result


def _amount(token):
    token = re.sub(r'\s+', '', token.lower())
    for suffix in ('vnd', 'vnđ', 'dong', 'đ'):
        if token.endswith(suffix):
            token = token[:-len(suffix)]
            break
    separators = [index for index, char in enumerate(token) if char in '.,']
    digits = re.sub(r'\D', '', token)
    if not digits:
        return None

    if separators:
        decimal_digits = len(token) - separators[-1] - 1
        # VND has no fractional unit; tolerate OCR/foreign-style .00 after a thousands group.
        if decimal_digits in (1, 2) and len(separators) == 1:
            return None
        if decimal_digits in (1, 2) and len(separators) > 1:
            integer_part = re.sub(r'\D', '', token[:separators[-1]])
            value = int(integer_part or '0')
        else:
            value = int(digits)
    else:
        value = int(digits)
    return value if 0 < value <= MAX_TOTAL_VND else None


def _line_amounts(text):
    # Read numbers from right to left: total rows can include item counts before the amount.
    result = []
    for match in MONEY_RE.finditer(text):
        value = _amount(match.group(0))
        if value is not None and value >= 1000:
            result.append(value)
    return result


def _label_priority(text):
    for priority, pattern in STRONG_LABELS:
        if pattern.search(text):
            return priority
    return 0


def parse_receipt_text(lines):
    """Return an integer VND total, confidence, and whether the user should review it."""
    normalized = _coerce_lines(lines)
    strong_candidates = []

    for index, (_text, folded, score) in enumerate(normalized):
        priority = _label_priority(folded)
        if not priority:
            continue
        current_amounts = _line_amounts(folded)
        candidate_score = score
        if not current_amounts and index + 1 < len(normalized):
            _next_text, next_folded, candidate_score = normalized[index + 1]
            current_amounts = _line_amounts(next_folded)
        if not current_amounts:
            continue
        candidate = (priority, candidate_score, current_amounts[-1])
        strong_candidates.append(candidate)

    if strong_candidates:
        priority, score, total = max(strong_candidates, key=lambda item: (item[0], item[1], item[2]))
        confidence = round(min(0.99, score + (0.12 if priority > 1 else 0.0)), 3)
    else:
        total = None
        confidence = 0.0

    needs_review = ['total_amount'] if total is None or confidence < 0.65 else []
    return {
        'total_amount': total,
        'confidence': {'total_amount': confidence},
        'needs_review': needs_review,
    }
