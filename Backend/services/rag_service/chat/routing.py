"""Định tuyến cục bộ theo cụm từ, không cần truy cập kho hoặc mạng."""
import re
from dataclasses import dataclass
from enum import Enum

from chat.lexical import _fold, _tokens


class Intent(str, Enum):
    GREETING = 'GREETING'
    SMALL_TALK = 'SMALL_TALK'
    KNOWLEDGE_QUERY = 'KNOWLEDGE_QUERY'
    PERSONAL_FINANCE_QUERY = 'PERSONAL_FINANCE_QUERY'
    OUT_OF_DOMAIN = 'OUT_OF_DOMAIN'
    AMBIGUOUS_QUERY = 'AMBIGUOUS_QUERY'
    UNKNOWN = 'UNKNOWN'


@dataclass(frozen=True)
class Query:
    original_query: str
    normalized_query: str
    focused_query: str
    intent: Intent
    action: str = ''


GREETING = r'(?:(?:xin |kinh )?chao+(?: buoi (?:sang|trua|chieu|toi))?|hello+|hi+|hey|alo+|good (?:morning|afternoon|evening))'
THANKS = r'(?:cam on|cam on rat nhieu|thank you|thanks|thank you very much|thanks a lot)'
ADDRESS = r'(?:ban|snapie|expensesnap|tro ly(?: ai)?|ad|ai)'
SALUTE = rf'(?:{GREETING}|{THANKS})(?: {ADDRESS})?(?: (?:oi|nhe|nha|a|nhieu|rat nhieu))*'
PREFIX = re.compile(rf'^{SALUTE}(?: vay)?(?= |$)')
SUFFIX = re.compile(rf'(?:^| ){SALUTE}$')
SOCIAL = {
    'thanks': rf'(?:(?:toi|minh) )?{THANKS}(?: {ADDRESS})?(?: (?:nhieu|rat nhieu|nhe|nha|a|lam))*',
    'bye': rf'(?:tam biet|hen gap lai|bye(?: bye)?|goodbye|see you)(?: {ADDRESS})?(?: nhe| nha)?',
    'identity': r'(?:(?:ban|snapie|em)(?: ten)? la (?:ai|gi)|ten ban la gi|gioi thieu (?:ban than|ve ban)|who are you)',
    'help': r'(?:(?:ban|snapie) (?:co the |co kha nang )?(?:lam|giup|ho tro|tu van)(?: duoc)?(?: cho)?(?: toi|minh)? (?:gi|nhung gi|ve gi)|ban biet (?:lam )?gi|what can you do)',
    'health': r'(?:(?:hom nay )?(?:ban |snapie )?(?:co )?(?:khoe|on) (?:khong|ko|chua)|how are you)',
}
AMBIGUOUS = re.compile(
    r'(?:(?:cai |dieu |chuyen |phan |thu )?(?:do|nay|kia|no)(?: la gi| thi sao| nhu the nao| la sao)?'
    r'|(?:lam sao|the nao|sao|nhu the nao|tai sao|la sao|roi sao)(?: vay| bay gio)?'
    r'|(?:toi |minh )?(?:muon )?(?:biet|noi|tim hieu|giai thich)(?: ro)? them(?: di| nua)?'
    r'|(?:ban )?(?:giup|ho tro)(?: (?:toi|minh|em))?(?: voi| di| nhe)?|tiep tuc|help|(?:toi|minh) can giup do)'
)
OUTSIDE = re.compile(
    r'\b(?:thoi tiet|nhiet do|mua khong|du bao mua|bong da|world cup|vo dich|tran dau|ty so|ti so|thi dau'
    r'|nau (?:an|pho|bun|com)|cong thuc nau|lam banh|lap trinh|viet (?:ma|code)|python|javascript|java'
    r'|ke (?:chuyen|truyen)|truyen cuoi|viet tho|dich (?:sang|tieng)|phim|bai hat|thu do|cham soc da'
    r'|trong cay|tu vi|xem boi|giai toan|choi game|lai xe|lai giong|cau thu|lam tho|sang tac'
    r'|viet (?:truyen|bai van)|bai tho|bong ro|the thao|ca si|dien vien|cau do|doi tuyen)\b'
)
TRAVEL = re.compile(r'\b(?:ve (?:tau|may bay|xe)|ma giam gia|khuyen mai|dat phong|quan an)\b')
FINANCE = re.compile(
    r'\b(?:lai|tiet kiem|chi tieu|khoan (?:thu|chi|vay)|ngan sach|han muc|thu nhap|dong tien|du no'
    r'|tien|tai chinh|chi phi|the tin dung|ngan hang|quy|hoa don|bien lai|ocr|expensesnap|giao dich'
    r'|muc tieu|tien luong|luong|no|vay|50/30/20|danh muc|so du|vi|bitcoin|ty gia|ti gia|gia vang'
    r'|co phieu|chung khoan|dau tu|bao hiem|trai phieu|thue|nhat ky chi|chi thiet yeu|tra gop'
    r'|de danh|tich luy|du phong|khan cap|thu chi|bien nhan|thanh toan|ghi chep|lai suat)\b'
)
PERIOD = r'(?:hom nay|hom qua|(?:thang|tuan|nam) (?:nay|truoc|qua)|thang \d+|[0-3]?\d/[01]?\d/\d{2,4})'
OWNER = r'(?:toi|minh|em)'
SPEND = r'(?:chi(?: tieu)?|tieu|mua|tra|thanh toan)'


