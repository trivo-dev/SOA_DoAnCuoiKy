"""Đề định tuyến độc lập với Django, không cần key. Chạy trực tiếp bằng Python."""
from collections import Counter
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'services/rag_service'))
from chat.routing import Intent, route

G = Intent.GREETING
S = Intent.SMALL_TALK
K = Intent.KNOWLEDGE_QUERY
O = Intent.OUT_OF_DOMAIN
A = Intent.AMBIGUOUS_QUERY
P = Intent.PERSONAL_FINANCE_QUERY

GROUPS = {
    G: [
        'Xin chào', 'xin chao', 'Chào bạn', 'chao ban', 'Hello', 'Hi', 'Alo', 'Chào Snapie',
        'Xin chào Snapie', 'chào buổi sáng', 'CHÀO!', 'chao buoi toi', 'hello Snapie',
        'Hi bạn', 'Alo bạn ơi', 'Xin chào bạn nhé', 'Hey', 'Xin chào trợ lý', 'Snapie ơi', 'good morning',
    ],
    S: [
        'Cảm ơn', 'cam on', 'Thank you', 'Tạm biệt', 'bye', 'Bạn là ai?', 'Bạn có thể làm gì?',
        'Bạn khỏe không?', 'cam on ban', 'Bạn tên là gì?', 'thanks', 'Hẹn gặp lại',
        'Ban co the giup toi gi', 'Snapie là ai?', 'bạn ổn không?',
    ],
    K: [
        'Lãi kép là gì?', 'lai kep la gi', 'Phương pháp 50/30/20 là gì?', 'Cách thêm khoản chi?',
        'Làm thế nào để tiết kiệm tiền?', 'Quỹ dự phòng là gì?', 'Lập ngân sách gia đình',
        'cach xem hoa don', 'Thu nhập là gì?', 'Thế nào là dòng tiền?', 'định nghĩa chi phí vay',
        'Chụp hóa đơn trên ExpenseSnap', 'Cách ghi khoản thu', 'Tạo ví thế nào?', 'Lai suat don',
        'Cách tính hạn mức tuần', 'the tin dung', 'Giao dịch bị từ chối thì sao?', 'OCR là gì?', 'Nên trả nợ lúc nào?',
    ],
    O: [
        'Thời tiết hôm nay thế nào?', 'Ai vô địch World Cup?', 'Hướng dẫn nấu phở.', 'Viết code Java.',
        'Mã giảm giá vé tàu.', 'Kể chuyện cười.', 'Lập trình game', 'nau bun bo', 'Cách trồng cây',
        'Hôm nay có mưa không?', 'Đá bóng đội nào vô địch?', 've may bay', 'Nhiệt độ Hà Nội', 'Cách làm bánh',
        'Viet tho', 'Hãy dịch sang tiếng Anh', 'Các phim hay', 'Lịch thi đấu', 'tu vi', 'cách chăm sóc da',
    ],
    A: [
        'Cái đó là gì?', 'Làm sao vậy?', 'Tôi muốn biết thêm.', 'Giúp tôi với.', 'cai nay la gi',
        'noi them di', 'Cái kia thì sao?', 'Tại sao?', 'Là sao?', 'Giúp mình nhé',
    ],
    P: [
        'Tháng này tôi đã chi bao nhiêu?', 'Tôi còn bao nhiêu tiền trong ví?', 'Hôm qua tôi đã mua gì?',
        'Tổng thu nhập tháng này của tôi là bao nhiêu?', 'so du vi cua toi', 'Hôm nay mình tiêu bao nhiêu?',
        'Tổng chi tuần này', 'Xem giao dịch hôm qua', 'Tháng trước tôi chi bao nhiêu?', 'Tong thu thang nay',
    ],
}
MIXED = [
    ('Xin chào, lãi kép là gì?', K), ('Hello, cách thêm khoản chi?', K),
    ('Chào bạn, tháng này tôi chi bao nhiêu?', P), ('Cảm ơn, vậy quỹ dự phòng là gì?', K),
    ('Hi, hôm nay thời tiết thế nào?', O), ('Lãi kép là gì, cảm ơn bạn', K),
    ('alo bạn, giúp tôi với', A), ('Chào Snapie, bạn là ai?', S),
    ('Cam on, so du vi cua toi', P), ('Hello, ke chuyen cuoi', O),
]
DATA = [(q, label) for label, questions in GROUPS.items() for q in questions] + MIXED


class RouterTests(unittest.TestCase):
    def test_routes(self):
        passed = Counter()
        for q, expected in DATA:
            with self.subTest(question=q):
                actual = route(q).intent
                self.assertEqual(actual, expected)
                passed[actual.value] += 1
        print('Correct', sum(passed.values()), '/', len(DATA), dict(passed))

    def test_original(self):
        q = 'Chào bạn!  Chi 1.500.000đ ngày 20/12/2026, lãi 5 %?'
        result = route(q)
        self.assertEqual(result.original_query, q)
        self.assertEqual(result.normalized_query, 'chi 1500000 d ngay 20/12/2026 lai 5%')
        self.assertNotEqual(route('chi tiêu').intent, G)


if __name__ == '__main__':
    unittest.main()
