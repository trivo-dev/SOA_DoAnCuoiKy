"""Chỉ xử lý bản dùng để trả lời. Không sửa DocumentChunk, vector hoặc trường sources."""
import re


_LABEL = r'(?:nguồn(?: tham khảo| tài liệu)?|tài liệu tham khảo|references?|sources?|citations?)'
_HEADER = re.compile(
    rf'(?:#{{1,6}}\s*|[-+*]\s+)?[*_]*{_LABEL}[*_]*\s*(?:[:：—–-][*_]*\s*(.*)|[.]?)', re.I,
)
_INLINE_HEADER = re.compile(rf'(?<=[.!?])\s+[*_]*{_LABEL}[*_]*\s*[:：—–]', re.I)
_INTRO = re.compile(
    r'^(?:theo|dựa (?:trên|vào)) (?:các )?(?:tài liệu(?: tham khảo)?|nguồn (?:kiến thức|tài liệu)'
    r'|kho (?:kiến thức|tri thức)|ngữ cảnh)(?: (?:đã |được |đã được )?cung cấp)?'
    r'(?: của ExpenseSnap)?(?:\s*[,.:…—–-]+\s*|\s+)', re.I,
)
_METADATA = re.compile(
    r'[*_]*\b(?:(?:document|doc|chunk)[_ ]?id|similarity[_ ]?score)\b[*_]*\s*[:=][*_]*\s*[\w.-]+%?', re.I,
)
_PATH = re.compile(
    r'(?P<url>https?://[^\s<>()]+)'
    r'|(?<![\w/])(?:[a-z]:)?[/\\]?(?:[\w.-]+[/\\])*[\w.-]+\.md\b'
    r'|(?<![\w/])[/\\]?(?:backend|frontend|knowledge|rag_service)[/\\][\w./\\-]+', re.I,
)
_CITATION = re.compile(r'\[\d{1,3}\](?:\s*,?\s*\[\d{1,3}\])*(?!\(|\s*[=+*/^×÷])')
_LIST_ITEM = re.compile(r'^(?:[-*+]|\d+[.)]|\[\d+\])\s+')


def _marker(match):
    before = match.string[:match.start()].rstrip()
    after = match.string[match.end():].strip()
    # Giữ số thứ tự đầu dòng và toán hạng trong các công thức, ví dụ [1] + [2].
    if (not before and after and after[0].isalnum()) or before.endswith(tuple('=+*/^×÷')):
        return match.group()
    return ''


def _without_references(text):
    """Các mục nguồn có thể là một dòng cuối hoặc một khối Markdown riêng."""
    lines = []
    in_references = False
    seen_entry = False
    for line in text.splitlines():
        stripped = line.strip()
        header = _HEADER.fullmatch(stripped)
        if header:
            # "Nguồn — ..." chỉ chiếm một dòng. "## Nguồn" mở một mục riêng.
            in_references = not header.group(1)
            seen_entry = False
            continue
        if in_references:
            if re.match(r'^#{1,6}\s+', stripped):
                in_references = False
            elif seen_entry and stripped and lines and not lines[-1] and not _LIST_ITEM.match(stripped):
                in_references = False
            else:
                if stripped:
                    seen_entry = True
                elif seen_entry and lines and lines[-1]:
                    lines.append('')
                continue
        lines.append(_INLINE_HEADER.split(line, maxsplit=1)[0])
    return '\n'.join(lines).strip()


def context_text(chunk):
    # Khi trình nạp tách theo ##, tiêu đề của mục nguồn nằm ở cuối chunk.title.
    if _HEADER.fullmatch(chunk.title.rsplit(' - ', 1)[-1].strip()):
        return ''
    return _without_references(chunk.content)


def clean_answer(text):
    """Phòng trường hợp mô hình vẫn chèn trích dẫn. Giữ các dòng danh sách và liên kết."""
    text = _INTRO.sub('', _without_references(text), count=1)
    lines = []
    for line in text.splitlines():
        if not line.strip():
            lines.append('')
            continue
        original = line
        line = _METADATA.sub('', line)
        line = _PATH.sub(lambda m: m.group('url') or '', line)
        line = _CITATION.sub(_marker, line)
        if line != original:
            line = re.sub(r'\s+([,.;:!?])', r'\1', line)
            line = re.sub(r'\(\s*\)|\[\s*\]|\x60\x60', '', line).rstrip()
            if not re.search(r'\w', line):
                continue
        lines.append(line)
    return '\n'.join(lines).strip()
