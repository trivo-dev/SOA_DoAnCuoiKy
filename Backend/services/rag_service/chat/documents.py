"""Đọc file Markdown trong knowledge/ và cắt thành đoạn theo tiêu đề `##`."""

import hashlib
import re
from dataclasses import dataclass

MAX_CHUNK_CHARS = 1500


@dataclass(frozen=True)
class Chunk:
    source: str
    position: int
    title: str
    content: str

    @property
    def text(self):
        """Nội dung đem đi tạo vector: kèm tiêu đề để đoạn ngắn vẫn đủ ngữ cảnh."""
        return f'{self.title}\n{self.content}'

    @property
    def content_hash(self):
        return hashlib.sha256(self.text.encode()).hexdigest()


def _split_long(text):
    """Đoạn quá dài thì cắt tiếp ở ranh giới đoạn văn."""
    pieces, current = [], ''
    for paragraph in re.split(r'\n\s*\n', text):
        paragraph = paragraph.strip()
        if current and len(current) + len(paragraph) > MAX_CHUNK_CHARS:
            pieces.append(current)
            current = paragraph
        else:
            current = f'{current}\n\n{paragraph}'.strip()
    return [*pieces, current] if current else pieces


def split_markdown(source, text):
    document_title = source.rsplit('/', 1)[-1].removesuffix('.md')
    sections, heading, lines = [], '', []
    for line in text.lstrip('\ufeff').splitlines():
        if line.startswith('# '):
            document_title = line[2:].strip()
        elif line.startswith('## '):
            sections.append((heading, '\n'.join(lines)))
            heading, lines = line[3:].strip(), []
        else:
            lines.append(line)
    sections.append((heading, '\n'.join(lines)))

    chunks = []
    for heading, body in sections:
        title = f'{document_title} - {heading}' if heading else document_title
        for piece in _split_long(body):
            chunks.append(Chunk(source, len(chunks), title[:255], piece))
    return chunks


def load_chunks(directory):
    chunks = []
    for path in sorted(directory.rglob('*.md')):
        if path.name.lower() == 'readme.md':
            continue
        chunks.extend(split_markdown(path.relative_to(directory).as_posix(), path.read_text(encoding='utf-8')))
    return chunks
