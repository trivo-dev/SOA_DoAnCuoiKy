"""PaddleOCR adapter. Importing this module does not load OCR models into web workers."""

from functools import lru_cache


@lru_cache(maxsize=1)
def _engine():
    from paddleocr import PaddleOCR

    return PaddleOCR(
        lang='vi',
        use_doc_orientation_classify=False,
        use_doc_unwarping=False,
        use_textline_orientation=False,
        device='cpu',
    )


def _result_payload(result):
    if isinstance(result, dict):
        return result.get('res', result)
    payload = getattr(result, 'json', None)
    if callable(payload):
        payload = payload()
    if isinstance(payload, dict):
        return payload.get('res', payload)
    if hasattr(result, 'to_dict'):
        payload = result.to_dict()
        return payload.get('res', payload) if isinstance(payload, dict) else {}
    return {}


def recognize_receipt(image_path):
    records = _engine().predict(str(image_path))
    lines = []
    for record in records:
        payload = _result_payload(record)
        texts = payload.get('rec_texts', [])
        scores = payload.get('rec_scores', [])
        for index, text in enumerate(texts):
            score = scores[index] if index < len(scores) else 0.5
            if hasattr(score, 'item'):
                score = score.item()
            lines.append({'text': str(text), 'score': float(score)})
    return lines
