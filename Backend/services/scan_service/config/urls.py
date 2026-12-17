from django.urls import include, path

from scans.urls import urlpatterns as scan_urlpatterns
from soa_common.views import common_urlpatterns

urlpatterns = [
    path('api/', include(scan_urlpatterns)),
    *common_urlpatterns,
]
