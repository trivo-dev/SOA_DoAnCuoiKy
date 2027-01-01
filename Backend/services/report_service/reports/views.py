from datetime import date

from django.db import transaction
from django.utils import timezone
from rest_framework import viewsets
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from rest_framework.views import APIView

from reports.aggregation import carry_forward_total_budget, check_budget_alerts, summary_for
from reports.models import Budget, BudgetAlertSent
from reports.serializers import BudgetSerializer, SummarySerializer


class SummaryView(APIView):
    def get(self, request, forced_period=None):
        period = forced_period or request.query_params.get('period', 'month')
        if period not in {'day', 'week', 'month', 'year'}:
            raise ValidationError({'period': 'Chỉ nhận day, week, month hoặc year.'})
        try:
            selected_day = date.fromisoformat(request.query_params.get('date', timezone.localdate().isoformat()))
        except ValueError as error:
            raise ValidationError({'date': 'Ngày phải theo định dạng YYYY-MM-DD.'}) from error
        result = summary_for(request.user.id, period, selected_day)
        return Response(SummarySerializer(result).data)


class BudgetViewSet(viewsets.ModelViewSet):
    serializer_class = BudgetSerializer

    def get_queryset(self):
        queryset = Budget.objects.filter(user_id=self.request.user.id)
        month = self.request.query_params.get('month')
        if month:
            try:
                first_day = date.fromisoformat(f'{month}-01') if len(month) == 7 else date.fromisoformat(month)
            except ValueError as error:
                raise ValidationError({'month': 'Tháng phải theo định dạng YYYY-MM.'}) from error
            with transaction.atomic():
                budget, created = carry_forward_total_budget(
                    self.request.user.id,
                    first_day.replace(day=1),
                )
                if created:
                    check_budget_alerts(budget.user_id, new={'day': budget.month})
            queryset = queryset.filter(month=first_day.replace(day=1))
        return queryset

    def perform_create(self, serializer):
        with transaction.atomic():
            budget = serializer.save(user_id=self.request.user.id)
            check_budget_alerts(budget.user_id, new={'day': budget.month})

    def perform_update(self, serializer):
        with transaction.atomic():
            budget = serializer.save()
            BudgetAlertSent.objects.filter(budget=budget).delete()
            check_budget_alerts(budget.user_id, new={'day': budget.month})
