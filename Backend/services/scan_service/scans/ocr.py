"""Small, CPU-only OCR adapter; only receipt text lines and confidence are returned."""

import csv
import io
import subprocess
from collections import defaultdict

from PIL import Image, ImageOps

MAX_IMAGE_DIMENSION = 2400


def _prepare_image(image_path):
    with Image.open(image_path) as source:
        image = ImageOps.exif_transpose(source).convert('L')
        image.thumbnail((MAX_IMAGE_DIMENSION, MAX_IMAGE_DIMENSION), Image.Resampling.LANCZOS)
        image = ImageOps.autocontrast(image)
        buffer = io.BytesIO()
        image.save(buffer, format='PNG', optimize=True)
        return buffer.getvalue()


def recognize_receipt(image_path, timeout=60):
    """Run one Tesseract pass without downloading models or retaining OCR output."""
    result = subprocess.run(
        # Automatic page segmentation works better than treating a photographed
        # receipt as one uniform text block (PSM 6), especially when the bill is
        # small in the camera frame or contains QR codes and barcodes.
        ['tesseract', 'stdin', 'stdout', '-l', 'vie+eng', '--psm', '3', 'tsv'],
        input=_prepare_image(image_path),
        capture_output=True,
        check=True,
        timeout=timeout,
    )
    reader = csv.DictReader(io.StringIO(result.stdout.decode('utf-8', errors='replace')), delimiter='\t')
    grouped = defaultdict(list)
    for word in reader:
        text = (word.get('text') or '').strip()
        if not text:
            continue
        try:
            confidence = max(0.0, min(1.0, float(word.get('conf', -1)) / 100))
        except (TypeError, ValueError):
            confidence = 0.0
        line_key = tuple(word.get(field, '') for field in ('page_num', 'block_num', 'par_num', 'line_num'))
        try:
            left = int(word.get('left', 0))
        except (TypeError, ValueError):
            left = 0
        grouped[line_key].append((left, text, confidence))

    lines = []
    for words in grouped.values():
        words.sort(key=lambda item: item[0])
        lines.append({
            'text': ' '.join(word[1] for word in words),
            'score': sum(word[2] for word in words) / len(words),
        })
    return lines
