import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Son 8 haftanın haftalık en iyi değerlerini çizer: bu hafta vurgu rengi, önceki haftalar
/// `mutedColor` %35, veri olmayan hafta 2 dp ince iz; altta yalnız "8 hf önce" / "Bu hafta".
class GoalBarsPainter extends CustomPainter {
  const GoalBarsPainter({
    required this.weekly,
    required this.accentColor,
    required this.mutedColor,
    this.textScaler = TextScaler.noScaling,
  });

  final List<double?> weekly;
  final Color accentColor;
  final Color mutedColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (weekly.isEmpty || size.width <= 0 || size.height <= 0) return;

    const topPad = 4.0;
    final labelHeight = 12.0 * textScaler.scale(1.0) + 8.0;
    final plotTop = topPad;
    final plotBottom = math.max(plotTop + 1.0, size.height - labelHeight);
    final plotHeight = plotBottom - plotTop;

    var maxVal = 0.0;
    for (final v in weekly) {
      if (v != null && v > maxVal) maxVal = v;
    }

    final n = weekly.length;
    const gap = 8.0;
    final barWidth = math.max(4.0, (size.width - gap * (n - 1)) / n);
    final mutedBarColor = mutedColor.withValues(alpha: 0.35);
    final pastPaint = Paint()..color = mutedBarColor;
    final currentPaint = Paint()..color = accentColor;
    final trackPaint = Paint()..color = mutedBarColor;

    for (var i = 0; i < n; i++) {
      final left = i * (barWidth + gap);
      final val = weekly[i];
      if (val == null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, plotBottom - 2.0, barWidth, 2.0),
            const Radius.circular(1.0),
          ),
          trackPaint,
        );
        continue;
      }
      final ratio = maxVal <= 0 ? 0.0 : (val / maxVal).clamp(0.0, 1.0);
      final barHeight = math.max(6.0, ratio * plotHeight);
      final top = plotBottom - barHeight;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, top, barWidth, barHeight),
          topLeft: const Radius.circular(4.0),
          topRight: const Radius.circular(4.0),
          bottomLeft: const Radius.circular(2.0),
          bottomRight: const Radius.circular(2.0),
        ),
        i == n - 1 ? currentPaint : pastPaint,
      );
    }

    final labelStyle = TextStyle(color: mutedColor, fontSize: 12);
    final labelY = plotBottom + 6.0;
    final leftTp = TextPainter(
      text: TextSpan(text: '8 hf önce', style: labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final rightTp = TextPainter(
      text: TextSpan(text: 'Bu hafta', style: labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();

    leftTp.paint(canvas, Offset(0, labelY));
    final rightX = math.max(0.0, size.width - rightTp.width);
    if (rightX >= leftTp.width + 8.0) {
      rightTp.paint(canvas, Offset(rightX, labelY));
    }
  }

  @override
  bool shouldRepaint(GoalBarsPainter oldDelegate) {
    if (oldDelegate.accentColor != accentColor ||
        oldDelegate.mutedColor != mutedColor ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.weekly.length != weekly.length) {
      return true;
    }
    for (var i = 0; i < weekly.length; i++) {
      if (oldDelegate.weekly[i] != weekly[i]) return true;
    }
    return false;
  }
}
