from django.urls import path
from rest_framework.routers import DefaultRouter

from reports.views import BudgetViewSet, SummaryView

router = DefaultRouter()
router.register('budgets', BudgetViewSet, basename='budget')

urlpatterns = [
    *router.urls,
    path('summary/', SummaryView.as_view(), name='summary'),
    path('summary/daily/', SummaryView.as_view(), {'forced_period': 'day'}, name='summary-daily'),
]
