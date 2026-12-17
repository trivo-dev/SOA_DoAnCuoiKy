import 'package:image_picker/image_picker.dart';

import 'receipt.dart';

class ScanJob {
  const ScanJob({
    required this.id,
    required this.receiptId,
    required this.status,
    required this.merchant,
    required this.totalAmount,
    required this.spentAt,
    required this.categorySlug,
    required this.confidence,
    required this.needsReview,
    required this.rawText,
    required this.error,
  });

  final int id;
  final int receiptId;
  final String status;
  final String merchant;
  final int? totalAmount;
  final DateTime? spentAt;
  final String categorySlug;
  final Map<String, double> confidence;
  final List<String> needsReview;
  final List<String> rawText;
  final String error;

  bool get isCompleted => status == 'completed';

  factory ScanJob.fromJson(Map<String, dynamic> json) {
    final rawConfidence = json['confidence'] as Map<String, dynamic>? ?? const {};
    final confidence = <String, double>{};
    for (final entry in rawConfidence.entries) {
      if (entry.value is num) confidence[entry.key] = (entry.value as num).toDouble();
    }
    final spentAtValue = json['spent_at'] as String?;
    return ScanJob(
      id: json['id'] as int,
      receiptId: json['receipt_id'] as int,
      status: json['status'] as String? ?? 'queued',
      merchant: json['merchant'] as String? ?? '',
      totalAmount: (json['total_amount'] as num?)?.toInt(),
      spentAt: spentAtValue == null ? null : DateTime.tryParse(spentAtValue),
      categorySlug: json['category_slug'] as String? ?? '',
      confidence: confidence,
      needsReview: (json['needs_review'] as List<dynamic>? ?? const []).cast<String>(),
      rawText: (json['raw_text'] as List<dynamic>? ?? const []).cast<String>(),
      error: json['error'] as String? ?? '',
    );
  }
}

class ReceiptScanCapture {
  const ReceiptScanCapture({required this.receipt, required this.scanJob, required this.image});

  final Receipt receipt;
  final ScanJob scanJob;
  final XFile image;
}
