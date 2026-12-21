def expense_snapshot(expense):
    return {
        'expense_id': expense.pk,
        'wallet_id': expense.wallet_id,
        'category_id': expense.category_id,
        'category_name': expense.category.name,
        'amount': int(expense.amount),
        'spent_at': expense.spent_at.isoformat() if hasattr(expense.spent_at, 'isoformat') else str(expense.spent_at),
        'merchant': expense.merchant,
        'note': expense.note,
        'receipt_image_path': expense.receipt_image_path,
    }


def event_expense_data(expense):
    return {
        'expense_id': expense.pk,
        'wallet_id': expense.wallet_id,
        'amount': int(expense.amount),
        'spent_at': expense.spent_at.isoformat() if hasattr(expense.spent_at, 'isoformat') else str(expense.spent_at),
    }
