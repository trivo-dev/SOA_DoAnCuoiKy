"""Kiểm thử thuật toán bằng vector xác định. Không đánh giá chất lượng model Gemini."""
import time
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from django.core.management import call_command
from django.test import TestCase, override_settings

from chat import evidence, gemini, lexical, retrieval
from chat.models import DocumentChunk
from chat.routing import route
from chat.tests import add_chunk


@override_settings(GEMINI_API_KEY='test', EMBEDDING_MODEL='test-embedding', RAG_MIN_SCORE=0.5,
                   RAG_RETRIEVAL_MODE='hybrid', RAG_ENABLE_SEMANTIC=True, RAG_ENABLE_HYBRID=True,
                   RAG_TOP_K=1, RAG_CANDIDATES=6, RAG_MAX_RETRIES=0)
class HybridTests(TestCase):
    def setUp(self):
        guard = patch('chat.gemini._post', side_effect=AssertionError('network forbidden'))
        guard.start()
        self.addCleanup(guard.stop)
        self.first = add_chunk('Lãi kép', [0.8, 0.6])
        self.second = add_chunk('Dự phòng', [1.0, 0.0], 1)
        self.trace = {}

    def search(self, q='lai kep'):
        return retrieval.retrieve(route(q), self.trace, time.monotonic() + 5)

    @override_settings(RAG_RETRIEVAL_MODE='lexical_only')
    def test_lexical(self):
        for q in ['Lãi kép', 'LAI KEP', 'Lai kép']:
            self.assertEqual([h.chunk for h in self.search(q)], [self.first])
        self.assertNotIn('embedding_calls', self.trace)

    @override_settings(RAG_RETRIEVAL_MODE='semantic_only')
    @patch('chat.gemini.embed', return_value=[1, 0])
    def test_semantic_paraphrase_uses_original(self, embed):
        q = 'Xin chào, khoản đệm cho sự cố bất ngờ?'
        self.assertEqual(self.search(q)[0].chunk, self.second)
        self.assertEqual(embed.call_args.args, (q,))
        self.assertNotIn('lexical_latency_ms', self.trace)
        self.assertEqual(self.trace['retrieval_mode'], 'semantic_only')

    @patch('chat.gemini.embed', return_value=[1, 0])
    def test_hybrid_pool_before_truncation(self, embed):
        hits = self.search()
        self.assertEqual([h.chunk for h in hits], [self.first, self.second])
        self.assertEqual(self.trace['retrieval_mode'], 'hybrid')
        self.assertEqual(evidence.assess(route('lai kep'), hits), ('ANSWERABLE', [self.first]))

    def test_rrf_deduplicates_by_id_even_for_separate_instances(self):
        copy = DocumentChunk.objects.get(pk=self.second.pk)
        self.assertEqual(retrieval.fuse([self.second, copy, self.first], [self.first], 4),
                         [self.first, self.second])

    @patch('chat.gemini.embed', side_effect=gemini.GeminiBusy('offline'))
    def test_fallback_on_outage(self, embed):
        self.assertEqual(self.search()[0].chunk, self.first)
        self.assertEqual(self.trace['fallback_reason'], 'semantic_unavailable')
        self.assertEqual(self.trace['retrieval_mode'], 'lexical_only')

    @patch('chat.gemini.embed', return_value=[1.0])
    def test_wrong_dimensions(self, embed):
        self.assertEqual(self.search()[0].chunk, self.first)
        self.assertEqual(self.trace['retrieval_mode'], 'lexical_only')

    @patch('chat.gemini.embed', return_value=[-1, 0])
    def test_irrelevant_and_empty(self, embed):
        self.assertEqual(self.search('ánh trăng'), [])
        DocumentChunk.objects.all().delete()  # Cơ sở dữ liệu kiểm thử riêng của Django.
        self.assertEqual(self.search(), [])
        embed.assert_called_once()

    def test_ignore_invalid_index_metadata(self):
        for name, value in [('dimension', 3), ('model', 'other'), ('version', 0), ('hash', 'old')]:
            data = retrieval.combine(self.first, lexical.document_vector(self.first), [1, 0])
            data['semantic'][name] = value
            self.first.embedding = data
            self.assertIsNone(retrieval.semantic_values(self.first))

    @patch('chat.gemini.embed', return_value=[0.5, 0.5])
    def test_ingest_preserves_both_indexes(self, embed):
        with TemporaryDirectory() as folder, override_settings(KNOWLEDGE_DIR=Path(folder)):
            path = Path(folder, 'one.md')
            path.write_text('# Chi phí\nGhi chép chi tiêu.', encoding='utf8')
            call_command('ingest_documents', '--local', stdout=StringIO())
            row = DocumentChunk.objects.get()
            terms = row.embedding
            call_command('ingest_documents', stdout=StringIO())
            call_command('ingest_documents', '--local', stdout=StringIO())
            row.refresh_from_db()
            self.assertEqual(row.embedding['lexical'], terms)
            self.assertEqual(retrieval.semantic_values(row), [0.5, 0.5])
            path.write_text('# Chi phí\nMới.', encoding='utf8')
            call_command('ingest_documents', '--local', stdout=StringIO())
            row.refresh_from_db()
            self.assertIsNone(retrieval.semantic_values(row))
            embed.assert_called_once()
