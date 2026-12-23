import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/receipt_ocr_result.dart';

class ReceiptOcrService {
  static final _datePatterns = <RegExp>[
    RegExp(r'(?<!\d)(\d{4})[./-](\d{1,2})[./-](\d{1,2})(?!\d)'),
    RegExp(r'(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})(?!\d)'),
    RegExp(r'(?<!\d)(\d{1,2})\s+thang\s+(\d{1,2})(?:\s+nam)?\s+(\d{4})(?!\d)'),
    RegExp(
      r'(?<!\d)(\d{1,2})\s+thang\s+(mot|hai|ba|tu|nam|sau|bay|tam|chin|muoi(?:\s+(?:mot|hai))?)(?:\s+nam)?\s+(\d{4})(?!\d)',
    ),
    RegExp(
      r'(?<!\d)(\d{1,2})\s+(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s*,?\s+(\d{4})(?!\d)',
    ),
    RegExp(
      r'(?<!\d)(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+(\d{1,2})(?:st|nd|rd|th)?[,]?\s+(\d{4})(?!\d)',
    ),
  ];
  static const _monthNumbers = <String, int>{
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
    'mot': 1,
    'hai': 2,
    'ba': 3,
    'tu': 4,
    'nam': 5,
    'sau': 6,
    'bay': 7,
    'tam': 8,
    'chin': 9,
    'muoi': 10,
    'muoi mot': 11,
    'muoi hai': 12,
  };
  static final _excludedDateContext = RegExp(
    r'\b(?:han\s*su\s*dung|hsd|het\s*han|exp(?:iry|ires|iration)?(?:\s*date)?|valid\s*until|best\s*before|use\s*by|due\s*date|warranty|bao\s*hanh|giao\s*hang|nhan\s*hang|delivery|printed|printing|ngay\s*in)\b',
  );
  static final _purchaseDateContext = RegExp(
    r'\b(?:ngay\s*mua|mua\s*hang|purchase\s*date|date\s*of\s*purchase|transaction\s*date|date\s*of\s*transaction|sale\s*date|ngay\s*giao\s*dich|giao\s*dich|ngay\s*thanh\s*toan|thanh\s*toan\s*luc|paid\s*at|payment\s*date)\b',
  );
  static final _receiptDateContext = RegExp(
    r'\b(?:ngay(?!\s*(?:lap|xuat|phat\s*hanh|in))\s*(?:gio)?|thoi\s*gian|date|datetime)\b',
  );
  static final _invoiceIssueDateContext = RegExp(
    r'\b(?:ngay\s*(?:lap|xuat\s*hoa\s*don|phat\s*hanh)|invoice\s*date|date\s*of\s*issue|issued\s*on)\b',
  );

  static final _merchantLabel = RegExp(r'\b(?:nha\s*hang|cua\s*hang|store|restaurant|shop)\b');
  static final _money = RegExp(r'(?<!\d)(\d{1,3}(?:[.,\s]\d{3})+|\d{4,12})(?!\d)');
  static final _excludedMerchantLine = RegExp(
    r'\b(?:hoa\s*don|phieu|tong|thanh\s*toan|ngay|gio|ma\s*so|hotline|tax|mst|dia\s*chi|order|ticket|ban\s*so|receipt)\b',
  );

