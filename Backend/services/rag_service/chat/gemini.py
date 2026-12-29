"""Gọi Gemini API qua REST, không cần cài thêm thư viện."""

import logging

import requests
from django.conf import settings

logger = logging.getLogger(__name__)

BASE_URL = 'https://generativelanguage.googleapis.com/v1beta/models'
# Tổng hai lần gọi phải ngắn hơn timeout 20 giây của gateway
EMBED_TIMEOUT_SECONDS = 5
GENERATE_TIMEOUT_SECONDS = 12


class GeminiError(Exception):
    """Không lấy được kết quả từ Gemini."""


class GeminiBusy(GeminiError):
    """Hết hạn mức hoặc Gemini đang quá tải, thử lại sau sẽ được."""


def _post(model, method, payload, timeout):
    try:
        response = requests.post(
            f'{BASE_URL}/{model}:{method}',
            json=payload,
            # Khóa đặt trong header, không đặt trong URL để không lọt vào log
            headers={'x-goog-api-key': settings.GEMINI_API_KEY},
            timeout=timeout,
        )
    except requests.RequestException as error:
        raise GeminiBusy(f'Không kết nối được Gemini: {type(error).__name__}') from error
    if response.status_code == 429 or response.status_code >= 500:
        raise GeminiBusy(f'Gemini trả về {response.status_code}')
    if response.status_code != 200:
        raise GeminiError(f'Gemini trả về {response.status_code}: {response.text[:300]}')
    try:
        return response.json()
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
    values = (body.get('embedding') or {}).get('values')
    if not values:
        raise GeminiError('Gemini không trả về vector')
    return values


def generate(system_prompt, user_prompt):
    body = _post(
        settings.LLM_MODEL,
        'generateContent',
        {
            'systemInstruction': {'parts': [{'text': system_prompt}]},
            'contents': [{'role': 'user', 'parts': [{'text': user_prompt}]}],
            'generationConfig': {'maxOutputTokens': 2048},
        },
        GENERATE_TIMEOUT_SECONDS,
    )
    candidates = body.get('candidates') or []
    parts = ((candidates[0].get('content') or {}).get('parts') or []) if candidates else []
    text = ''.join(part.get('text', '') for part in parts if not part.get('thought')).strip()
    if not text:
        raise GeminiError('Gemini không trả về nội dung')
    return text
