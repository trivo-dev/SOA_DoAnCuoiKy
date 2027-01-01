"""Phản hồi có nguồn và các câu trả lời cục bộ của Snapie."""
from chat.answer_text import clean_answer, context_text
from chat.routing import Intent

NO_INFORMATION_ANSWER = (
    'Mình chưa có thông tin về câu hỏi này. Bạn có thể hỏi về quản lý chi tiêu, tiết kiệm '
    'hoặc cách sử dụng ExpenseSnap.'
)
UNAVAILABLE = 'Dịch vụ trả lời AI đang tạm thời gián đoạn. Bạn vui lòng thử lại sau nhé.'
PERSONAL_UNAVAILABLE = 'Mình chưa thể đọc dữ liệu tài khoản cho yêu cầu này. Bạn có thể kiểm tra trong Giao dịch hoặc Ví của tôi.'
LOCAL = {
    Intent.GREETING: 'Xin chào! Mình là Snapie, trợ lý tài chính của ExpenseSnap. Hôm nay mình có thể giúp gì cho bạn?',
    Intent.OUT_OF_DOMAIN: NO_INFORMATION_ANSWER,
    Intent.AMBIGUOUS_QUERY: 'Bạn muốn hỏi cụ thể về khoản chi, ngân sách, tiết kiệm hay cách dùng ExpenseSnap?',
    'thanks': 'Không có gì! Bạn cần Snapie hỗ trợ thêm gì không?',
    'bye': 'Tạm biệt, hẹn gặp lại bạn nhé!',
    'identity': 'Mình là Snapie, trợ lý tài chính của ExpenseSnap.',
    'help': 'Mình có thể hướng dẫn dùng ExpenseSnap, quản lý chi tiêu, lập ngân sách và tiết kiệm.',
    'health': 'Mình vẫn ổn, cảm ơn bạn! Hôm nay bạn muốn tìm hiểu điều gì?',
}


def response(answer, chunks=()):
    sources = {}
    for chunk in chunks:
        sources.setdefault(chunk.source, {'title': chunk.title, 'source': chunk.source})
    return {'answer': answer, 'sources': list(sources.values())}


def excerpt(chunk, *, missing_key=False):
    body = clean_answer(context_text(chunk))
    if not body:
        return response(UNAVAILABLE)
    if len(body) > 480:
        body = body[:480].rsplit(' ', 1)[0] + '…'
    label = '[Dữ liệu mẫu] ' if missing_key else 'AI đang tạm gián đoạn.\n'
    return response(label + body, [chunk])
