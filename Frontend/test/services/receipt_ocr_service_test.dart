import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/receipt_ocr_service.dart';

void main() {
  group('ReceiptOcrService.parseTransactionDateLines', () {
    test('parses Vietnamese day-first dates and two-digit years', () {
      expect(ReceiptOcrService.parseTransactionDateLines(['Ngày mua hàng: 23/12/2026']), DateTime(2026, 12, 23));
      expect(ReceiptOcrService.parseTransactionDateLines(['Ngày thanh toán: 23-12-26']), DateTime(2026, 12, 23));
    });

    test('parses year-first and named month dates', () {
      expect(ReceiptOcrService.parseTransactionDateLines(['Transaction date: 2026-12-23']), DateTime(2026, 12, 23));
      expect(
        ReceiptOcrService.parseTransactionDateLines(['Ngày mua: 23 tháng Mười Hai năm 2026']),
        DateTime(2026, 12, 23),
      );
      expect(ReceiptOcrService.parseTransactionDateLines(['23 tháng 12 năm 2026']), DateTime(2026, 12, 23));
      expect(ReceiptOcrService.parseTransactionDateLines(['December 23, 2026']), DateTime(2026, 12, 23));
    });

    test('prefers purchase date over invoice issue date and ignores expiry', () {
      expect(
        ReceiptOcrService.parseTransactionDateLines([
          'Ngày xuất hóa đơn: 22/12/2026',
          'Ngày mua hàng: 23/12/2026',
          'Hạn sử dụng: 23/12/2028',
        ]),
        DateTime(2026, 12, 23),
      );
      expect(
        ReceiptOcrService.parseTransactionDateLines(['Invoice date: 22/12/2026', 'Date/time: 23/12/2026']),
        DateTime(2026, 12, 23),
      );
    });

    test('leaves conflicting transaction dates and invalid dates unset', () {
      expect(
        ReceiptOcrService.parseTransactionDateLines(['Ngày mua: 23/12/2026', 'Ngày thanh toán: 24/12/2026']),
        isNull,
      );
      expect(ReceiptOcrService.parseTransactionDateLines(['Ngày: 32/13/2026']), isNull);
      expect(ReceiptOcrService.parseTransactionDateLines(['Hạn bảo hành: 23/12/2026']), isNull);
      expect(ReceiptOcrService.parseTransactionDateLines(['Không có ngày trên hóa đơn']), isNull);
    });
  });
}
