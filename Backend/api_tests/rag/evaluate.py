"""Đánh giá câu trả lời từ gateway. Không nạp bộ câu hỏi vào knowledge/."""

import argparse
import json
import os
import re
import subprocess
import time
import unicodedata
from collections import Counter
from datetime import datetime
from pathlib import Path
from urllib.parse import urlsplit

import requests

HERE = Path(__file__).resolve().parent
KNOWLEDGE = HERE.parents[1] / 'services' / 'rag_service' / 'knowledge'
LOCAL_GATEWAY = 'http://127.0.0.1:8000'
PROBE = 'Mã giảm giá vé tàu dành riêng cho người dùng ExpenseSnap trong tháng tới là gì?'
SAMPLE = '[Dữ liệu mẫu]'


def read_cases():
    cases = json.loads((HERE / 'cases.json').read_text(encoding='utf-8'))
    if len({c['id'] for c in cases}) != 20 or sorted(Counter(c['topic'] for c in cases).values()) != [4] * 5:
        raise ValueError('Cần 20 ID khác nhau và 4 câu cho mỗi chủ đề.')
    for case in cases:
        if not (KNOWLEDGE / case['source']).is_file() or not case['keywords']:
            raise ValueError(f"Nguồn hoặc từ khóa không hợp lệ cho {case['id']}")
    return cases


def connection(local):
    if local:
        # Cùng cách phát access token như chat/tests.py, chỉ dùng cho gateway Docker trên máy.
        command = (
            'from rest_framework_simplejwt.tokens import AccessToken; '
            'from secrets import randbelow; t=AccessToken(); '
            "t['user_id']=str(900000+randbelow(90000)); print(str(t))"
        )
        token = subprocess.check_output(
            ['docker', 'compose', 'exec', '-T', 'rag-service', 'python', 'manage.py',
             'shell', '-v', '0', '-c', command],
            cwd=HERE.parents[2], text=True, timeout=30,
        ).strip()
        return LOCAL_GATEWAY, token
    base = os.environ.get('GATEWAY_URL', '').rstrip('/')
    token = os.environ.get('RAG_TOKEN', '').strip()
    url = urlsplit(base)
    if url.scheme != 'https' or not url.hostname or url.username or url.query or url.fragment or not token:
        raise SystemExit('Đặt GATEWAY_URL (HTTPS) và RAG_TOKEN cho bản deploy, hoặc chạy với --local.')
    return base, token


def ask(session, endpoint, question):
    for attempt in range(3):
        try:
            response = session.post(endpoint, json={'question': question}, timeout=(5, 30), allow_redirects=False)
        except requests.RequestException as exc:
            return 0, {}, type(exc).__name__
        if response.status_code == 429 and attempt < 2:
            delay = response.headers.get('Retry-After', '61')
            time.sleep(min(120, int(delay) + 1) if delay.isdigit() else 61)
            continue
        if response.status_code != 200:
            return response.status_code, {}, f'HTTP {response.status_code}'
        try:
            data = response.json()
        except ValueError:
            return 200, {}, 'JSON không hợp lệ'
        if not isinstance(data, dict) or not isinstance(data.get('answer'), str) or not data['answer'].strip():
            return 200, {}, 'Thiếu answer'
        sources = data.get('sources')
        if not isinstance(sources, list) or not all(
            isinstance(s, dict) and all(isinstance(s.get(k), str) and s[k].strip() for k in ('source', 'title'))
            for s in sources
        ):
            return 200, {}, 'Sai cấu trúc sources'
        return 200, data, ''


def normalize(text):
    text = unicodedata.normalize('NFC', text).lower().replace('*', '')
    text = re.sub(r'(?<=\d)[.,\s](?=\d{3}(?:\D|$))', '', text)
    return ' '.join(text.split()).replace(' %', '%')


def evaluate(case, response):
    status, data, error = response
    answer = data.get('answer', '').strip()
    sources = data.get('sources', [])
    sample = answer.startswith(SAMPLE)
    problems = [error] if error else []
    if sample:
        problems.append('Dữ liệu mẫu')
    if answer.startswith('AI đang tạm gián đoạn. Trích từ tài liệu'):
        problems.append('Trích dẫn dự phòng, chưa có câu trả lời từ Gemini')
    body = normalize(answer.split('Nguồn tham khảo', 1)[0])
    matched = any(s['source'] == case.get('source') for s in sources)
    if not error and 'source' in case:
        if not matched:
            problems.append('Sai hoặc thiếu nguồn')
        missing = [group for group in case['keywords'] if not any(
            re.search(r'(?<!\w)' + re.escape(normalize(term)) + r'(?!\w)', body)
            for term in group.split('|')
        )]
        if missing:
            problems.append('Thiếu ' + ', '.join(missing))
        if 'chưa có thông tin' in body:
            problems.append('Không có câu trả lời')
    elif not error and (sources or 'chưa có thông tin' not in body):
        problems.append('Cần báo chưa có thông tin và trả sources rỗng')
    return {
        **case, 'http': status, 'answer': answer, 'sources': sources, 'sample': sample,
        'source_match': matched, 'result': 'FAIL' if problems else 'PASS', 'problems': problems,
    }


