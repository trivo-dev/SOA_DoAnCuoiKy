"""Dùng HTTP giả lập, bao gồm lỗi tạm thời, lỗi vĩnh viễn và hết thời gian."""
import time
from unittest.mock import Mock, patch

import requests
from django.test import TestCase, override_settings

from chat import gemini, lexical, rag
from chat.responses import UNAVAILABLE
from chat.tests import add_chunk


@override_settings(GEMINI_API_KEY='test', RAG_PIPELINE_MODE='modular', RAG_RETRIEVAL_MODE='lexical_only',
                   RAG_ENABLE_FALLBACK=True, RAG_MAX_RETRIES=2)
class FallbackTests(TestCase):
    def setUp(self):
        self.row = add_chunk('Lãi kép', [])
        self.row.content = 'Lãi kép tính cả trên phần lãi đã tích lũy.'
        self.row.embedding_model = lexical.MODEL
        self.row.embedding = lexical.document_vector(self.row)
        self.row.save()
        self.trace = {}
        http = patch('chat.gemini.requests.post', side_effect=AssertionError('network forbidden'))
        self.post = http.start()
        self.addCleanup(http.stop)
        timer = patch('chat.gemini.time.sleep')
        self.sleep = timer.start()
        self.addCleanup(timer.stop)

    def ask(self, question='lai kep la gi'):
        return rag.answer_question(question, trace=self.trace, use_cache=False)

    def test_local_routes_never_touch_retriever_or_ai(self):
        with self.assertNumQueries(0), patch('chat.retrieval.retrieve') as retrieve, patch('chat.prompts.build') as build:
            for q in ('xin chao', 'cam on ban', 'Bạn có thể làm gì?', 'Thời tiết hôm nay thế nào?', 'Giúp tôi với'):
                self.assertEqual(self.ask(q)['sources'], [])
                self.assertFalse(self.trace['embedding_called'] or self.trace['generation_called'])
            self.assertEqual(self.trace['answerability_status'], 'NEED_CLARIFICATION')
        retrieve.assert_not_called()
        build.assert_not_called()
        self.post.assert_not_called()

    def test_unrelated_vs_insufficient(self):
        self.assertFalse(self.ask('sương khói')['sources'])
        self.assertEqual(self.trace['answerability_status'], 'NO_RELEVANT_DOCUMENT')
        for q in ('Lãi suất ngân hàng Vietcombank hôm nay là bao nhiêu?', 'Giá Bitcoin hôm nay bao nhiêu?'):
            self.assertFalse(self.ask(q)['sources'])
            self.assertEqual(self.trace['answerability_status'], 'INSUFFICIENT_CONTEXT')
        self.post.assert_not_called()

    def test_partial_definition_is_not_evidence(self):
        self.assertEqual(self.ask('Lãi kép liên tục là gì?')['sources'], [])
        self.assertEqual(self.trace['answerability_status'], 'INSUFFICIENT_CONTEXT')
        self.post.assert_not_called()

    def test_invalid_response_does_not_leak_provider_body(self):
        self.post.side_effect = [Mock(status_code=200, **{'json.return_value': {'error': 'body ignored'}})]
        result = self.ask()
        self.assertIn(self.row.content, result['answer'])
        self.assertNotIn('Trích từ tài liệu', result['answer'])
        self.assertNotIn('body ignored', str(result))
        self.assertEqual(self.trace['generation_calls'], 1)

    def test_disabled_quote_propagates_existing_service_error(self):
        self.post.side_effect = [Mock(status_code=401)]
        with self.settings(RAG_ENABLE_FALLBACK=False), self.assertRaises(gemini.GeminiError):
            self.ask()

    def test_retry_transient_then_quote(self):
        failures = [Mock(status_code=code, headers={}) for code in (429, 500, 502, 503, 504)]
        for error in [*failures, requests.Timeout(), requests.ConnectionError()]:
            with self.subTest(error=error):
                self.sleep.reset_mock()
                self.post.side_effect = [error] * 3
                result = self.ask()
                self.assertIn(self.row.content, result['answer'])
                self.assertTrue(result['answer'].startswith('AI đang tạm gián đoạn.'))
                self.assertNotIn('Trích từ tài liệu', result['answer'])
                self.assertEqual(result['sources'][0]['source'], self.row.source)
                self.assertEqual(self.trace['generation_calls'], 3)
                self.assertEqual(self.sleep.call_count, 2)

    def test_retry_after(self):
        self.post.side_effect = [Mock(status_code=429, headers={'Retry-After': '120'})]
        self.ask()
        self.sleep.assert_not_called()
        self.post.side_effect = [Mock(status_code=503, headers={'Retry-After': '2'}),
                                 Mock(status_code=200, **{'json.return_value': {
                                     'candidates': [{'content': {'parts': [{'text': 'Đã phục hồi.'}]}}]}})]
        self.assertEqual(self.ask()['answer'], 'Đã phục hồi.')
        self.sleep.assert_called_once_with(2)
        self.assertFalse(self.trace['fallback_used'])

    def test_no_retry_on_config_error_or_expired_deadline(self):
        for code in (400, 401, 403):
            self.post.side_effect = [Mock(status_code=code)]
            self.ask()
            self.assertEqual(self.trace['generation_calls'], 1)
        with self.assertRaises(gemini.GeminiBusy):
            gemini.retry(self.post, time.monotonic() - 1, 5, 2)
        self.sleep.assert_not_called()

    @override_settings(GEMINI_API_KEY='')
    def test_missing_key(self):
        with patch('chat.prompts.build') as build:
            result = self.ask()
        self.assertIn(self.row.content, result['answer'])
        self.post.assert_not_called()
        build.assert_not_called()

    @override_settings(RAG_RETRIEVAL_MODE='hybrid', EMBEDDING_MODEL='test-embedding')
    def test_semantic_service_failure_without_lexical_matches(self):
        add_chunk('Ví', [1, 0], 1)
        self.post.side_effect = requests.Timeout()
        self.assertEqual(self.ask('bầu trời')['answer'], UNAVAILABLE)
        self.assertEqual(self.trace['retrieval_mode'], 'lexical_only')
        self.assertFalse(self.trace['generation_called'])
