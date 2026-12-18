from django.db import transaction
from rest_framework import status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import APIException
from rest_framework.response import Response

from scans.categories import learn_merchant_category
from scans.models import ScanJob
from scans.receipt_access import get_receipt_image_key
from scans.serializers import ScanCreateSerializer, ScanFeedbackSerializer, ScanJobSerializer


class ScanConflict(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_detail = 'Chỉ có thể gửi phản hồi cho job OCR đã hoàn tất.'
    default_code = 'scan_not_completed'


class ScanJobViewSet(viewsets.GenericViewSet):
    serializer_class = ScanJobSerializer

    def get_queryset(self):
        return ScanJob.objects.filter(user_id=self.request.user.id)

    def create(self, request):
        serializer = ScanCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        receipt_id = serializer.validated_data['receipt_id']
        image_key = get_receipt_image_key(
            receipt_id,
            request.user.id,
            request.headers.get('Authorization', ''),
        )
        job = ScanJob.objects.create(user_id=request.user.id, receipt_id=receipt_id, image_key=image_key)
        return Response(ScanJobSerializer(job).data, status=status.HTTP_202_ACCEPTED)

    def retrieve(self, request, pk=None):
        job = self.get_object()
        return Response(ScanJobSerializer(job).data)

    @action(detail=True, methods=['post'])
    def feedback(self, request, pk=None):
        job = self.get_object()
        if job.status not in (ScanJob.Status.COMPLETED, ScanJob.Status.FAILED):
            raise ScanConflict()
        serializer = ScanFeedbackSerializer(data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        changes = serializer.validated_data
        with transaction.atomic():
            if 'merchant' in changes:
                job.merchant = changes['merchant'].strip()
            if 'total_amount' in changes:
                job.total_amount = changes['total_amount']
            if 'spent_at' in changes:
                job.spent_at = changes['spent_at']
            if 'category_slug' in changes:
                job.category_slug = changes['category_slug']
            reviewed_keys = {
                'merchant': 'merchant',
                'total_amount': 'total_amount',
                'spent_at': 'spent_at',
                'category_slug': 'category',
            }
            job.needs_review = [
                field for field in job.needs_review if not any(changed in changes and field == review_key for changed, review_key in reviewed_keys.items())
            ]
            job.save()
            if 'merchant' in changes or 'category_slug' in changes:
                learn_merchant_category(job.user_id, job.merchant, job.category_slug)
        return Response(ScanJobSerializer(job).data)
