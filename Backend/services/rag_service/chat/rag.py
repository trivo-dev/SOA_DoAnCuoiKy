"""Giao diện chung cho API chat và kiểm thử retrieval độc lập."""
import hashlib
import json
import logging
import time
import uuid

from django.conf import settings
from django.core.cache import cache
from django.db.models import Count, Max

from chat import evidence, gemini, personal, prompts, retrieval
from chat.answer_text import clean_answer
from chat.models import DocumentChunk
from chat.prompts import NO_INFORMATION, SYSTEM_PROMPT
from chat.responses import LOCAL, NO_INFORMATION_ANSWER, PERSONAL_UNAVAILABLE, UNAVAILABLE, excerpt, response
from chat.routing import Intent, route
from soa_common.messaging.context import request_id_var

logger = logging.getLogger(__name__)
GAP = 'Snapie chưa có dữ liệu thị trường theo thời gian thực để trả lời chính xác câu này.'


def search(question):
    """Chỉ tìm kiếm, không phân loại intent, không sinh câu trả lời."""
    query = route(question, enabled=False)
    hits = retrieval.retrieve(query, {}, time.monotonic() + settings.RAG_TIMEOUT_SECONDS)
    return [hit.chunk for hit in hits[:settings.RAG_TOP_K]]


def _cache_key(question):
    version = DocumentChunk.objects.aggregate(last=Max('updated_at'), total=Count('id'))
    normalized = ' '.join(question.lower().split())
    config = (settings.LLM_MODEL, settings.EMBEDDING_MODEL, settings.RAG_PIPELINE_MODE,
              settings.RAG_RETRIEVAL_MODE, settings.RAG_ENABLE_SEMANTIC, settings.RAG_ENABLE_HYBRID,
              settings.RAG_ENABLE_ROUTER, settings.RAG_TOP_K, settings.RAG_CANDIDATES,
              settings.RAG_LOCAL_MIN_SCORE, settings.RAG_MIN_SCORE, settings.RAG_RRF_K)
    raw = f"{config}|{version['last']}|{version['total']}|{normalized}"
    return f'chat-answer:v2:{hashlib.sha256(raw.encode()).hexdigest()}'


def _fallback(trace, reason, message):
    trace.update(fallback_used=True, fallback_reason=reason)
    return response(message)


def _generate(query, chunks, trace, deadline):
    start = time.monotonic()
    prompt = prompts.build(query.original_query, chunks)
    if not prompt:
        trace['answerability_status'] = 'INSUFFICIENT_CONTEXT'
        return _fallback(trace, 'insufficient_context', NO_INFORMATION_ANSWER)

    def generate(timeout):
        trace['generation_called'] = True
        trace['generation_calls'] += 1
        return gemini.generate(SYSTEM_PROMPT, prompt, timeout=timeout)

    try:
        generated = gemini.retry(generate, deadline, gemini.GENERATE_TIMEOUT_SECONDS, settings.RAG_MAX_RETRIES)
        text = clean_answer(generated)
        if not text or NO_INFORMATION in text:
            trace['answerability_status'] = 'INSUFFICIENT_CONTEXT'
            return _fallback(trace, 'insufficient_context', NO_INFORMATION_ANSWER)
        return response(text, chunks)
    finally:
        trace['generation_latency_ms'] = retrieval.elapsed(start)


