import 'package:image_picker/image_picker.dart';

import 'receipt.dart';

class ScanJob {
  const ScanJob({
    required this.id,
    required this.receiptId,
    required this.status,
    this.saveTracking = false,
    this.merchant = '',
    required this.totalAmount,
    required this.confidence,
    required this.needsReview,
    required this.error,
  });

  final int id;
  final int receiptId;
  final String status;
  final bool saveTracking;
  final String merchant;
  final int? totalAmount;
  final Map<String, double> confidence;
  final List<String> needsReview;
  final String error;

  bool get isCompleted => status == 'completed';

  factory ScanJob.fromJson(Map<String, dynamic> json) {
    final rawConfidence = json['confidence'] as Map<String, dynamic>? ?? const {};
    final confidence = <String, double>{};
    for (final entry in rawConfidence.entries) {
      if (entry.value is num) confidence[entry.key] = (entry.value as num).toDouble();
    }
    return ScanJob(
      id: json['id'] as int,
      receiptId: json['receipt_id'] as int,
      status: json['status'] as String? ?? 'queued',
      saveTracking: json['save_tracking'] as bool? ?? false,
      merchant: json['merchant'] as String? ?? '',
      totalAmount: (json['total_amount'] as num?)?.toInt(),
      confidence: confidence,
      needsReview: (json['needs_review'] as List<dynamic>? ?? const []).cast<String>(),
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
