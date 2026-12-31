"""So sánh hai pipeline trên cùng PostgreSQL. Chặn mạng và thay riêng bước sinh."""
import argparse
import json
import statistics
import subprocess
from pathlib import Path

from test_query_router import A, DATA, G, K, O, P, S
from chat.lexical import normalize

HERE = Path(__file__).resolve().parent
RUN = """
import json, sys, logging
from unittest.mock import patch
from django.test import override_settings
from django.db import reset_queries
from chat import rag, lexical, responses
from chat.routing import Intent
questions, repeat = json.load(sys.stdin)
logging.disable(logging.INFO)
rows = rag.DocumentChunk.objects.all()
if not rows.exists() or rows.exclude(embedding_model=lexical.MODEL).exists():
    raise SystemExit('Cần kho TF-IDF cục bộ.')
out = {'classic': [], 'modular': []}
def blocked(*args, **kwargs):
    raise AssertionError('Outbound request blocked')
with patch('requests.sessions.Session.request', blocked), patch('chat.gemini._post', blocked), patch(
    'chat.gemini.generate', return_value='[MOCK]'
), override_settings(GEMINI_API_KEY='test', RAG_RETRIEVAL_MODE='lexical_only', RAG_ENABLE_ROUTER=True, RAG_TOP_K=4):
    for i in range(repeat):
        for mode in (('classic', 'modular') if i%2==0 else ('modular', 'classic')):
            reset_queries()
            with override_settings(RAG_PIPELINE_MODE=mode):
                for question in questions:
                    trace = {}
                    answer = rag.answer_question(question, use_cache=False, trace=trace)
                    trace['sources'] = [s['source'] for s in answer['sources']]
                    # Đo hành vi qua câu trả lời, kể cả khi classic chưa có bộ định tuyến.
                    text = answer['answer']
                    trace['reply_group'] = next(
                        (key.value if isinstance(key, Intent) else 'SMALL_TALK'
                         for key, template in responses.LOCAL.items() if text == template),
                        'gap' if text == rag.GAP else 'other',
                    )
                    out[mode].append(trace)
print(json.dumps(out))
"""


def dataset():
    cases = json.loads((HERE / 'cases.json').read_text(encoding='utf8'))
    samples = [(q, label, None) for q, label in DATA]
    samples.extend((c['question'], K, c['source']) for c in cases)
    samples.extend((q, K, 'gap') for q in [
        'Giá Bitcoin hôm nay bao nhiêu?', 'Lãi suất ngân hàng Vietcombank hôm nay là bao nhiêu?',
    ])
    return samples


def percent(n, total):
    return f'{100*n/total:.2f}%' if total else 'N/A'


def report(mode, samples, records, repeat):
    counts = {'tp': 0, 'fp': 0, 'tn': 0, 'fn': 0}
    ranks, intents, fallbacks, failures = [], [], [], []
    for (q, label, target), row in zip(samples, records):
        intent = row['detected_intent']
        predicted = intent == O
        counts[('t' if predicted == (label == O) else 'f') + ('p' if predicted else 'n')] += 1
        intents.append(intent == label)
        if mode == 'modular' and intent != label:
            failures.append(f'intent {q} -> {intent} (expected {label.value})')
        if target and target != 'gap':
            hits = row['sources']
            rank = hits.index(target) + 1 if target in hits else 0
            ranks.append(rank)
            if rank != 1:
                failures.append(f'source {q} -> {hits[:1]} (rank={rank})')
        if label in (G, S, A, O) or target == 'gap':
            acceptable = {'gap', O.value} if target == 'gap' else {label.value}
            ok = not row['generation_called'] and not row['sources'] and row['reply_group'] in acceptable
            fallbacks.append(ok)
            if mode == 'modular' and not ok:
                failures.append(f'local {q} -> {row["selected_route"]}')
    print(mode, len(samples), 'questions,', repeat, 'runs')
    print('Top1', ranks.count(1), '/', len(ranks), 'Hit@4', sum(bool(r) for r in ranks),
          'MRR', round(statistics.mean(1/r if r else 0 for r in ranks), 4))
    if mode == 'modular':
        tp, fp, tn, fn = (counts[k] for k in ('tp', 'fp', 'tn', 'fn'))
        print('Intent', sum(intents), '/', len(intents), percent(sum(intents), len(intents)))
        print('OOD', counts, 'P/R/F1/FPR', percent(tp, tp+fp), percent(tp, tp+fn),
              percent(2*tp, 2*tp+fp+fn), percent(fp, fp+tn))
        for intent in (G, S, K, P, O, A):
            subset = [value for value, (_, label, _) in zip(intents, samples) if label == intent]
            print(intent.value, sum(subset), '/', len(subset))
    else:
        print('Intent/OOD classifier N/A')
    print('Local handling', sum(fallbacks), '/', len(fallbacks))
    ms = [r['total_latency_ms'] for r in records]
    print('Mean/P50/P95 ms', *[round(v, 3) for v in (
        statistics.mean(ms), statistics.median(ms), statistics.quantiles(ms, n=20)[18])])
    calls = [sum(r[key] for r in records)/repeat for key in ('embedding_calls', 'generation_calls')]
    print('Embedding / mocked generation per round', *calls)
    for failure in failures:
        print('MISS', failure)
    return sum(calls)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--holdout', action='store_true')
    parser.add_argument('--repeat', type=int, default=3, choices=range(1, 11))
    args = parser.parse_args()
    samples = dataset()
    if args.holdout:
        from holdout import HOLDOUT
        if {normalize(q) for q, *_ in HOLDOUT}.intersection(normalize(q) for q, *_ in samples):
            raise ValueError('Có câu trùng giữa holdout và tập phát triển.')
        samples = HOLDOUT
    payload = json.dumps([[q for q, *_ in samples], args.repeat])
    raw = subprocess.check_output(
        ['docker', 'compose', 'exec', '-T', '-e', 'GEMINI_API_KEY=', 'rag-service',
         'python', 'manage.py', 'shell', '-v', '0', '-c', RUN],
        encoding='utf8', input=payload, cwd=HERE.parents[2], timeout=180,
    )
    calls = {}
    for mode, records in json.loads(raw).items():
        if len(records) != len(samples)*args.repeat:
            raise ValueError('Thiếu kết quả')
        calls[mode] = report(mode, samples, records, args.repeat)
    print('Mock call reduction', percent(calls['classic']-calls['modular'], calls['classic']))


if __name__ == '__main__':
    main()