  Future<ReceiptOcrResult> recognize(File image) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return const ReceiptOcrResult(error: 'OCR trên thiết bị hiện hỗ trợ Android và iOS.');
    }
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(image.path));
      final lines = <_ReceiptLine>[];
      for (final block in result.blocks) {
        for (final line in block.lines) {
          lines.add(_ReceiptLine(line.text.trim(), line.boundingBox, line.confidence ?? 0.6));
        }
      }
      lines.sort((a, b) {
        final vertical = a.bounds.top.compareTo(b.bounds.top);
        return vertical == 0 ? a.bounds.left.compareTo(b.bounds.left) : vertical;
      });
      return ReceiptOcrResult(
        merchant: _merchant(lines),
        totalAmount: _total(lines),
        transactionDate: parseTransactionDateLines(lines.map((line) => line.text)),
      );
    } catch (error) {
      return ReceiptOcrResult(error: error.toString());
    } finally {
      await recognizer.close();
    }
  }

  String _merchant(List<_ReceiptLine> lines) {
    if (lines.isEmpty) return '';
    final top = lines.map((line) => line.bounds.top).reduce(math.min);
    final maxY = top + lines.map((line) => line.bounds.height).reduce(math.max) * 8;
    final candidates = lines.where((line) => line.bounds.top <= maxY).toList();
    for (final line in candidates) {
      final text = line.text.replaceAll(RegExp(r'[^\p{L}\p{N}& .-]', unicode: true), '').trim();
      if (text.length < 3 || text.length > 80 || _excludedMerchantLine.hasMatch(_fold(text))) continue;
      if (_money.hasMatch(text) || RegExp(r'\d{2,}').hasMatch(text)) continue;
      if (_merchantLabel.hasMatch(_fold(text)) || text == text.toUpperCase()) return text;
    }
    return '';
  }

  int? _total(List<_ReceiptLine> lines) {
    final candidates = <({int priority, double confidence, int amount})>[];
    for (var i = 0; i < lines.length; i++) {
      final folded = _fold(lines[i].text);
      final priority = _labelPriority(folded);
      if (priority == 0) continue;
      var amount = _lastAmount(lines[i].text);
      var confidence = lines[i].confidence;
      if (amount == null && i + 1 < lines.length && lines[i + 1].bounds.top - lines[i].bounds.top < 100) {
        amount = _lastAmount(lines[i + 1].text);
        confidence = lines[i + 1].confidence;
      }
      if (amount != null) candidates.add((priority: priority, confidence: confidence, amount: amount));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      final confidence = b.confidence.compareTo(a.confidence);
      return confidence == 0 ? b.amount.compareTo(a.amount) : confidence;
    });
    return candidates.first.amount;
  }

  int _labelPriority(String text) {
    if (RegExp(r'\b(?:tong\s*thanh\s*toan|con\s*phai\s*thu|amount\s*due|total\s*due|total\s*payment)\b')
        .hasMatch(text)) {
      return 5;
    }
    if (RegExp(r'\b(?:tong\s*(?:cong|tien)|grand\s*total|total(?:\s*amount)?)\b').hasMatch(text)) return 4;
    if (RegExp(r'\b(?:da\s*thanh\s*toan|thanh\s*toan|thanh\s*tien|payment)\b').hasMatch(text)) return 3;
    return 0;
  }

  int? _lastAmount(String text) {
    final values = <int>[];
    for (final match in _money.allMatches(text)) {
      final digits = match.group(0)!.replaceAll(RegExp(r'\D'), '');
      final value = int.tryParse(digits);
      if (value != null && value >= 1000 && value <= 100000000) values.add(value);
    }
    return values.isEmpty ? null : values.last;
  }

  /// Parses dates from OCR lines. Ambiguous dates at the same priority are
  /// intentionally left for the user to confirm in the expense form.
  static DateTime? parseTransactionDateLines(Iterable<String> rawLines) {
    final lines = rawLines.map(_foldText).toList();
    final candidates = <({int priority, DateTime date})>[];

    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final previous = index > 0 ? lines[index - 1] : '';
      if (_excludedDateContext.hasMatch(line) || _excludedDateContext.hasMatch(previous)) continue;

      var priority = _datePriority(line);
      if (priority == 0 && _purchaseDateContext.hasMatch(previous)) priority = 5;
      if (priority == 0 && _invoiceIssueDateContext.hasMatch(previous)) priority = 3;
      if (priority == 0 && _receiptDateContext.hasMatch(previous)) priority = 4;
      if (priority == 0) priority = 1;

      for (final date in _datesIn(line)) {
        candidates.add((priority: priority, date: date));
      }
    }

    if (candidates.isEmpty) return null;
    final highestPriority = candidates.map((candidate) => candidate.priority).reduce(math.max);
    final dates = candidates
        .where((candidate) => candidate.priority == highestPriority)
        .map((candidate) => candidate.date)
        .toSet();
    return dates.length == 1 ? dates.single : null;
  }

  static int _datePriority(String line) {
    if (_excludedDateContext.hasMatch(line)) return -1;
    if (_purchaseDateContext.hasMatch(line)) return 5;
    if (_invoiceIssueDateContext.hasMatch(line)) return 3;
    if (_receiptDateContext.hasMatch(line)) return 4;
    return 0;
  }

  static List<DateTime> _datesIn(String line) {
    final dates = <DateTime>[];
    for (var patternIndex = 0; patternIndex < _datePatterns.length; patternIndex++) {
      for (final match in _datePatterns[patternIndex].allMatches(line)) {
        int day;
        int month;
        int year;
        if (patternIndex == 0) {
          year = int.parse(match.group(1)!);
          month = int.parse(match.group(2)!);
          day = int.parse(match.group(3)!);
        } else if (patternIndex == 2 || patternIndex == 3) {
          day = int.parse(match.group(1)!);
          month = patternIndex == 2 ? int.parse(match.group(2)!) : _monthNumbers[match.group(2)!]!;
          year = int.parse(match.group(3)!);
        } else if (patternIndex == 4) {
          day = int.parse(match.group(1)!);
          month = _monthNumbers[match.group(2)!]!;
          year = int.parse(match.group(3)!);
        } else if (patternIndex == 5) {
          month = _monthNumbers[match.group(1)!]!;
          day = int.parse(match.group(2)!);
          year = int.parse(match.group(3)!);
        } else {
          day = int.parse(match.group(1)!);
          month = int.parse(match.group(2)!);
          year = int.parse(match.group(3)!);
          if (year < 100) year += year < 70 ? 2000 : 1900;
        }

        final date = _validDate(year, month, day);
        if (date != null) dates.add(date);
      }
    }
    return dates;
  }

  static DateTime? _validDate(int year, int month, int day) {
    if (year < 1900 || year > 2200 || month < 1 || month > 12 || day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) return null;
    return date;
  }

  static String _foldText(String value) {
    const accents = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
    const plain = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    var folded = value.toLowerCase();
    for (var i = 0; i < accents.length; i++) {
      folded = folded.replaceAll(accents[i], plain[i]);
    }
    return folded;
  }

  String _fold(String value) {
    return _foldText(value);
  }
}

class _ReceiptLine {
  const _ReceiptLine(this.text, this.bounds, this.confidence);

  final String text;
  final Rect bounds;
  final double confidence;
}
