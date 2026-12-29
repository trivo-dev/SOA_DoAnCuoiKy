from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import AccessToken

from chat import gemini
from chat.documents import MAX_CHUNK_CHARS, split_markdown
from chat.models import DocumentChunk
from chat.rag import NO_INFORMATION, NO_INFORMATION_ANSWER

URL = '/api/chat/'


def client_for(user_id=1):
    token = AccessToken()
    token['user_id'] = user_id
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f'Bearer {token}')
    return client


def add_chunk(title, vector, position=0):
    return DocumentChunk.objects.create(
        source='vi.md', position=position, title=title, content=f'Nội dung {title}', content_hash=title,
        embedding=vector, embedding_model='test-embedding',
    )


class SplitMarkdownTests(TestCase):
    def test_moi_muc_la_mot_doan_kem_ten_tai_lieu(self):
        chunks = split_markdown('a/vi.md', '# Ví\n\n## Tạo ví\n\nBấm thêm.\n\n## Xóa ví\n\nBấm xóa.\n')
        self.assertEqual([c.title for c in chunks], ['Ví - Tạo ví', 'Ví - Xóa ví'])
        self.assertEqual([c.position for c in chunks], [0, 1])

    def test_muc_dai_duoc_cat_tiep(self):
        paragraph = 'a' * (MAX_CHUNK_CHARS - 100)
        self.assertEqual(len(split_markdown('a.md', f'# T\n## M\n{paragraph}\n\n{paragraph}')), 2)


@override_settings(GEMINI_API_KEY='')
class SampleAnswerTests(TestCase):
    def test_can_dang_nhap(self):
        self.assertEqual(APIClient().post(URL, {'question': 'Ví là gì?'}, format='json').status_code, 401)

    def test_chua_co_khoa_thi_tra_du_lieu_mau(self):
        response = client_for().post(URL, {'question': 'Ví là gì?'}, format='json')
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()['answer'].startswith('[Dữ liệu mẫu]'))
        self.assertEqual(response.json()['sources'], [])

    def test_cau_hoi_rong_hoac_qua_dai(self):
        for question in ['', '   ', 'a' * 501]:
            self.assertEqual(client_for().post(URL, {'question': question}, format='json').status_code, 400)


@override_settings(GEMINI_API_KEY='test', EMBEDDING_MODEL='test-embedding', RAG_MIN_SCORE=0.5, RAG_TOP_K=2)
class ChatTests(TestCase):
    def setUp(self):
        cache.clear()

    def ask(self, question='Tạo ví thế nào?'):
        return client_for().post(URL, {'question': question}, format='json')

    @patch('chat.rag.gemini.generate', return_value='Bấm thêm ví.')
    @patch('chat.rag.gemini.embed', return_value=[1.0, 0.0])
    def test_tra_loi_tu_doan_gan_nhat_va_luu_cache(self, embed, generate):
        add_chunk('Tạo ví', [0.9, 0.1])
        add_chunk('Lãi suất', [0.0, 1.0], position=1)
        response = self.ask()
        self.assertEqual(response.json(), {
            'answer': 'Bấm thêm ví.', 'sources': [{'title': 'Tạo ví', 'source': 'vi.md'}],
        })
        self.assertNotIn('Lãi suất', generate.call_args.args[1])
        self.ask('  tạo ví THẾ nào? ')
        self.assertEqual(generate.call_count, 1)

    @patch('chat.rag.gemini.generate')
    @patch('chat.rag.gemini.embed', return_value=[1.0, 0.0])
    def test_khong_co_doan_phu_hop_thi_khong_goi_llm(self, embed, generate):
        add_chunk('Lãi suất', [0.0, 1.0])
        self.assertEqual(self.ask().json(), {'answer': NO_INFORMATION_ANSWER, 'sources': []})
        generate.assert_not_called()

    @patch('chat.rag.gemini.generate', return_value=NO_INFORMATION)
    @patch('chat.rag.gemini.embed', return_value=[1.0, 0.0])
    def test_llm_bao_khong_co_thong_tin(self, embed, generate):
        add_chunk('Tạo ví', [1.0, 0.0])
        self.assertEqual(self.ask().json(), {'answer': NO_INFORMATION_ANSWER, 'sources': []})

    @patch('chat.gemini.requests.post')
    def test_het_han_muc_tra_503_va_loi_khac_tra_502(self, post):
        add_chunk('Tạo ví', [1.0, 0.0])
        for upstream, expected in [(429, 503), (500, 503), (400, 502)]:
            post.return_value = Mock(status_code=upstream, text='loi')
            self.assertEqual(self.ask().status_code, expected)

    @patch('chat.rag.gemini.generate', return_value='Trả lời')
    @patch('chat.rag.gemini.embed', return_value=[1.0, 0.0])
    def test_gioi_han_so_cau_hoi_moi_nguoi(self, embed, generate):
        statuses = [self.ask().status_code for _ in range(11)]
        self.assertEqual(statuses, [200] * 10 + [429])
        self.assertEqual(client_for(2).post(URL, {'question': 'Ví?'}, format='json').status_code, 200)


@override_settings(GEMINI_API_KEY='test', EMBEDDING_MODEL='test-embedding')
class IngestTests(TestCase):
    def test_chi_tao_lai_vector_cho_doan_da_sua(self):
        with TemporaryDirectory() as folder, patch.object(gemini, 'embed', return_value=[1.0]) as embed:
            path = Path(folder) / 'vi.md'
            Path(folder, 'README.md').write_text('# Bỏ qua\nabc', encoding='utf-8')
            with override_settings(KNOWLEDGE_DIR=Path(folder)):
                path.write_text('# Ví\n## A\nmột\n## B\nhai\n## C\nba', encoding='utf-8')
                call_command('ingest_documents', stdout=StringIO())
                self.assertEqual(embed.call_count, 3)
                path.write_text('# Ví\n## A\nmột\n## B\nsửa', encoding='utf-8')
                call_command('ingest_documents', stdout=StringIO())
                self.assertEqual(embed.call_count, 4)
        self.assertEqual(list(DocumentChunk.objects.values_list('content', flat=True)), ['một', 'sửa'])
