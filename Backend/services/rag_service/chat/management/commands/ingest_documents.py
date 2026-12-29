import time

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError

from chat import gemini
from chat.documents import load_chunks
from chat.models import DocumentChunk

MAX_ATTEMPTS = 4
RETRY_SECONDS = 20


class Command(BaseCommand):
    help = 'Nạp tài liệu trong knowledge/ vào database. Chỉ tạo lại vector cho đoạn mới hoặc đã sửa.'

    def handle(self, *args, **options):
        chunks = load_chunks(settings.KNOWLEDGE_DIR)
        if not chunks:
            raise CommandError(f'Không có file .md nào trong {settings.KNOWLEDGE_DIR}')

        existing = {(row.source, row.position): row for row in DocumentChunk.objects.all()}
        model = settings.EMBEDDING_MODEL if settings.GEMINI_API_KEY else ''
        changed = 0
        for index, chunk in enumerate(chunks, 1):
            row = existing.pop((chunk.source, chunk.position), None)
            if row and row.content_hash == chunk.content_hash and (not model or row.embedding_model == model):
                continue
            # Lưu ngay từng đoạn: hết hạn mức giữa chừng thì chạy lại sẽ làm tiếp phần còn thiếu
            DocumentChunk.objects.update_or_create(
                source=chunk.source,
                position=chunk.position,
                defaults={
                    'title': chunk.title,
                    'content': chunk.content,
                    'content_hash': chunk.content_hash,
                    'embedding': self._embed(chunk.text) if model else [],
                    'embedding_model': model,
                },
            )
            changed += 1
            self.stdout.write(f'[{index}/{len(chunks)}] {chunk.title}')

        removed = [row.pk for row in existing.values()]
        DocumentChunk.objects.filter(pk__in=removed).delete()
        self.stdout.write(self.style.SUCCESS(
            f'Xong: {len(chunks)} đoạn, cập nhật {changed}, xóa {len(removed)}.'
        ))
        if not model:
            self.stdout.write(self.style.WARNING('Chưa có GEMINI_API_KEY: chưa tạo vector, API trả câu trả lời mẫu.'))

    def _embed(self, text):
        for attempt in range(1, MAX_ATTEMPTS + 1):
            try:
                return gemini.embed(text, is_query=False, timeout=30)
            except gemini.GeminiBusy as error:
                if attempt == MAX_ATTEMPTS:
                    raise CommandError(f'{error}. Chạy lại lệnh này sau ít phút để làm tiếp.') from error
                self.stdout.write(f'{error}, chờ {RETRY_SECONDS} giây...')
                time.sleep(RETRY_SECONDS)
            except gemini.GeminiError as error:
                raise CommandError(str(error)) from error
