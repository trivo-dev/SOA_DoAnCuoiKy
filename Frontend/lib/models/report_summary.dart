class ReportSummary {
  const ReportSummary({
    required this.period,
    required this.startDate,
    required this.endDate,
    required this.total,
    required this.previousTotal,
    required this.categories,
    required this.daily,
  });

  final String period;
  final DateTime startDate;
  final DateTime endDate;
  final double total;
  final double previousTotal;
  final List<CategorySpending> categories;
  final List<DailySpending> daily;

  factory ReportSummary.fromJson(Map<String, dynamic> json) => ReportSummary(
    period: json['period'] as String,
    startDate: DateTime.parse(json['start_date'] as String),
    endDate: DateTime.parse(json['end_date'] as String),
    total: _number(json['total']),
    previousTotal: _number(json['previous_total']),
    categories: (json['by_category'] as List<dynamic>)
        .map((item) => CategorySpending.fromJson(item as Map<String, dynamic>))
        .toList(),
    daily: (json['daily'] as List<dynamic>)
        .map((item) => DailySpending.fromJson(item as Map<String, dynamic>))
        .toList(),
  );
}

class CategorySpending {
  const CategorySpending({required this.id, required this.name, required this.amount});

  final String id;
  final String name;
  final double amount;

  factory CategorySpending.fromJson(Map<String, dynamic> json) => CategorySpending(
    id: json['category_id'] as String,
    name: json['category_name'] as String,
    amount: _number(json['amount']),
  );
}

class DailySpending {
  const DailySpending({required this.date, required this.amount});

  final DateTime date;
  final double amount;

  factory DailySpending.fromJson(Map<String, dynamic> json) =>
      DailySpending(date: DateTime.parse(json['date'] as String), amount: _number(json['amount']));
}

class MonthlyBudget {
  const MonthlyBudget({
    required this.id,
    required this.month,
    required this.categoryId,
    required this.categoryName,
    required this.limit,
    required this.spent,
    required this.percentage,
  });

  final int id;
  final DateTime month;
  final String categoryId;
  final String categoryName;
  final double limit;
  final double spent;
  final int percentage;

  factory MonthlyBudget.fromJson(Map<String, dynamic> json) => MonthlyBudget(
    id: json['id'] as int,
    month: DateTime.parse(json['month'] as String),
    categoryId: json['category_id'] as String? ?? '',
    categoryName: json['category_name'] as String? ?? '',
    limit: _number(json['limit_amount']),
    spent: _number(json['spent']),
    percentage: json['percentage'] as int? ?? 0,
  );
}

double _number(dynamic value) => value is num ? value.toDouble() : double.parse(value as String);
