class ReceiptOcrResult {
  const ReceiptOcrResult({this.merchant = '', this.totalAmount, this.transactionDate, this.error = ''});

  final String merchant;
  final int? totalAmount;
  final DateTime? transactionDate;
  final String error;

  bool get hasAnyResult => merchant.isNotEmpty || totalAmount != null || transactionDate != null;
}
