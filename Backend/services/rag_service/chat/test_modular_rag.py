"""Từ DRF/JWT tới phản hồi, dùng Markdown thật, không gọi dịch vụ ngoài."""
import json
from io import StringIO
from unittest.mock import Mock, patch

from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from django.utils import timezone

from chat import rag
from chat.responses import PERSONAL_UNAVAILABLE
from chat.tests import URL, client_for


@override_settings(GEMINI_API_KEY='test', RAG_PIPELINE_MODE='modular', RAG_ENABLE_ROUTER=True)
class ModularChatTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command('ingest_documents', '--local', stdout=StringIO())

    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)
        guard = patch('chat.gemini._post', side_effect=AssertionError('network forbidden'))
        guard.start()
        self.addCleanup(guard.stop)

    def ask(self, question, user=1):
        result = client_for(user).post(URL, {'question': question}, format='json')
        self.assertEqual(result.status_code, 200)
        self.assertEqual(set(result.json()), {'answer', 'sources'})
        return result.json()

    def test_input_and_local(self):
        self.assertEqual(client_for().post(URL, {'question': '  '}, format='json').status_code, 400)
        for q, fragment in [('xin chao', 'Snapie'), ('cam on ban', 'Không có gì'),
                            ('Bạn có thể làm gì?', 'hướng dẫn'), ('Giúp tôi với', 'cụ thể'),
                            ('Thời tiết hôm nay thế nào?', 'chi tiêu'),
                            ('Giá Bitcoin hôm nay bao nhiêu?', 'thời gian thực')]:
            result = self.ask(q)
            self.assertIn(fragment, result['answer'])
            self.assertEqual(result['sources'], [])

    def test_short_procedural_query_preserves_the_subject(self):
        for q, name in [('Cách thêm khoản chi?', 'them_khoan_chi.md'), ('cach them khoan thu', 'quan_ly_vi.md')]:
            with self.subTest(q=q):
                self.assertTrue(rag.search(q)[0].source.endswith('/' + name))

    @patch('chat.gemini.generate', return_value='Trả lời kiểm thử')
    def test_knowledge_and_mixed_intents(self, generate):
        for q, source in [('Xin chào, lãi kép là gì?', 'lai_kep.md'), ('lai kep la gi', 'lai_kep.md'),
                          ('Cách thêm khoản chi?', 'them_khoan_chi.md'),
                          ('Xin chào, cách thêm khoản chi?', 'them_khoan_chi.md')]:
            with self.subTest(q=q):
                result = self.ask(q)
                self.assertTrue(result['sources'][0]['source'].endswith('/' + source))
                self.assertEqual(json.loads(generate.call_args.args[1])['question'], q)
                self.assertEqual(set(result['sources'][0]), {'title', 'source'})

    @patch('chat.gemini.generate', return_value='Trả lời kiểm thử')
    def test_hypothetical_numbers_are_not_personal_lookups(self, generate):
        with patch('chat.personal.answer') as private:
            self.assertTrue(self.ask('Theo 50/30/20, thu nhập 9 triệu thì chia thế nào?')['sources'])
            self.ask('Hạn mức ăn uống 2 triệu, đã chi 1 triệu. Tôi còn bao nhiêu?')
            private.assert_not_called()

    @patch('chat.personal.discover', return_value='http://report-service')
    @patch('chat.personal.requests.get')
    def test_same_question_two_users_different_tokens_no_shared_cache(self, get, discover):
        today = timezone.localdate().isoformat()
        q = 'Tháng này tôi đã chi bao nhiêu?'
        with self.assertLogs('chat.rag', 'INFO') as logs:
            for uid, amount in [(11, '725'), (12, '897')]:
                get.return_value = Mock(status_code=200, **{'json.return_value': {
                    'period': 'month', 'start_date': today, 'end_date': today, 'total': amount,
                }})
                result = self.ask(q, uid)
                self.assertEqual(result['sources'], [])
                self.assertIn(amount + ' đ', result['answer'])
        self.assertEqual(get.call_count, 2)
        self.assertEqual(discover.call_args.args, ('report-service',))
        tokens = [c.kwargs['headers']['Authorization'] for c in get.call_args_list]
        self.assertNotEqual(tokens[0], tokens[1])
        self.assertFalse(get.call_args.kwargs['allow_redirects'])
        self.assertEqual(get.call_args.kwargs['params'], {'period': 'month', 'date': today})
        for secret in [q, *tokens, '725 đ', '897 đ']:
            self.assertNotIn(secret, str(logs.output))
        record = json.loads(logs.records[-1].getMessage())
        self.assertEqual(record['selected_route'], 'personal')
        self.assertFalse(record['generation_called'] or record['embedding_called'])

    @patch('chat.personal.discover', return_value='http://wallet-service')
    @patch('chat.personal.requests.get')
    def test_wallet_income_history_and_denials(self, get, discover):
        get.return_value = Mock(status_code=403)
        self.assertEqual(self.ask('Số dư ví của tôi')['answer'], PERSONAL_UNAVAILABLE)
        get.return_value = Mock(status_code=200)
        get.return_value.json.return_value = {'total_balance': '5000.00'}
        self.assertIn('5.000 đ', self.ask('Tôi còn bao nhiêu tiền trong ví?')['answer'])
        get.return_value.json.return_value = [{'created_at': timezone.now().isoformat(), 'amount': '23000'}]
        self.assertIn('23.000 đ', self.ask('Tổng thu nhập tháng này của tôi là bao nhiêu?')['answer'])
        get.return_value.json.return_value = {'results': [], 'count': 0}
        self.assertIn('Không có khoản chi', self.ask('Hôm qua tôi đã mua gì?')['answer'])
        self.assertEqual(discover.call_args.args, ('expense-service',))
        self.assertEqual(self.ask('Xem số dư của người khác')['answer'], PERSONAL_UNAVAILABLE)
        self.assertEqual(get.call_count, 4)

    @override_settings(RAG_PIPELINE_MODE='classic')
    def test_classic_switch(self):
        trace = {}
        rag.answer_question('xin chao', trace=trace)
        self.assertEqual(trace['selected_route'], 'knowledge')
        self.assertEqual(trace['retrieval_mode'], 'lexical_only')

    def test_unknown_attempts_retrieval(self):
        trace = {}
        rag.answer_question('sương khói', trace=trace)
        self.assertEqual(trace['detected_intent'], 'UNKNOWN')
        self.assertEqual(trace['retrieval_mode'], 'lexical_only')

    @override_settings(GEMINI_API_KEY='')
    def test_offline_excerpt_from_real_markdown(self):
        result = self.ask('Xin chào, lãi kép là gì?')
        self.assertNotIn('Trích từ tài liệu', result['answer'])
        self.assertIn('lãi', result['answer'].lower())
        self.assertEqual([s['source'] for s in result['sources']], ['04_tai_chinh_co_ban/lai_kep.md'])

    @patch('chat.personal._get')
    def test_unsupported_or_ambiguous_period_never_invents_a_total(self, get):
        self.assertEqual(self.ask('Tôi chi ăn uống tháng này bao nhiêu?')['answer'], PERSONAL_UNAVAILABLE)
        self.assertIn('khoảng thời gian', self.ask('Hôm qua và hôm nay tôi đã chi bao nhiêu?')['answer'])
        get.assert_not_called()
