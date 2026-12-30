import 'package:flutter/material.dart';

class ChibiAiMascot extends StatelessWidget {
  const ChibiAiMascot({super.key});

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(size: Size(46, 46), painter: _ChibiAiPainter());
  }
}

class _ChibiAiPainter extends CustomPainter {
  const _ChibiAiPainter();

  static const _hair = Color(0xFF56352F);
  static const _skin = Color(0xFFFFD9C2);
  static const _shirt = Color(0xFFD64933);
  static const _blush = Color(0xFFE98B83);
  static const _ink = Color(0xFF302923);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 46;
    canvas.save();
    canvas.scale(scale);

    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Anten nhỏ gắn với huy hiệu lấp lánh để gợi đây là trợ lý AI.
    stroke
      ..color = _shirt
      ..strokeWidth = 2.1;
    canvas.drawLine(const Offset(23, 8), const Offset(23, 3.5), stroke);
    fill.color = const Color(0xFFFFC85A);
    canvas.drawCircle(const Offset(23, 3.5), 2.5, fill);
    fill.color = Colors.white;
    canvas.drawCircle(const Offset(22.2, 2.8), 0.7, fill);

    // Thân áo nhỏ phía sau khuôn mặt.
    fill.color = _shirt;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(6, 32, 34, 18), const Radius.circular(10)), fill);
    fill.color = const Color(0xFFFFF4E9);
    canvas.drawCircle(const Offset(23, 40), 2.1, fill);
    fill.color = const Color(0xFFFFC85A);
    canvas.drawCircle(const Offset(23, 40), 0.9, fill);

    // Tóc phía sau, tai và khuôn mặt.
    fill.color = _hair;
    canvas.drawCircle(const Offset(23, 23), 18, fill);
    fill.color = _skin;
    canvas.drawCircle(const Offset(7.5, 25), 3.4, fill);
    canvas.drawCircle(const Offset(38.5, 25), 3.4, fill);
    canvas.drawOval(const Rect.fromLTWH(9, 10, 28, 31), fill);

    // Mái tóc cong, chừa phần trán thoáng để gương mặt sáng và dễ thương.
    fill.color = _hair;
    final fringe = Path()
      ..moveTo(9, 24)
      ..cubicTo(8, 14, 13, 7, 22, 7)
      ..cubicTo(31, 6, 38, 13, 37, 23)
      ..cubicTo(34, 20, 32, 18, 30, 15)
      ..cubicTo(27, 19, 23, 20, 19, 17)
      ..cubicTo(17, 21, 13, 23, 9, 24)
      ..close();
    canvas.drawPath(fringe, fill);

    // Mắt long lanh và má hồng.
    fill.color = _ink;
    canvas.drawOval(const Rect.fromLTWH(16, 25, 3.2, 4.3), fill);
    canvas.drawOval(const Rect.fromLTWH(27, 25, 3.2, 4.3), fill);
    fill.color = Colors.white;
    canvas.drawCircle(const Offset(17.2, 26), 0.8, fill);
    canvas.drawCircle(const Offset(28.2, 26), 0.8, fill);
    fill.color = _blush.withValues(alpha: 0.68);
    canvas.drawOval(const Rect.fromLTWH(12.5, 29, 5, 2.2), fill);
    canvas.drawOval(const Rect.fromLTWH(29, 29, 5, 2.2), fill);

    // Nụ cười cong.
    stroke
      ..color = const Color(0xFF9A5147)
      ..strokeWidth = 1.4;
    final smile = Path()
      ..moveTo(21, 31)
      ..quadraticBezierTo(23, 33, 25, 31);
    canvas.drawPath(smile, stroke);

    // Kẹp tóc hình sao.
    fill.color = const Color(0xFFFFC85A);
    final star = Path()
      ..moveTo(34, 11)
      ..lineTo(35.1, 13.3)
      ..lineTo(37.6, 13.6)
      ..lineTo(35.8, 15.3)
      ..lineTo(36.2, 17.8)
      ..lineTo(34, 16.6)
      ..lineTo(31.8, 17.8)
      ..lineTo(32.2, 15.3)
      ..lineTo(30.4, 13.6)
      ..lineTo(32.9, 13.3)
      ..close();
    canvas.drawPath(star, fill);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChibiAiPainter oldDelegate) => false;
}
