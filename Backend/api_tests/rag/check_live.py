"""Kiểm tra một câu qua hybrid và Gemini thật. Chỉ chạy thủ công, có thể tốn quota."""
import subprocess
from pathlib import Path

CHECK = """
from django.conf import settings
from django.test import override_settings
from chat import rag, retrieval
if not settings.GEMINI_API_KEY:
    raise SystemExit('Chưa có khóa Gemini.')
rows = list(rag.DocumentChunk.objects.all())
if not rows or not all(retrieval.semantic_values(c) for c in rows):
    raise SystemExit('Thiếu chỉ mục semantic tương thích. Chưa gọi Gemini.')
if len({len(retrieval.semantic_values(c)) for c in rows}) != 1:
    raise SystemExit('Các vector có kích thước khác nhau. Chưa gọi Gemini.')
trace = {}
with override_settings(RAG_PIPELINE_MODE='modular', RAG_RETRIEVAL_MODE='hybrid',
                       RAG_ENABLE_HYBRID=True, RAG_ENABLE_SEMANTIC=True, RAG_MAX_RETRIES=0):
    result = rag.answer_question('Lãi kép là gì?', trace=trace, use_cache=False)
print('Mode:', trace['retrieval_mode'], 'Embedding:', trace['embedding_calls'],
      'Generation:', trace['generation_calls'], 'Fallback:', trace['fallback_reason'])
print('Nguồn:', [s['source'] for s in result['sources']])
if (trace['retrieval_mode'] != 'hybrid' or trace['fallback_used'] or not trace['generation_called']
        or not result['sources'] or result['sources'][0]['source'] != '04_tai_chinh_co_ban/lai_kep.md'):
    raise SystemExit('Chưa xác nhận được hybrid và generation thật.')
print('Đã gọi hai dịch vụ và khớp nguồn. Cần đọc câu trả lời để đánh giá nội dung.')
print(result['answer'])
"""


if __name__ == '__main__':
    subprocess.run(
        ['docker', 'compose', 'exec', '-T', 'rag-service', 'python', 'manage.py', 'shell', '-v', '0', '-c', CHECK],
        cwd=Path(__file__).resolve().parents[3], check=True, timeout=45,
    )
