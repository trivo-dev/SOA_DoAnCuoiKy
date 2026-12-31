"""Đọc được cả chỉ mục cũ và cặp chỉ mục lexical/semantic trong cùng JSONField."""
import math
import time
from dataclasses import dataclass

from django.conf import settings

from chat import gemini, lexical
from chat.models import DocumentChunk

SEMANTIC_VERSION = 1


def semantic_values(chunk):
    if chunk.embedding_model == settings.EMBEDDING_MODEL and isinstance(chunk.embedding, list):
        values = chunk.embedding  # định dạng cũ, đã biết model
    else:
        record = chunk.embedding.get('semantic') if isinstance(chunk.embedding, dict) else None
        if not isinstance(record, dict) or record.get('version') != SEMANTIC_VERSION:
            return None
        values = record.get('values')
        if (record.get('model') != settings.EMBEDDING_MODEL or record.get('hash') != chunk.content_hash
                or not isinstance(values, list) or record.get('dimension') != len(values)):
            return None
    if values and all(type(x) in (int, float) and math.isfinite(x) for x in values) and any(values):
        return values
    return None


def combine(chunk, terms, values):
    return {'lexical': terms, 'semantic': {
        'version': SEMANTIC_VERSION, 'model': settings.EMBEDDING_MODEL,
        'dimension': len(values), 'hash': chunk.content_hash, 'values': values,
    }}


def cosine(left, right):
    if len(left) != len(right):
        return 0.0
    norm = math.sqrt(sum(a * a for a in left)) * math.sqrt(sum(b * b for b in right))
    return sum(a * b for a, b in zip(left, right)) / norm if norm else 0.0


def fuse(semantic, lexical_hits, limit):
    """RRF theo thứ hạng, mỗi khóa chính chỉ có một phiếu trong từng danh sách."""
    scores, chunks = {}, {}
    for ranking in (semantic, lexical_hits):
        seen = set()
        for chunk in ranking:
            if chunk.pk in seen:
                continue
            seen.add(chunk.pk)
            chunks[chunk.pk] = chunk
            scores[chunk.pk] = scores.get(chunk.pk, 0) + 1 / (settings.RAG_RRF_K + len(seen))
    return [chunks[key] for key in sorted(scores, key=scores.get, reverse=True)[:limit]]


@dataclass
class Hit:
    chunk: DocumentChunk
    lexical_score: float = 0.0
    semantic_score: float = 0.0


def elapsed(start):
    return round((time.monotonic() - start) * 1000, 3)


def _semantic(query, candidates, deadline, trace):
    def embed(timeout):
        trace['embedding_called'] = True
        trace['embedding_calls'] = trace.get('embedding_calls', 0) + 1
        if timeout == gemini.EMBED_TIMEOUT_SECONDS:
            return gemini.embed(query.original_query, is_query=True)
        return gemini.embed(query.original_query, is_query=True, timeout=timeout)

    start = time.monotonic()
    try:
        vector = gemini.retry(embed, min(deadline, start + gemini.EMBED_TIMEOUT_SECONDS + 0.5),
                              gemini.EMBED_TIMEOUT_SECONDS, settings.RAG_MAX_RETRIES)
        if not vector or not any(vector) or not all(math.isfinite(x) for x in vector):
            raise gemini.GeminiError('Invalid vector')
        scored = [(cosine(vector, values), chunk) for chunk, values in candidates if len(vector) == len(values)]
        if not scored:
            raise gemini.GeminiError('Incompatible dimension')
        scored.sort(key=lambda pair: pair[0], reverse=True)
        return [(score, chunk) for score, chunk in scored if score >= settings.RAG_MIN_SCORE]
    except gemini.GeminiError:
        trace.update(fallback_used=True, fallback_reason='semantic_unavailable')
        return None
    finally:
        trace['semantic_latency_ms'] = elapsed(start)


def retrieve(query, trace, deadline, *, classic=False):
    start = time.monotonic()
    limit = settings.RAG_TOP_K
    pool = limit if classic else max(limit, settings.RAG_CANDIDATES)
    mode = settings.RAG_RETRIEVAL_MODE
    if mode == 'hybrid' and not settings.RAG_ENABLE_HYBRID:
        mode = 'lexical_only'
    chunks = list(DocumentChunk.objects.all())
    semantic = None
    if mode in ('semantic_only', 'hybrid') and settings.RAG_ENABLE_SEMANTIC and settings.GEMINI_API_KEY:
        candidates = [(c, values) for c in chunks if (values := semantic_values(c))]
        if candidates:
            semantic = _semantic(query, candidates, deadline, trace)
        else:
            trace['semantic_skipped'] = 'no_compatible_index'
    elif mode != 'lexical_only':
        trace['semantic_skipped'] = 'disabled_or_missing_key'
    local = []
    if mode != 'semantic_only' or semantic is None:
        t = time.monotonic()
        local = lexical.rank(query.normalized_query, chunks, pool, settings.RAG_LOCAL_MIN_SCORE,
                             original=query.focused_query, prefer_topic=not classic)
        trace['lexical_latency_ms'] = elapsed(t)
    active = 'lexical_only' if semantic is None else mode
    trace['retrieval_mode'] = active
    semantic = (semantic or [])[:pool]
    ordered = fuse([c for _, c in semantic], [c for _, c in local], pool)
    lex_scores = {c.pk: score for score, c in local}
    sem_scores = {c.pk: score for score, c in semantic}
    hits = [Hit(c, lex_scores.get(c.pk, 0), sem_scores.get(c.pk, 0)) for c in ordered]
    trace.update(retrieval_latency_ms=elapsed(start), retrieved_chunk_count=len(hits))
    return hits
