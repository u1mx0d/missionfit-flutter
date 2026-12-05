import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Kalori kartındaki dairesel ilerleme halkası (-90° başlar, yuvarlak uçlu).
class CalorieRingPainter extends CustomPainter {
  const CalorieRingPainter({
    required this.fill,
    required this.trackColor,
    required this.fillColor,
    this.strokeWidth = 12.0,
  });

  /// 0..1 doluluk oranı.
  final double fill;
  final Color trackColor;
  final Color fillColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final clamped = fill.clamp(0.0, 1.0);
    if (clamped <= 0) return;

    final arcPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * clamped, false, arcPaint);
  }

  @override
  bool shouldRepaint(CalorieRingPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeWidth != strokeWidth;
}