def personal_action(text):
    """Nhận diện yêu cầu về tài khoản, tách khỏi ví dụ tính toán và hướng dẫn."""
    if re.search(r'\b(?:nguoi khac|user|tai khoan khac)\b', text):
        return 'unsupported'
    if re.search(r'\b(?:cach|huong dan|lam sao|lam the nao|vi du|gia su|neu|la gi|nen|tai sao|vi sao)\b', text):
        return ''
    if re.search(r'\b(?:cua ban|cua anh|cua chi|tong thu chi|thu va chi)\b', text):
        return 'unsupported'
    if re.search(r'\b\d+(?:[.,]\d+)? (?:d|vnd|dong|trieu|nghin|ty)\b', text):
        return ''
    owner = re.search(rf'\b{OWNER}\b', text)
    period = re.search(rf'\b{PERIOD}\b', text)
    if re.search(r'\b(?:so du|trong vi|vi (?:cua|con)|con bao nhieu tien)\b', text):
        return 'balance'
    if re.search(r'\b(?:thu nhap|khoan thu|tong thu|da thu|nhan duoc|kiem duoc)\b', text) and (owner or period):
        return 'income'
    if re.search(r'\b(?:giao dich|lich su|mua (?:nhung )?gi|khoan chi nao|chi (?:cho )?(?:nhung )?gi)\b', text) and (owner or period):
        return 'history'
    if (owner or period) and re.search(rf'\b(?:{SPEND}|tong chi|khoan chi)\b', text):
        if re.search(r'\b(?:bao nhieu|het may|tong|lich su|xem|thong ke|nhung gi)\b', text):
            return 'spending'
    return ''


def route(question, enabled=True):
    tokens = _tokens(question)
    text = ' '.join(map(_fold, tokens))

    def result(intent, action=''):
        return Query(question, text, ' '.join(tokens), intent, action)

    if not enabled:
        return result(Intent.UNKNOWN)
    # Chỉ bỏ cụm xã giao trọn từ ở biên, giữ nội dung chính và dấu gốc.
    while text:
        if re.fullmatch(rf'{GREETING}(?: {ADDRESS})?(?: oi| nhe| nha| a)?|{ADDRESS} oi', text):
            return result(Intent.GREETING)
        # Trong câu như "Hi, bạn là ai?", "bạn" là chủ ngữ của câu hỏi.
        social_text = re.sub(rf'^{GREETING} ', '', text, count=1)
        for action, pattern in SOCIAL.items():
            if re.fullmatch(pattern, social_text):
                return result(Intent.SMALL_TALK, action)
        start, end = PREFIX.search(text), SUFFIX.search(text)
        if start:
            tokens = tokens[len(start.group().split()):]
        elif end:
            tokens = tokens[:-len(end.group().split())]
        else:
            break
        text = ' '.join(map(_fold, tokens))
    if not text or AMBIGUOUS.fullmatch(text):
        return result(Intent.AMBIGUOUS_QUERY)
    if OUTSIDE.search(text) or (TRAVEL.search(text) and not re.search(r'\b(?:ghi|them|luu|nhap) (?:khoan |chi )', text)):
        return result(Intent.OUT_OF_DOMAIN)
    action = personal_action(text)
    if action:
        return result(Intent.PERSONAL_FINANCE_QUERY, action)
    return result(Intent.KNOWLEDGE_QUERY if FINANCE.search(text) else Intent.UNKNOWN)
