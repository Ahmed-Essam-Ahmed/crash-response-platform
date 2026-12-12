// SafeDrive shield-with-pulse mark (brand/logo-mark.svg), drawn in code so
// the app needs no SVG package.

import 'package:flutter/material.dart';

import '../theme.dart';

class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'SafeDrive',
        image: true,
        child: CustomPaint(size: Size.square(size), painter: _LogoPainter()),
      );
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64, size.height / 64);
    final shield = Path()
      ..moveTo(32, 3)
      ..lineTo(55, 11.5)
      ..lineTo(55, 29.7)
      ..cubicTo(55, 44.3, 45.3, 55.3, 32, 61)
      ..cubicTo(18.7, 55.3, 9, 44.3, 9, 29.7)
      ..lineTo(9, 11.5)
      ..close();
    canvas.drawPath(shield, Paint()..color = AppColors.brand);
    final pulse = Path()
      ..moveTo(15.5, 33.5)
      ..lineTo(24.5, 33.5)
      ..lineTo(28.1, 24)
      ..lineTo(34.3, 43)
      ..lineTo(38.5, 30.5)
      ..lineTo(41.1, 33.5)
      ..lineTo(48.5, 33.5);
    canvas.drawPath(
      pulse,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
