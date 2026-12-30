"""Vector thưa TF-IDF cho kho Markdown nhỏ. Tính IDF theo kho hiện tại."""
import math
import re
import unicodedata
from collections import Counter

MODEL = 'local-tfidf-v2'
LEGACY_MODEL = 'local-tfidf-v1'
STOP = set('la va thi ma cho toi minh co nhu nao cua voi de khi trong khong duoc mot nhung cac o nay do hay gi'.split())
TOKEN = re.compile(r'\d+(?:[/-]\d+){2}|\d+(?:[.,]\d+)*%?|[^\W_]+')


def _fold(text):
    decomposed = unicodedata.normalize('NFD', text.replace('đ', 'd'))
    return ''.join(c for c in decomposed if not unicodedata.combining(c))


def _tokens(text):
    text = unicodedata.normalize('NFC', text.casefold())
    text = re.sub(r'(?<=\d)\s+%', '%', text)
    text = re.sub(r'(?<=\d)[.,](?=\d{3}(?!\d))', '', text)
    return TOKEN.findall(text)


def normalize(text):
    return ' '.join(map(_fold, _tokens(text)))


def vector(text):
    words = [word for word in map(_fold, _tokens(text)) if word not in STOP]
    pairs = [f'{a} {b}' for a, b in zip(words, words[1:])]
    return dict(Counter(words + pairs))


def _document_text(chunk):
    body = chunk.content.split('Nguồn tham khảo', 1)[0]
    return f'{chunk.title} {chunk.title} {body}'


def document_vector(chunk):
    return vector(_document_text(chunk))


def topic_words(question):
    topic = re.sub(r'^(?:(?:cach|huong dan|lam sao de|lam the nao de) )+', '', normalize(question))
    return re.sub(r' (?:la gi|nhu the nao|the nao)$', '', topic)


def title_match(topic, chunk):
    return ' ' in topic and f' {topic} ' in f' {normalize(chunk.title)} '


def rank(question, chunks, limit, threshold, *, original=None, prefer_topic=True):
    # Tạo tại chỗ cho chỉ mục cũ hoặc cho tài liệu dùng vector ngữ nghĩa.
    documents = []
    for chunk in chunks:
        index = chunk.embedding
        if chunk.embedding_model == MODEL and isinstance(index, dict):
            terms = index['lexical'] if isinstance(index.get('lexical'), dict) else index
            if not terms or any(type(n) not in (float, int) or n <= 0 for n in terms.values()):
                terms = document_vector(chunk)
        else:
            terms = document_vector(chunk)
        documents.append((chunk, terms))
    frequencies = Counter(term for _, counts in documents for term in counts)
    idf = {term: 1 + math.log((1 + len(chunks)) / (1 + n)) for term, n in frequencies.items()}

    def normalized(counts):
        values = {term: (1 + math.log(n)) * idf[term] for term, n in counts.items() if term in idf}
        norm = math.sqrt(sum(v * v for v in values.values())) or 1
        return {term: value / norm for term, value in values.items()}

    question_terms = vector(question)
    query = normalized(question_terms)
    words = {word for word in question_terms if ' ' not in word}
    if not query:
        return []
    # Từ có dấu trong câu hỏi ngắn giúp phân biệt các nghĩa như lãi và lái.
    marked = {w: _fold(w) for w in _tokens(original or question) if w != _fold(w) and _fold(w) in words}
    ranked = []
    for chunk, terms in documents:
        # Một từ trùng ngẫu nhiên không đủ căn cứ cho câu hỏi nhiều từ.
        shared = words.intersection(terms)
        if len(shared) < min(2, len(words)):
            continue
        # Tính thêm cosine theo tiêu đề cho câu một từ để tránh pha loãng trong đoạn dài.
        doc = normalized(terms)
        score = sum(weight * doc.get(term, 0) for term, weight in query.items())
        if len(words) == 1:
            title = normalized({w: n for w, n in vector(chunk.title).items() if ' ' not in w})
            if marked.keys() <= set(_tokens(chunk.title)):
                score = max(score, title.get(next(iter(words)), 0))
        if score < threshold:
            continue
        if marked and len(shared) <= 2:
            spelling = set(_tokens(_document_text(chunk)))
            if any(w not in spelling for w, folded in marked.items() if folded in shared):
                continue
        ranked.append((score, chunk))
    topic = topic_words(question) if prefer_topic else ''
    ranked.sort(key=lambda pair: (title_match(topic, pair[1]), pair[0]), reverse=True)
    return ranked[:limit]


def search(question, chunks, limit, threshold):
    return [chunk for _, chunk in rank(question, chunks, limit, threshold)]