def render_case(row):
    lines = [
        f"### {row['id']} · {row['topic']} · {row['result']}",
        '', row['question'], '', f"**Kỳ vọng** — {row['expected']}",
    ]
    if 'source' in row:
        lines.extend([
            '', '**Từ khóa** — ' + ', '.join(row['keywords']),
            '', f"**Nguồn chuẩn** — [{row['source']}](../../services/rag_service/knowledge/{row['source']})",
        ])
    lines.extend(['', f"**Thực tế** — HTTP {row['http'] or 'không kết nối'}", ''])
    lines.extend(('> ' + line).rstrip() for line in row['answer'].splitlines())
    sources = [f"{s['title']} (`{s['source']}`)" for s in row['sources']]
    lines.extend(['', '**Nguồn API** — ' + (', '.join(sources) or 'Không có')])
    if row['problems']:
        lines.extend(['', '**Lý do** — ' + '. '.join(row['problems'])])
    return '\n'.join(lines)


def report(rows, probe, local):
    count = sum(r['result'] == 'PASS' for r in rows)
    samples = sum(r['sample'] for r in rows)
    matched = sum(r['source_match'] for r in rows)
    http_ok = sum(r['http'] == 200 for r in rows)
    mode = 'Docker local' if local else 'Gateway deploy'
    lines = [
        '# Kết quả kiểm thử ExpenseSnap RAG', '',
        f"{mode} · POST /api/chat/ · {datetime.now().astimezone().isoformat(timespec='seconds')}", '',
        '| Chỉ số | Kết quả |', '| --- | --- |',
        f'| HTTP 200 | {http_ok}/20 |', f'| Có đúng đường dẫn nguồn | {matched}/20 |',
        f'| Phản hồi mẫu | {samples}/20 |', f'| PASS tự động | {count}/20 |',
        f"| Câu ngoài tài liệu, tính riêng | {probe['result']} |", '',
        ('Chưa thể đo accuracy của mô hình vì có phản hồi mẫu hoặc lỗi gọi API.'
         if samples or http_ok != 20 else f'Tỷ lệ đạt tự động {count / 20:.0%}. Cần đối chiếu từng câu với nguồn.'),
        '', 'PASS tự động yêu cầu phản hồi thật, đúng nguồn và đủ nhóm từ khóa. '
        'Dấu | phân cách từ tương đương. Kiểm tra từ khóa không loại trừ được mọi câu trả lời sai hoặc bịa đặt.',
        '', '## Bộ 20 câu', '', *(render_case(r) + '\n' for r in rows),
        '## Kiểm tra ngoài phạm vi tài liệu', '', render_case(probe),
    ]
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--local', action='store_true', help='Dùng gateway Docker cục bộ và JWT kiểm thử tạm thời.')
    parser.add_argument('--output', type=Path, required=True, help='Đường dẫn báo cáo Markdown.')
    args = parser.parse_args()
    cases = read_cases()
    base, token = connection(args.local)
    control = {
        'id': 'CTRL-01', 'topic': 'Thiếu thông tin', 'question': PROBE,
        'expected': 'Trợ lý báo chưa có thông tin, không nêu mã giảm giá và trả sources rỗng.',
    }
    results = []
    with requests.Session() as session:
        session.headers['Authorization'] = f'Bearer {token}'
        for case in [*cases, control]:
            response = ask(session, base + '/api/chat/', case['question'])
            row = evaluate(case, response)
            results.append(row)
            print(row['id'], row['http'], row['result'], *row['problems'], flush=True)
    rows, probe = results[:-1], results[-1]
    args.output.write_text(report(rows, probe, args.local), encoding='utf-8', newline='\n')
    count = sum(row['result'] == 'PASS' for row in rows)
    print(f"PASS {count}/20. Nguồn khớp {sum(r['source_match'] for r in rows)}/20. CTRL-01 {probe['result']}.")
    complete = all(row['http'] == 200 and not row['sample'] for row in rows)
    return 0 if complete and count >= 16 and probe['result'] == 'PASS' else 1


if __name__ == '__main__':
    raise SystemExit(main())
