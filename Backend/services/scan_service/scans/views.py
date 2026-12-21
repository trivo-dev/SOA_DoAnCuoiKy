from django.db import transaction
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import APIException
from rest_framework.response import Response

from scans.models import ScanJob
from scans.receipt_access import get_receipt_image_key
from scans.serializers import ScanCreateSerializer, ScanFeedbackSerializer, ScanJobSerializer


class ScanConflict(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_detail = 'Chỉ có thể gửi phản hồi cho job OCR đã hoàn tất.'
    default_code = 'scan_not_completed'


class ScanJobViewSet(mixins.ListModelMixin, viewsets.GenericViewSet):
    serializer_class = ScanJobSerializer

    def get_queryset(self):
        return ScanJob.objects.filter(user_id=self.request.user.id)

    def list(self, request, *args, **kwargs):
        return super().list(request, *args, **kwargs)

    def create(self, request):
        serializer = ScanCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        receipt_id = serializer.validated_data['receipt_id']
        image_key = get_receipt_image_key(
            receipt_id,
            request.user.id,
            request.headers.get('Authorization', ''),
        )
        job = ScanJob.objects.create(
            user_id=request.user.id,
            receipt_id=receipt_id,
            image_key=image_key,
            save_tracking=True,
        )
        return Response(ScanJobSerializer(job).data, status=status.HTTP_202_ACCEPTED)

    def retrieve(self, request, pk=None):
        job = self.get_object()
        return Response(ScanJobSerializer(job).data)

    @action(detail=True, methods=['post'])
    def feedback(self, request, pk=None):
        job = self.get_object()
        if job.status not in (ScanJob.Status.COMPLETED, ScanJob.Status.FAILED):
            raise ScanConflict()
        serializer = ScanFeedbackSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        changes = serializer.validated_data
        with transaction.atomic():
            if 'total_amount' in changes:
                job.total_amount = changes['total_amount']
            job.needs_review = [field for field in job.needs_review if field != 'total_amount']
            job.save()
        return Response(ScanJobSerializer(job).data)
