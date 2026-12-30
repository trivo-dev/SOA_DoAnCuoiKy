import time

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from chat import gemini, lexical
from chat.documents import load_chunks
from chat.models import DocumentChunk
from chat.retrieval import combine, semantic_values


class Command(BaseCommand):
    help = 'Nạp tài liệu trong knowledge/ vào database. Chỉ tạo lại vector cho đoạn mới hoặc đã sửa.'

    def add_arguments(self, parser):
        parser.add_argument('--local', action='store_true', help='Tạo vector TF-IDF cục bộ.')

    def handle(self, *args, **options):
        if options['local']:
            with transaction.atomic():
                return self.ingest(local=True)
        return self.ingest(local=False)

    def ingest(self, local):
        chunks = load_chunks(settings.KNOWLEDGE_DIR)
        if not chunks:
            raise CommandError(f'Không có file .md nào trong {settings.KNOWLEDGE_DIR}')

        existing = {(row.source, row.position): row for row in DocumentChunk.objects.all()}
        use_semantic = not local and settings.GEMINI_API_KEY and settings.RAG_ENABLE_SEMANTIC
        changed = 0
        for index, chunk in enumerate(chunks, 1):
            row = existing.pop((chunk.source, chunk.position), None)
            unchanged = row and row.content_hash == chunk.content_hash
            values = semantic_values(row) if unchanged else None
            if unchanged and row.embedding_model == lexical.MODEL and (not use_semantic or values):
                continue
            terms = lexical.document_vector(chunk)
            if use_semantic and not values:
                values = self._embed(chunk.text)
            embedding = combine(chunk, terms, values) if values else terms
            DocumentChunk.objects.update_or_create(
                source=chunk.source,
                position=chunk.position,
                defaults={
                    'title': chunk.title,
                    'content': chunk.content,
                    'content_hash': chunk.content_hash,
                    'embedding': embedding,
                    'embedding_model': lexical.MODEL,
                },
            )
            changed += 1
            self.stdout.write(f'[{index}/{len(chunks)}] {chunk.title}')

        removed = [row.pk for row in existing.values()]
        DocumentChunk.objects.filter(pk__in=removed).delete()
        self.stdout.write(self.style.SUCCESS(
            f'Xong: {len(chunks)} đoạn, cập nhật {changed}, xóa {len(removed)}.'
        ))
        if not use_semantic:
            self.stdout.write('Đã nạp TF-IDF cục bộ, không gọi API embedding.')

    def _embed(self, text):
        try:
            return gemini.retry(
                lambda timeout: gemini.embed(text, is_query=False, timeout=timeout),
                time.monotonic() + 90, 30, settings.RAG_MAX_RETRIES,
            )
        except gemini.GeminiError as error:
            raise CommandError(f'{error}. Chạy lại lệnh nạp để tiếp tục.') from error
