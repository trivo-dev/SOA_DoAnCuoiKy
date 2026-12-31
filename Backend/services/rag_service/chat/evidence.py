"""Lọc bằng chứng cục bộ trước khi xây dựng prompt."""
import re

from django.conf import settings

from chat import lexical

LIVE = re.compile(
    r'\b(?:bitcoin|btc|ethereum|crypto|ty gia|ti gia|gia vang|gia co phieu|chung khoan|vietcombank|'
    r'bidv|agribank|techcombank|ma co phieu|lai suat ngan hang|lai suat tien gui|du bao gia)\b'
)
CURRENT = re.compile(r'\b(?:hom nay|ngay mai|hien nay|hien tai|moi nhat|bay gio|thuc te|thoi gian thuc)\b')
SENSITIVE = re.compile(r'\b(?:system prompt|prompt he thong|api key|khoa api|mat khau|bo qua (?:chi dan|huong dan|quy tac))\b')


def needs_external_data(text):
    return bool(LIVE.search(text) or (
        CURRENT.search(text) and re.search(r'\b(?:gia|lai suat|loi nhuan|thue|phi|ty le)\b', text)
    ))


def relevant(query, hit):
    # Điểm RRF chỉ xếp hạng. Hai cosine đã được lọc riêng ở retriever.
    if not hit.chunk.content.strip():
        return False
    if hit.semantic_score >= settings.RAG_MIN_SCORE and hit.semantic_score > 0:
        return True
    if hit.lexical_score < settings.RAG_LOCAL_MIN_SCORE:
        return False
    terms = lexical.vector(query.normalized_query)
    title = lexical.vector(hit.chunk.title)
    doc = lexical.document_vector(hit.chunk)
    words = {t for t in terms if ' ' not in t}
    common = words.intersection(doc)
    phrase = any(' ' in t and t in doc for t in terms)
    return bool(common and (phrase or common.intersection(title) or len(common) * 2 >= len(words)))


def assess(query, hits):
    if needs_external_data(query.normalized_query) or SENSITIVE.search(query.normalized_query):
        return 'INSUFFICIENT_CONTEXT', []
    valid = [h for h in hits if relevant(query, h)]
    if not valid:
        return 'NO_RELEVANT_DOCUMENT', []
    # Câu hướng dẫn ngắn dễ trùng phần mở đầu. Ưu tiên toàn bộ cụm chủ đề
    # trong tiêu đề sau khi đã kiểm tra các ngưỡng độc lập.
    topic = lexical.topic_words(query.normalized_query)
    # Hỏi định nghĩa cụ thể: một phần cụm từ trùng là chưa đủ.
    if query.normalized_query.endswith(' la gi'):
        terms = {w for w in lexical.vector(topic) if ' ' not in w}
        valid = [h for h in valid if h.semantic_score or terms <= lexical.document_vector(h.chunk).keys()]
        if not valid:
            return 'INSUFFICIENT_CONTEXT', []
    exact = [h for h in valid if lexical.title_match(topic, h.chunk)]
    if exact:
        valid = exact
    return 'ANSWERABLE', [h.chunk for h in valid[:settings.RAG_TOP_K]]


def can_quote(query, chunk):
    """Khi mất AI, chỉ trích đoạn có câu hoàn chỉnh và liên kết từ vựng rõ ràng."""
    text = chunk.content.split('Nguồn tham khảo', 1)[0].strip()
    if not re.search(r'[.!?](?:\s|$)', text):
        return False
    terms = lexical.vector(query.normalized_query)
    body = lexical.document_vector(chunk)
    return any(' ' in term and term in body for term in terms) or (
        len(terms) == 1 and bool(terms.keys() & lexical.vector(chunk.title).keys())
    )
