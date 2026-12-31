"""Đánh giá Top 1, Top K của kho TF-IDF chạy trong Docker mà không gọi Gemini."""
import argparse
import json
import subprocess
import sys
import unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUTSIDE = (
    'xin chao', 'xin chào', 'giá vé máy bay', 'ngày mai có mưa không', 'Cách trồng cây',
    'lái xe ô tô', 'bóng đá', 'lịch thi đấu bóng đá', 'mua vé tàu ở đâu', 'phim chiếu rạp',
    'Python lập trình thế nào?', 'thời tiết hôm nay', 'cách nấu phở', 'gợi ý quán ăn Đà Nẵng',
    'học lái xe', 'tỉ số bóng đá hôm nay', 'giá vàng hôm nay', 'mã giảm giá vé tàu',
    'cách chăm sóc da', 'thoi tiet hom nay',
)

SEARCH = """
import json, statistics, sys, time
from unittest.mock import patch
from django.conf import settings
from django.db import reset_queries
from django.test import override_settings
from chat import rag, lexical
queries, benchmark = json.load(sys.stdin)
rows = rag.DocumentChunk.objects.all()
if not rows.exists() or rows.exclude(embedding_model=lexical.MODEL).exists():
    raise SystemExit('Cần kho TF-IDF đầy đủ. Kiểm tra ingest_documents --local.')
with override_settings(RAG_RETRIEVAL_MODE='lexical_only'), patch.object(
    rag.gemini, 'embed', side_effect=RuntimeError('Gemini embed bị chặn')
), patch.object(
    rag.gemini, 'generate', side_effect=RuntimeError('Gemini generate bị chặn')
):
    hits = [[chunk.source for chunk in rag.search(q)] for q in queries]
    if benchmark:
        times = []
        for _ in range(5):
            reset_queries()
            for q in queries:
                start = time.perf_counter()
                rag.search(q)
                times.append(1000 * (time.perf_counter() - start))
        print(f'{len(times)} searches (ms): mean={statistics.mean(times):.2f}, '
              f'median={statistics.median(times):.2f}, p95={statistics.quantiles(times, n=20)[18]:.2f}',
              file=sys.stderr)
print(json.dumps([rows.count(), settings.RAG_TOP_K, settings.RAG_LOCAL_MIN_SCORE, hits]))
"""


def unaccent(text):
    text = text.replace('đ', 'd').replace('Đ', 'D')
    return ''.join(c for c in unicodedata.normalize('NFD', text) if not unicodedata.combining(c))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--extended', action='store_true')
    parser.add_argument('--benchmark', action='store_true')
    args = parser.parse_args()
    cases = json.loads((HERE / 'cases.json').read_text(encoding='utf-8'))
    if not cases or len({case['id'] for case in cases}) != len(cases):
        raise ValueError('Bộ đề trống hoặc ID trùng.')
    groups = {
        'Gốc': [c['question'] for c in cases],
        'Không dấu': [unaccent(c['question']) for c in cases],
    }
    probes = {
        'Lãi kép là gì?': '04_tai_chinh_co_ban/lai_kep.md',
        'lai kep la gi': '04_tai_chinh_co_ban/lai_kep.md',
        'xin chao': None,
        'Mã giảm giá vé tàu dành riêng cho người dùng ExpenseSnap trong tháng tới là gì?': None,
    }
    if args.extended:
        groups['Một phần dấu'] = [
            ' '.join(unaccent(word) if i % 2 else word for i, word in enumerate(q.split()))
            for q in groups['Gốc']
        ]
        groups['In hoa'] = [q.upper() for q in groups['Gốc']]
        groups['Dư khoảng trắng'] = ['   '.join(q.split()) for q in groups['Gốc']]
        for q in OUTSIDE:
            probes.setdefault(q, None)
    queries = [q for group in groups.values() for q in group] + list(probes)
    result = subprocess.run(
        ['docker', 'compose', 'exec', '-T', 'rag-service', 'python', 'manage.py',
         'shell', '-v', '0', '-c', SEARCH],
        cwd=HERE.parents[2], input=json.dumps([queries, args.benchmark]), stdout=subprocess.PIPE,
        encoding='utf-8', check=True, timeout=90,
    )
    count, k, threshold, hits = json.loads(result.stdout)
    if len(hits) != len(queries):
        raise ValueError('Thiếu kết quả từ rag-service.')
    answers = iter(hits)
    print(f'TF-IDF | {count} đoạn | K={k} | ngưỡng={threshold}')
    failures = 0
    for name, questions in groups.items():
        first = found = 0
        for case, question in zip(cases, questions):
            sources = next(answers)
            expected = case['source']
            rank = sources.index(expected) + 1 if expected in sources else None
            first += rank == 1
            found += rank is not None
            if rank != 1:
                print(f"FAIL {case['id']} | {question} | cần {expected}, nhận {sources}")
        failures += len(cases) - first
        print(f'{name} | Top 1: {first}/{len(cases)} | Top {k}: {found}/{len(cases)}')
    for question, expected in probes.items():
        sources = next(answers)
        best = sources[0] if sources else None
        failures += best != expected
        print('PASS' if best == expected else 'FAIL', question, '->', best or 'rỗng')
    print(f'Tổng: {len(queries)-failures}/{len(queries)} đạt, {failures} lỗi.')
    return int(bool(failures))


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        print(f'Không chạy được kiểm thử: {exc}', file=sys.stderr)
        sys.exit(2)
