from django.urls import include, path
from rest_framework.routers import DefaultRouter
from wallets.views import IncomeView, TransferView, WalletViewSet

router = DefaultRouter()
router.register('wallets', WalletViewSet, basename='wallet')
urlpatterns = [
    path('', include(router.urls)),
    path('incomes/', IncomeView.as_view()),
    path('incomes/<int:pk>/', IncomeView.as_view()),
    path('transfers/', TransferView.as_view()),
]
