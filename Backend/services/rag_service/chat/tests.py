import unicodedata
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import AccessToken

from chat import gemini, lexical, rag
from chat.documents import MAX_CHUNK_CHARS, split_markdown
from chat.models import DocumentChunk
from chat.rag import NO_INFORMATION, NO_INFORMATION_ANSWER

URL = '/api/chat/'


@override_settings(GEMINI_API_KEY='test', RAG_LOCAL_MIN_SCORE=0.13)
class LocalRetrievalTests(TestCase):
    @patch('chat.rag.gemini.generate', return_value='Giữ quỹ dự phòng.')
    @patch('chat.rag.gemini.embed')
    def test_local_index_and_grounded_generation(self, embed, generate):
        cache.clear()
        self.addCleanup(cache.clear)
        with TemporaryDirectory() as folder, override_settings(KNOWLEDGE_DIR=Path(folder)):
            file = Path(folder) / 'quy.md'
            file.write_text('# Dự phòng\nGiữ quỹ dự phòng.', encoding='utf8')
            for _ in range(2):
                call_command('ingest_documents', '--local', stdout=StringIO())
            self.assertEqual(DocumentChunk.objects.count(), 1)
            client = client_for()
            result = client.post(URL, {'question': 'Quỹ dự phòng là gì?'}, format='json')
            self.assertEqual(result.status_code, 200)
            self.assertEqual(result.json()['sources'][0]['source'], 'quy.md')
            self.assertIn('Giữ quỹ dự phòng.', generate.call_args.args[1])
            outside = client.post(URL, {'question': 'Vé tàu?'}, format='json')
            self.assertEqual(outside.json(), {'answer': NO_INFORMATION_ANSWER, 'sources': []})
            generate.assert_called_once()
            embed.assert_not_called()


@override_settings(RAG_LOCAL_MIN_SCORE=0.13, RAG_TOP_K=4)
class VietnameseRetrievalTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        for source, title, content in [
            ('interest.md', 'Lãi kép', 'Tính lãi trên tiền gốc và lãi tích lũy.'),
            ('expense.md', 'Thêm khoản chi', 'Có thể thêm khoản chi từ biên lai.'),
            ('drive.md', 'Lái xe', 'Học lái xe trên đường.'),
            ('wallet.md', 'Quản lý ví', 'Ví dùng để theo dõi khoản chi.'),
        ]:
            chunk = DocumentChunk(source=source, position=0, title=title, content=content,
                                  content_hash=source, embedding_model=lexical.MODEL)
            chunk.embedding = lexical.document_vector(chunk)
            chunk.save()

    def setUp(self):
        # Dừng ngay nếu kiểm thử cục bộ vô tình chuyển sang gọi API.
        guard = patch('chat.gemini._post', side_effect=AssertionError('Không được gọi Gemini'))
        guard.start()
        self.addCleanup(guard.stop)

    def test_variants(self):
        for question in [
            'Lãi kép là gì?', 'lai kep la gi', 'Lãi kep la gì', 'LAI KÉP', 'LÃI KÉP',
            '  Lãi…\t   kép?!  ', 'lai kep', unicodedata.normalize('NFD', 'Lãi kép'),
        ]:
            with self.subTest(question=question):
                self.assertEqual(rag.search(question)[0].source, 'interest.md')
        self.assertEqual(rag.search('ví')[0].source, 'wallet.md')
        self.assertEqual(rag.search('laI xe')[0].source, 'drive.md')

    def test_accent_collision(self):
        self.assertEqual(lexical.vector('lái'), lexical.vector('lãi'))
        self.assertEqual([c.source for c in rag.search('lái')], ['drive.md'])
        self.assertEqual([c.source for c in rag.search('lãi')], ['interest.md'])

    def test_no_evidence(self):
        for q in ['xin chao', 'Thời tiết ngày mai?', 'lai giống cây trồng', '!?', '   ']:
            with self.subTest(question=q):
                self.assertEqual(rag.search(q), [])

    def test_numbers_and_unicode(self):
        terms = lexical.vector('ĐÓNG 1.250.000đ, 7,5 % ngày 31/12/2026 và 2026-12-31')
        for term in ('dong', '1250000', 'd', '7,5%', '31/12/2026', '2026-12-31'):
            self.assertIn(term, terms)
        self.assertNotEqual(lexical.vector('5%'), lexical.vector('50%'))

    def test_legacy_index_is_read_only(self):
        old = {'lãi': 1}
        DocumentChunk.objects.update(embedding=old, embedding_model=lexical.LEGACY_MODEL)
        self.assertEqual(rag.search('lai kep')[0].source, 'interest.md')
        self.assertEqual(DocumentChunk.objects.get(source='interest.md').embedding, old)

    @override_settings(EMBEDDING_MODEL='test-embedding', RAG_MIN_SCORE=0.5, GEMINI_API_KEY='test')
    @patch('chat.rag.gemini.embed', return_value=[1.0, 0.0])
    def test_rrf_promotes_shared_match(self, embed):
        DocumentChunk.objects.filter(source='drive.md').update(
            embedding_model='test-embedding', embedding=[1.0, 0.0],
        )
        DocumentChunk.objects.filter(source='interest.md').update(
            embedding_model='test-embedding', embedding=[0.8, 0.6],
        )
        self.assertEqual([c.source for c in rag.search('lai kep')], ['interest.md', 'drive.md'])
        embed.assert_called_once_with('lai kep', is_query=True)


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
