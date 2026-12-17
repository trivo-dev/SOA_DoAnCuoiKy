class ExpenseCategory {
  const ExpenseCategory({
    required this.id,
    required this.name,
    required this.slug,
    this.icon = '',
    this.color = '#7A736B',
  });

  final int id;
  final String name;
  final String slug;
  final String icon;
  final String color;

  factory ExpenseCategory.fromJson(Map<String, dynamic> json) => ExpenseCategory(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    slug: json['slug'] as String? ?? '',
    icon: json['icon'] as String? ?? '',
    color: json['color'] as String? ?? '#7A736B',
  );
}

class ExpenseEntry {
  const ExpenseEntry({
    required this.id,
    required this.walletId,
    required this.categoryId,
    required this.categoryName,
    required this.amount,
    required this.spentAt,
    required this.status,
    this.merchant = '',
    this.note = '',
    this.receiptImagePath = '',
    this.pendingAction = '',
    this.rejectionReason = '',
    this.lastOperationError = '',
  });

  final int id;
  final int walletId;
  final int categoryId;
  final String categoryName;
  final int amount;
  final DateTime spentAt;
  final String status;
  final String merchant;
  final String note;
  final String receiptImagePath;
  final String pendingAction;
  final String rejectionReason;
  final String lastOperationError;

  bool get isPending => status == 'pending' || pendingAction.isNotEmpty;
  bool get isEditable => (status == 'completed' || status == 'rejected') && pendingAction.isEmpty;

  factory ExpenseEntry.fromJson(Map<String, dynamic> json) => ExpenseEntry(
    id: (json['id'] as num).toInt(),
    walletId: (json['wallet_id'] as num).toInt(),
    categoryId: (json['category'] as num).toInt(),
    categoryName: json['category_name'] as String? ?? '',
    amount: (json['amount'] as num).toInt(),
    spentAt: DateTime.parse(json['spent_at'] as String),
    status: json['status'] as String? ?? 'pending',
    merchant: json['merchant'] as String? ?? '',
    note: json['note'] as String? ?? '',
    receiptImagePath: json['receipt_image_path'] as String? ?? '',
    pendingAction: json['pending_action'] as String? ?? '',
    rejectionReason: json['rejection_reason'] as String? ?? '',
    lastOperationError: json['last_operation_error'] as String? ?? '',
  );
}

class WalletChoice {
  const WalletChoice({required this.id, required this.name, required this.balance, this.isArchived = false});

  final int id;
  final String name;
  final int balance;
  final bool isArchived;

  factory WalletChoice.fromJson(Map<String, dynamic> json) => WalletChoice(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? 'Ví ${json['id']}',
    balance: (json['balance'] as num?)?.toInt() ?? 0,
    isArchived: json['is_archived'] == true || json['archived'] == true || json['archived_at'] != null,
  );
}

class ExpensePage {
  const ExpensePage({required this.items, required this.count, required this.page, required this.hasNext});

  final List<ExpenseEntry> items;
  final int count;
  final int page;
  final bool hasNext;
}
