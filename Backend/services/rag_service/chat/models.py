from django.db import models


class DocumentChunk(models.Model):
    """Một đoạn tài liệu và vector của nó. Bộ tài liệu nhỏ nên vector lưu dạng JSON, so sánh ngay trong Python."""

    source = models.CharField(max_length=255, help_text='Đường dẫn file trong thư mục knowledge')
    position = models.PositiveIntegerField()
    title = models.CharField(max_length=255)
    content = models.TextField()
    content_hash = models.CharField(max_length=64)
    embedding = models.JSONField(default=list, blank=True)
    embedding_model = models.CharField(max_length=100, blank=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['source', 'position']
        constraints = [models.UniqueConstraint(fields=['source', 'position'], name='uniq_chunk_source_position')]

    def __str__(self):
        return f'{self.source}#{self.position}'
