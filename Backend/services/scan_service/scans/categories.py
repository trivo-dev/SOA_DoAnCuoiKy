import re
import unicodedata

from django.db.models import F
from django.utils import timezone

from scans.models import MerchantCategory

KEYWORD_CATEGORIES = {
    'food': ('pho', 'restaurant', 'cafe', 'ca phe', 'coffee', 'bakery', 'bep', 'food', 'com ', 'quan an'),
    'transport': ('grab', 'taxi', 'xang', 'petrol', 'parking', 'giu xe', 'bus', 'xe buyt', 'be group'),
    'shopping': ('shopee', 'lazada', 'tiki', 'mall', 'supermarket', 'siêu thi', 'shop', 'store', 'uniqlo'),
    'bills': ('electric', 'evn', 'nuoc sach', 'internet', 'vien thong', 'hoa don', 'telecom', 'viettel'),
    'entertainment': ('cinema', 'lotte cinema', 'cgv', 'netflix', 'karaoke', 'movie', 'game'),
    'health': ('pharmacy', 'nha thuoc', 'benh vien', 'clinic', 'medical', 'pharmacity', 'long chau'),
}


def normalize_merchant(value):
    folded = unicodedata.normalize('NFKD', value or '')
    ascii_value = ''.join(char for char in folded if not unicodedata.combining(char)).lower()
    return re.sub(r'[^a-z0-9]+', ' ', ascii_value).strip()[:180]


def suggest_category(user_id, merchant, raw_text):
    key = normalize_merchant(merchant)
    if key:
        learned = MerchantCategory.objects.filter(user_id=user_id, merchant_key=key).order_by('-usage_count').first()
        if learned:
            return learned.category_slug, 0.95

    searchable = normalize_merchant(f'{merchant} {" ".join(raw_text or [])}')
    for category_slug, keywords in KEYWORD_CATEGORIES.items():
        if any(normalize_merchant(keyword) in searchable for keyword in keywords):
            return category_slug, 0.72
    return 'other', 0.3


def learn_merchant_category(user_id, merchant, category_slug):
    key = normalize_merchant(merchant)
    if not key or not category_slug:
        return
    entry, created = MerchantCategory.objects.get_or_create(
        user_id=user_id,
        merchant_key=key,
        defaults={'merchant_name': merchant[:160], 'category_slug': category_slug},
    )
    if not created:
        MerchantCategory.objects.filter(pk=entry.pk).update(
            merchant_name=merchant[:160],
            category_slug=category_slug,
            usage_count=F('usage_count') + 1,
            updated_at=timezone.now(),
        )
