import shutil
import tempfile
from pathlib import Path
from unittest import skipUnless

from django.test import SimpleTestCase
from django.urls import reverse
from PIL import Image, ImageDraw, ImageFont
from rest_framework import status
from rest_framework.test import APITestCase
from rest_framework_simplejwt.tokens import AccessToken

from scans.models import ScanJob
from scans.ocr import recognize_receipt
from scans.parser import parse_receipt_text


class ScanHistoryApiTests(APITestCase):
    def test_list_returns_only_the_signed_in_users_scan_jobs(self):
        own = ScanJob.objects.create(user_id=7, receipt_id=21, image_key='receipts/7/one.jpg', status='completed', total_amount=60567)
        ScanJob.objects.create(user_id=8, receipt_id=22, image_key='receipts/8/two.jpg', status='failed')
        token = AccessToken()
        token['user_id'] = 7
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {token}')

        response = self.client.get(reverse('scan-list'))

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual([row['id'] for row in response.data], [own.pk])
        self.assertEqual(response.data[0]['total_amount'], 60567)


class ReceiptTotalParserTests(SimpleTestCase):
    def test_parses_total_from_long_supermarket_receipt(self):
        parsed = parse_receipt_text([
            {'text': 'SL: 20', 'score': 0.93},
            {'text': 'TỔNG CỘNG 567,938', 'score': 0.91},
            {'text': 'Ticket 313008291', 'score': 0.99},
        ])
        self.assertEqual(parsed['total_amount'], 567938)
        self.assertEqual(parsed['needs_review'], [])

    def test_parses_total_from_restaurant_receipt(self):
        parsed = parse_receipt_text([{'text': 'TỔNG CỘNG: 95.000', 'score': 0.88}])
        self.assertEqual(parsed['total_amount'], 95000)

    def test_prefers_amount_due_over_subtotal(self):
        parsed = parse_receipt_text([
            {'text': 'Tổng cộng 79.000', 'score': 0.95},
            {'text': 'Còn phải thu', 'score': 0.95},
            {'text': '60.567đ', 'score': 0.95},
        ])
        self.assertEqual(parsed['total_amount'], 60567)

    def test_reads_amount_on_line_after_total_label(self):
        parsed = parse_receipt_text([
            {'text': 'Tổng thanh toán', 'score': 0.9},
            {'text': '60.567đ', 'score': 0.87},
        ])
        self.assertEqual(parsed['total_amount'], 60567)

    def test_does_not_guess_from_items_or_identifiers(self):
        parsed = parse_receipt_text([
            {'text': 'PHIN DEN 25.000', 'score': 0.99},
            {'text': 'Ticket 313008291', 'score': 0.99},
        ])
        self.assertIsNone(parsed['total_amount'])
        self.assertEqual(parsed['needs_review'], ['total_amount'])

    def test_does_not_read_first_item_from_thanh_tien_column_header(self):
        parsed = parse_receipt_text([
            {'text': 'SAN PHAM   THANH TIEN (VND)', 'score': 0.99},
            {'text': 'BANH SNACK 10.900', 'score': 0.99},
            {'text': '8% 1 Hop x 10.900 10.900', 'score': 0.99},
        ])
        self.assertIsNone(parsed['total_amount'])

    def test_low_confidence_requires_review(self):
        parsed = parse_receipt_text([{'text': 'Tổng thanh toán 95.000', 'score': 0.4}])
        self.assertEqual(parsed['total_amount'], 95000)
        self.assertEqual(parsed['needs_review'], ['total_amount'])


@skipUnless(shutil.which('tesseract'), 'Tesseract is installed in the OCR worker image.')
class TesseractSmokeTests(SimpleTestCase):
    def test_extracts_total_from_a_receipt_like_image(self):
        image = Image.new('RGB', (1200, 260), 'white')
        draw = ImageDraw.Draw(image)
        draw.text((30, 85), 'TONG THANH TOAN 60.567', fill='black', font=ImageFont.load_default(size=72))
        with tempfile.TemporaryDirectory() as directory:
            image_path = Path(directory) / 'receipt.png'
            image.save(image_path)
            parsed = parse_receipt_text(recognize_receipt(image_path))
        self.assertEqual(parsed['total_amount'], 60567)

