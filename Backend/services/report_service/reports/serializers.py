from rest_framework import serializers

from reports.aggregation import budget_spent
from reports.models import Budget


class BudgetSerializer(serializers.ModelSerializer):
    spent = serializers.SerializerMethodField()
    percentage = serializers.SerializerMethodField()

    def get_spent(self, budget):
        return format(budget_spent(budget), 'f')

    def get_percentage(self, budget):
        return int(budget_spent(budget) * 100 / budget.limit_amount)

    class Meta:
        model = Budget
        fields = ['id', 'month', 'category_id', 'category_name', 'limit_amount', 'spent', 'percentage']
        read_only_fields = ['id', 'spent', 'percentage']

    def validate_month(self, value):
        if value.day != 1:
            raise serializers.ValidationError('month phải là ngày đầu tiên của tháng, ví dụ 2026-12-01.')
        return value

    def validate_limit_amount(self, value):
        if value <= 0:
            raise serializers.ValidationError('Hạn mức phải lớn hơn 0.')
        return value


class DailyTotalSerializer(serializers.Serializer):
    date = serializers.DateField()
    amount = serializers.DecimalField(max_digits=14, decimal_places=2)


class CategoryTotalSerializer(serializers.Serializer):
    category_id = serializers.CharField()
    category_name = serializers.CharField()
    amount = serializers.DecimalField(max_digits=14, decimal_places=2)


class SummarySerializer(serializers.Serializer):
    period = serializers.CharField()
    start_date = serializers.DateField()
    end_date = serializers.DateField()
    total = serializers.DecimalField(max_digits=14, decimal_places=2)
    previous_total = serializers.DecimalField(max_digits=14, decimal_places=2)
    by_category = CategoryTotalSerializer(many=True)
    daily = DailyTotalSerializer(many=True)
