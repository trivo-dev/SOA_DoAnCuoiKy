import csv
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError

from scans.ocr import recognize_receipt
from scans.parser import parse_receipt_text


class Command(BaseCommand):
    help = 'Measure exact total-amount accuracy against a private receipt dataset CSV.'

    def add_arguments(self, parser):
        parser.add_argument('--csv', required=True, help='CSV with image_path,expected_total columns.')
        parser.add_argument('--minimum', type=int, default=20, help='Require this many labeled receipt images.')

    def handle(self, *args, **options):
        csv_path = Path(options['csv']).expanduser().resolve()
        if not csv_path.is_file():
            raise CommandError(f'Dataset CSV not found: {csv_path}')
        with csv_path.open('r', encoding='utf-8-sig', newline='') as file:
            rows = list(csv.DictReader(file))
        if len(rows) < options['minimum']:
            raise CommandError(f'Need at least {options["minimum"]} labeled receipt images; got {len(rows)}.')
        if any('image_path' not in row or 'expected_total' not in row for row in rows):
            raise CommandError('CSV columns must include image_path and expected_total.')

        correct = 0
        failures = 0
        for row_number, row in enumerate(rows, start=2):
            image_path = Path(row['image_path']).expanduser()
            if not image_path.is_absolute():
                image_path = (csv_path.parent / image_path).resolve()
            expected = int(row['expected_total'].replace(',', '').replace('.', '').replace(' ', ''))
            predicted = None
            try:
                parsed = parse_receipt_text(recognize_receipt(image_path))
                predicted = parsed['total_amount']
                matched = predicted == expected
            except Exception as error:
                failures += 1
                matched = False
                self.stderr.write(f'Row {row_number}: OCR failed ({error})')
            if matched:
                correct += 1
            else:
                self.stdout.write(f'Row {row_number}: expected={expected}, predicted={predicted}')

        accuracy = 100 * correct / len(rows)
        self.stdout.write(self.style.SUCCESS(
            f'Total amount exact-match accuracy: {correct}/{len(rows)} = {accuracy:.1f}% '
            f'(OCR errors: {failures})'
        ))
