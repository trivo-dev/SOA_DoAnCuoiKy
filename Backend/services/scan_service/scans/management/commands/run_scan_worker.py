import signal
import time
from contextlib import contextmanager
from datetime import date
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone

from scans.categories import suggest_category
from scans.models import ScanJob
from scans.ocr import recognize_receipt
from scans.parser import parse_receipt_text
from soa_common.messaging import publish


class ScanTimeout(TimeoutError):
    pass


@contextmanager
def _time_limit(seconds):
    if not hasattr(signal, 'SIGALRM'):
        yield
        return
    previous = signal.getsignal(signal.SIGALRM)

    def timeout_handler(_signum, _frame):
        raise ScanTimeout(f'OCR quá thời gian {seconds} giây.')

    signal.signal(signal.SIGALRM, timeout_handler)
    signal.alarm(seconds)
    try:
        yield
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)


def _claim_job():
    with transaction.atomic():
        job = (
            ScanJob.objects.select_for_update(skip_locked=True)
            .filter(status=ScanJob.Status.QUEUED)
            .order_by('created_at', 'id')
            .first()
        )
        if job is None:
            return None
        job.status = ScanJob.Status.PROCESSING
        job.error = ''
        job.save(update_fields=['status', 'error', 'updated_at'])
        return job.pk


def _process_job(job_id):
    job = ScanJob.objects.get(pk=job_id)
    image_path = (Path(settings.RECEIPT_MEDIA_ROOT) / Path(*Path(job.image_key).parts)).resolve()
    media_root = Path(settings.RECEIPT_MEDIA_ROOT).resolve()
    if media_root not in image_path.parents or not image_path.is_file():
        raise FileNotFoundError('Ảnh hóa đơn không còn trong receipt-service.')

    with _time_limit(settings.SCAN_TIMEOUT_SECONDS):
        parsed = parse_receipt_text(recognize_receipt(image_path))

    category_slug, category_confidence = suggest_category(job.user_id, parsed['merchant'], parsed['raw_text'])
    parsed['confidence']['category'] = round(category_confidence, 3)
    if category_confidence < 0.65:
        parsed['needs_review'].append('category')

    with transaction.atomic():
        job = ScanJob.objects.select_for_update().get(pk=job_id)
        job.status = ScanJob.Status.COMPLETED
        job.merchant = parsed['merchant']
        job.total_amount = parsed['total_amount']
        job.spent_at = date.fromisoformat(parsed['spent_at']) if parsed['spent_at'] else None
        job.category_slug = category_slug
        job.confidence = parsed['confidence']
        job.needs_review = parsed['needs_review']
        job.raw_text = parsed['raw_text']
        job.error = ''
        job.finished_at = timezone.now()
        job.save()
        publish(
            'scan.completed',
            {
                'scan_id': job.pk,
                'receipt_id': job.receipt_id,
                'merchant': job.merchant,
                'total': job.total_amount,
                'spent_at': job.spent_at.isoformat() if job.spent_at else None,
                'category_slug': job.category_slug,
                'needs_review': job.needs_review,
            },
            user_id=job.user_id,
        )


def _fail_job(job_id, error):
    with transaction.atomic():
        job = ScanJob.objects.select_for_update().get(pk=job_id)
        job.status = ScanJob.Status.FAILED
        job.error = str(error)[:500] or 'Không đọc được hóa đơn.'
        job.finished_at = timezone.now()
        job.save()
        publish(
            'scan.failed',
            {'scan_id': job.pk, 'receipt_id': job.receipt_id, 'reason': job.error},
            user_id=job.user_id,
        )


class Command(BaseCommand):
    help = 'Fetch queued receipt images and process them with Vietnamese PaddleOCR.'

    def add_arguments(self, parser):
        parser.add_argument('--once', action='store_true', help='Process at most one queued job, then exit.')
        parser.add_argument('--poll-seconds', type=float, default=1.0)

    def handle(self, *args, **options):
        once = options['once']
        poll_seconds = max(0.1, options['poll_seconds'])
        self.stdout.write('Scan worker started; OCR timeout is %s seconds.' % settings.SCAN_TIMEOUT_SECONDS)
        while True:
            job_id = _claim_job()
            if job_id is None:
                if once:
                    return
                time.sleep(poll_seconds)
                continue
            try:
                _process_job(job_id)
            except Exception as error:  # A bad image or OCR error must not stop the worker loop.
                _fail_job(job_id, error)
                self.stderr.write(self.style.ERROR(f'Scan job {job_id} failed: {error}'))
            else:
                self.stdout.write(self.style.SUCCESS(f'Scan job {job_id} completed.'))
            if once:
                return
