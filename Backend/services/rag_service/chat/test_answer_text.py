"""Kiểm tra nội dung hiển thị riêng với metadata phục vụ đánh giá RAG."""
import json
from types import SimpleNamespace
from unittest.mock import patch

from django.conf import settings
from django.test import SimpleTestCase, TestCase, override_settings

from chat import prompts, rag
from chat.answer_text import clean_answer, context_text
from chat.documents import load_chunks, split_markdown
from chat.responses import NO_INFORMATION_ANSWER, excerpt
from chat.tests import URL, add_chunk, client_for


class AnswerTextTests(SimpleTestCase):
    def test_knowledge_context_excludes_footer_and_preserves_body(self):
        chunks = load_chunks(settings.KNOWLEDGE_DIR)
        self.assertTrue(chunks)
        for chunk in chunks:
            with self.subTest(chunk=chunk.title):
                original = chunk.content
                prompt = json.loads(prompts.build('Giải thích giúp tôi', [chunk]))
                if '\nNguồn tham khảo —' in original:
                    expected = original.split('\nNguồn tham khảo —', 1)[0].strip()
                    self.assertEqual(prompt['documents'][0]['text'], expected)
                    self.assertEqual(clean_answer(expected), expected)
                self.assertNotIn(chunk.source, str(prompt))
                self.assertEqual(chunk.content, original)

    def test_standalone_reference_section(self):
        chunks = split_markdown('a.md', '# Lãi suất\n## Công thức\nA = P × (1 + r)^n\n## References\n- CFPB')
        self.assertEqual(len(chunks), 2)
        self.assertEqual(context_text(chunks[1]), '')
        self.assertIsNone(prompts.build('Công thức?', chunks[1:]))
        docs = json.loads(prompts.build('Công thức?', chunks))['documents']
        self.assertEqual([d['text'] for d in docs], ['A = P × (1 + r)^n'])

    def test_headers(self):
        for label in ['Nguồn tham khảo', 'Nguồn tài liệu', 'Tài liệu tham khảo', 'NGUỒN',
                      'References', 'Sources', 'Citations']:
            with self.subTest(label=label):
                self.assertEqual(clean_answer(f'Đủ.\n\n**{label}:**\n\n- a.md\n- B'), 'Đủ.')
                self.assertEqual(clean_answer(f'Đủ. {label}: mô tả'), 'Đủ.')
                self.assertEqual(clean_answer(f'Đủ.\n### {label}\n\nTên sách'), 'Đủ.')
        self.assertEqual(clean_answer('A.\nNguồn: a.md\n\nVí dụ tiếp theo.'), 'A.\n\nVí dụ tiếp theo.')

    def test_prose_math_urls_and_ordered_steps(self):
        answer = (
            'Nguồn thu nhập chính là tiền lương.\n\nA = P × (1 + r)^n. 50/30/20, 5%/năm.\n'
            '1. Nhập 10.000.000 đ.\n2. Sau 2 năm được 12,1 triệu đồng.\n'
            '[1] Bước đầu\n[2] Bước sau\n- Dãy [1, 2, 3].\n'
            '[1](https://example.org/tinh) và https://example.org/vi/huong-dan?nam=2026\n'
            'Tổng = [1] + [2]. Xem https://example.org/huong-dan.md'
        )
        self.assertEqual(clean_answer(answer), answer)

    def test_intro_metadata_and_markers(self):
        for lead in ['Theo tài liệu được cung cấp, ', 'Dựa trên nguồn kiến thức... ', 'Theo tài liệu tham khảo: ']:
            self.assertEqual(clean_answer(lead + 'Giữ nguyên 5% [1], [2], [3].'), 'Giữ nguyên 5%.')
        text = ('Lãi sinh ra lãi.[1]\n- knowledge/04_tai_chinh_co_ban/lai_kep.md\n'
                'Document ID: 4\nchunk_id = 81\nSimilarity score: 0.99\nVí dụ 100 × 1,05 = 105.')
        self.assertEqual(clean_answer(text), 'Lãi sinh ra lãi.\nVí dụ 100 × 1,05 = 105.')

    def test_fallback_body_and_source_are_separate(self):
        chunk = SimpleNamespace(source='a.md', title='Bài học', content='Giải thích [1].\nSources:\n- abc.md')
        for missing in (True, False):
            result = excerpt(chunk, missing_key=missing)
            self.assertTrue(result['answer'].endswith('Giải thích.'))
            self.assertNotRegex(result['answer'], r'Trích|Sources|\.md|\[1\]')
            self.assertEqual(result['sources'], [{'title': 'Bài học', 'source': 'a.md'}])


@override_settings(GEMINI_API_KEY='test', RAG_RETRIEVAL_MODE='lexical_only')
class AnswerApiTests(TestCase):
    @patch('chat.gemini.generate')
    def test_generated_answer_and_api_metadata(self, generate):
        row = add_chunk('Lãi kép', [])
        row.content = 'Lãi sinh ra lãi.\nNguồn tham khảo — bí mật.md'
        row.save()
        generate.return_value = 'Theo tài liệu được cung cấp, Lãi sinh ra lãi [1].\n\nSources:\n- vi.md'
        result = client_for(321).post(URL, {'question': 'Lãi kép là gì?'}, format='json')
        self.assertEqual(result.status_code, 200)
        self.assertNotIn('bí mật.md', generate.call_args.args[1])
        self.assertEqual(result.json(), {
            'answer': 'Lãi sinh ra lãi.',
            'sources': [{'title': 'Lãi kép', 'source': 'vi.md'}],
        })

    @patch('chat.gemini.generate', return_value='Sources:\n- a.md')
    def test_no_empty_bubble_if_model_only_returns_references(self, generate):
        add_chunk('Lãi kép', [])
        result = rag.answer_question('Lãi kép', use_cache=False)
        self.assertEqual(result, {'answer': NO_INFORMATION_ANSWER, 'sources': []})
