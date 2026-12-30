"""Gọi Gemini API qua REST, không cần cài thêm thư viện."""

import math
import random
import time
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime

import requests
from django.conf import settings
from urllib3.util import Timeout

BASE_URL = 'https://generativelanguage.googleapis.com/v1beta/models'
# Tổng hai lần gọi phải ngắn hơn timeout 20 giây của gateway
EMBED_TIMEOUT_SECONDS = 5
GENERATE_TIMEOUT_SECONDS = 12


class GeminiError(Exception):
    """Không lấy được kết quả từ Gemini."""


class GeminiBusy(GeminiError):
    """Hết hạn mức hoặc Gemini đang quá tải, thử lại sau sẽ được."""

    def __init__(self, message, retry_after=None):
        super().__init__(message)
        self.retry_after = retry_after


def _delay(value):
    if not isinstance(value, str):
        return None
    try:
        return max(0, int(value))
    except ValueError:
        try:
            return max(0, (parsedate_to_datetime(value) - datetime.now(timezone.utc)).total_seconds())
        except (ValueError, TypeError, OverflowError):
            return None


def retry(operation, deadline, timeout, retries):
    """Chia ngân sách thời gian còn lại giữa các lần thử."""
    for attempt in range(retries + 1):
        remaining = deadline - time.monotonic()
        if remaining <= 0.1:
            raise GeminiBusy('Deadline')
        try:
            return operation(min(timeout, remaining))
        except GeminiBusy as error:
            delay = max(error.retry_after or 0, 0.25 * 2**attempt + random.uniform(0, 0.2))
            if attempt == retries or time.monotonic() + delay + 0.1 >= deadline:
                raise
            time.sleep(delay)


def _post(model, method, payload, timeout):
    if not settings.GEMINI_API_KEY:
        raise GeminiError('Missing key')
    try:
        response = requests.post(
            f'{BASE_URL}/{model}:{method}',
            json=payload,
            # Khóa đặt trong header, không đặt trong URL để không lọt vào log
            headers={'x-goog-api-key': settings.GEMINI_API_KEY},
            timeout=Timeout(total=timeout, connect=min(3, timeout)), allow_redirects=False,
        )
    except requests.RequestException as error:
        raise GeminiBusy(f'Không kết nối được Gemini: {type(error).__name__}') from error
    if response.status_code in (408, 429, 500, 502, 503, 504):
        raise GeminiBusy(f'Gemini trả về {response.status_code}', _delay(response.headers.get('Retry-After')))
    if response.status_code != 200:
        raise GeminiError(f'Gemini trả về {response.status_code}')
    try:
        data = response.json()
        if not isinstance(data, dict):
            raise ValueError
        return data
    except ValueError as error:
        raise GeminiError('Gemini trả về dữ liệu không phải JSON') from error


def embed(text, *, is_query, timeout=EMBED_TIMEOUT_SECONDS):
    body = _post(
        settings.EMBEDDING_MODEL,
        'embedContent',
        {
            'content': {'parts': [{'text': text}]},
            'taskType': 'RETRIEVAL_QUERY' if is_query else 'RETRIEVAL_DOCUMENT',
        },
        timeout,
    )
    embedding = body.get('embedding')
    values = embedding.get('values') if isinstance(embedding, dict) else None
    if not isinstance(values, list) or not any(values) or not all(
        type(x) in (int, float) and math.isfinite(x) for x in values
    ):
        raise GeminiError('Gemini không trả về vector')
    return values


def generate(system_prompt, user_prompt, *, timeout=GENERATE_TIMEOUT_SECONDS):
    body = _post(
        settings.LLM_MODEL,
        'generateContent',
        {
            'systemInstruction': {'parts': [{'text': system_prompt}]},
            'contents': [{'role': 'user', 'parts': [{'text': user_prompt}]}],
            'generationConfig': {'maxOutputTokens': 2048},
        },
        timeout,
    )
    candidates = body.get('candidates') or []
    try:
        parts = candidates[0]['content']['parts']
        text = ''.join(part.get('text', '') for part in parts if not part.get('thought')).strip()
    except (KeyError, IndexError, AttributeError, TypeError) as error:
        raise GeminiError('Invalid response') from error
    if not text:
        raise GeminiError('Gemini không trả về nội dung')
    return text