def _knowledge(query, trace, deadline, classic, use_cache):
    trace['selected_route'] = 'knowledge'
    if not classic and evidence.needs_external_data(query.normalized_query):
        trace['answerability_status'] = 'INSUFFICIENT_CONTEXT'
        return _fallback(trace, 'external_data_required', GAP)

    key = _cache_key(query.original_query) if use_cache and settings.GEMINI_API_KEY else None
    cached = cache.get(key) if key else None
    if cached:
        trace.update(selected_route='cache', answerability_status='ANSWERABLE')
        return cached

    hits = retrieval.retrieve(query, trace, deadline, classic=classic)
    if classic:
        chunks = [hit.chunk for hit in hits[:settings.RAG_TOP_K]]
        status = 'ANSWERABLE' if chunks else 'NO_RELEVANT_DOCUMENT'
    else:
        status, chunks = evidence.assess(query, hits)
    trace.update(answerability_status=status, context_chunk_count=len(chunks))
    if not chunks:
        if trace['fallback_reason'] == 'semantic_unavailable':
            return response(UNAVAILABLE)
        if not settings.GEMINI_API_KEY and not DocumentChunk.objects.exists():
            return _fallback(trace, 'missing_key', '[Dữ liệu mẫu] ' + UNAVAILABLE)
        return _fallback(trace, status.lower(), NO_INFORMATION_ANSWER)

    if settings.GEMINI_API_KEY:
        try:
            result = _generate(query, chunks, trace, deadline)
        except gemini.GeminiError:
            trace.update(fallback_used=True, fallback_reason='generation_unavailable')
            if settings.RAG_ENABLE_FALLBACK and evidence.can_quote(query, chunks[0]):
                return excerpt(chunks[0])
            # Giữ 502/503 hiện có khi không có trích đoạn đáng tin cậy.
            raise
        if key and not trace['fallback_used']:
            cache.set(key, result, settings.ANSWER_CACHE_SECONDS)
        return result

    trace.update(fallback_used=True, fallback_reason='missing_key')
    if settings.RAG_ENABLE_FALLBACK and evidence.can_quote(query, chunks[0]):
        return excerpt(chunks[0], missing_key=True)
    return response(UNAVAILABLE)


def _dispatch(question, request, trace, deadline, use_cache):
    classic = settings.RAG_PIPELINE_MODE == 'classic'
    routing = settings.RAG_ENABLE_ROUTER and not classic
    query = route(question)
    # Tách dữ liệu tài khoản ngay cả khi tắt router hoặc quay về classic.
    if query.intent == Intent.PERSONAL_FINANCE_QUERY:
        trace.update(detected_intent=query.intent.value, selected_route='personal')
        answer = personal.answer(query, request)
        if answer == PERSONAL_UNAVAILABLE:
            return _fallback(trace, 'personal_unavailable', answer)
        if answer == personal.ASK_PERIOD:
            trace['answerability_status'] = 'NEED_CLARIFICATION'
        else:
            trace['answerability_status'] = 'ANSWERABLE'
        return response(answer)
    if not routing:
        query = route(question, enabled=False)
    trace['detected_intent'] = query.intent.value
    trace['selected_route'] = query.intent.value.lower()
    if query.intent == Intent.SMALL_TALK:
        return response(LOCAL[query.action])
    if query.intent == Intent.GREETING:
        return response(LOCAL[query.intent])
    if query.intent in (Intent.AMBIGUOUS_QUERY, Intent.OUT_OF_DOMAIN):
        if query.intent == Intent.AMBIGUOUS_QUERY:
            trace['answerability_status'] = 'NEED_CLARIFICATION'
        return _fallback(trace, trace['selected_route'], LOCAL[query.intent])
    if evidence.SENSITIVE.search(query.normalized_query):
        trace['answerability_status'] = 'INSUFFICIENT_CONTEXT'
        return _fallback(trace, 'protected_input', NO_INFORMATION_ANSWER)
    return _knowledge(query, trace, deadline, classic, use_cache)


def answer_question(question, request=None, *, trace=None, use_cache=True):
    """Chỉ ghi chỉ số nội bộ. API trả về answer và sources."""
    start = time.monotonic()
    metrics = dict(
        request_id=request_id_var.get() or uuid.uuid4().hex, pipeline=settings.RAG_PIPELINE_MODE,
        detected_intent='UNKNOWN', selected_route='none', retrieval_mode='none',
        lexical_latency_ms=0, semantic_latency_ms=0, retrieval_latency_ms=0, generation_latency_ms=0,
        retrieved_chunk_count=0, context_chunk_count=0, answerability_status='NOT_APPLICABLE',
        fallback_used=False, fallback_reason=None, generation_called=False, embedding_called=False,
        generation_calls=0, embedding_calls=0,
    )
    try:
        return _dispatch(question, request, metrics, start + settings.RAG_TIMEOUT_SECONDS, use_cache)
    finally:
        metrics['total_latency_ms'] = retrieval.elapsed(start)
        logger.info('%s', json.dumps(metrics))
        if trace is not None:
            trace.update(metrics)
