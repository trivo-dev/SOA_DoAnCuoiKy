import logging
from concurrent.futures import ThreadPoolExecutor
from contextvars import copy_context

import requests
from django.conf import settings
from django.http import HttpResponse, JsonResponse
from django.views.decorators.csrf import csrf_exempt
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers, status
from rest_framework.response import Response
from rest_framework.views import APIView

from routing.client import call_service
from soa_common.registry_client import ServiceUnavailable, list_services

logger = logging.getLogger(__name__)

# Header chỉ có ý nghĩa với một kết nối, không được chuyển tiếp nguyên trạng (RFC 9110)
HOP_BY_HOP_HEADERS = {
    'connection', 'keep-alive', 'proxy-authenticate', 'proxy-authorization', 'te', 'trailer',
    'transfer-encoding', 'upgrade', 'content-encoding', 'content-length',
}


def unavailable_response(service_name):
    return JsonResponse(
        {'detail': f'Dịch vụ {service_name} tạm thời không khả dụng. Vui lòng thử lại sau.'},
        status=status.HTTP_503_SERVICE_UNAVAILABLE,
        json_dumps_params={'ensure_ascii': False},
    )


def to_django_response(upstream):
    response = HttpResponse(upstream.content, status=upstream.status_code)
    for name, value in upstream.headers.items():
        if name.lower() not in HOP_BY_HOP_HEADERS:
            response[name] = value
    return response


@csrf_exempt
def proxy(request, service_name):
    """Chuyển tiếp nguyên request tới service sở hữu tiền tố URL (xem GATEWAY_ROUTES)."""
    try:
        upstream = call_service(service_name, request.method, request.get_full_path(), request, request.body)
    except (ServiceUnavailable, requests.RequestException):
        return unavailable_response(service_name)
    return to_django_response(upstream)


class OverviewView(APIView):
    """API tổng hợp cho màn hình chính (Composability, FR-10): gọi song song auth-service và các OVERVIEW_SOURCES.

    Service nào lỗi, quá thời gian hoặc chưa chạy thì phần của nó là null và tên service nằm trong `degraded`
    (NFR-11). Riêng auth-service là bắt buộc: lỗi của nó (401, 503) được trả thẳng cho client.
    """

    @extend_schema(
        responses=inline_serializer(
            'Overview',
            {
                'user': inline_serializer('OverviewUser', {
                    'id': serializers.IntegerField(),
                    'email': serializers.EmailField(),
                    'full_name': serializers.CharField(),
                    'date_joined': serializers.DateTimeField(),
                }),
                'receipts': inline_serializer('OverviewReceipts', {
                    'total': serializers.IntegerField(),
                    'today': serializers.IntegerField(),
                }, allow_null=True),
                'summary': serializers.DictField(allow_null=True),
                'wallets': serializers.DictField(allow_null=True),
                'notifications': inline_serializer('OverviewNotifications', {
                    'unread': serializers.IntegerField(),
                }, allow_null=True),
                'degraded': serializers.ListField(child=serializers.CharField()),
            },
        )
    )
    def get(self, request):
        with ThreadPoolExecutor(max_workers=len(settings.OVERVIEW_SOURCES) + 1) as executor:
            def submit(function, *args):
                # Luồng mới không thừa hưởng contextvars, phải chép sang để giữ X-Request-Id
                return executor.submit(copy_context().run, function, *args)

            profile = submit(self._call, request, 'auth-service', '/api/auth/me/')
            parts = [
                (key, service_name, submit(self._fetch_part, request, service_name, path))
                for key, service_name, path in settings.OVERVIEW_SOURCES
            ]

        try:
            upstream = profile.result()
        except (ServiceUnavailable, requests.RequestException):
            return unavailable_response('auth-service')
        if upstream.status_code != status.HTTP_200_OK:
            # Ví dụ token hết hạn: trả nguyên lỗi của auth-service cho client
            return to_django_response(upstream)

        results = {'user': upstream.json()}
        degraded = []
        for key, service_name, part in parts:
            results[key] = part.result()
            if results[key] is None:
                degraded.append(service_name)
        return Response({**results, 'degraded': degraded})

    @staticmethod
    def _call(request, service_name, path):
        return call_service(service_name, 'GET', path, request, timeout=settings.OVERVIEW_TIMEOUT_SECONDS)

    def _fetch_part(self, request, service_name, path):
        """Dữ liệu JSON của một service, hoặc None khi không lấy được."""
        try:
            upstream = self._call(request, service_name, path)
            upstream.raise_for_status()
            return upstream.json()
        except (ServiceUnavailable, requests.RequestException) as error:
            logger.warning('overview thiếu phần của %s: %r', service_name, error)
            return None


class ServiceCatalogView(APIView):
    """Danh mục service đang hoạt động cùng link hợp đồng OpenAPI của từng service."""

    @extend_schema(responses=inline_serializer('ServiceCatalog', {
        'name': serializers.CharField(),
        'version': serializers.CharField(),
        'description': serializers.CharField(),
        'status': serializers.CharField(),
        'contract_url': serializers.URLField(),
    }, many=True))
    def get(self, request):
        try:
            services = list_services()
        except requests.RequestException:
            return unavailable_response('registry-service')
        fields = ['name', 'version', 'description', 'status', 'contract_url']
        return Response([{field: service[field] for field in fields} for service in services])
