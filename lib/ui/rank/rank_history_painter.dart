import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/date_labels.dart';

const _dayMs = 86400000;

int _epochDay(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ _dayMs;

/// 90 günlük genel rank puan çizgisi: basamak sınırları ince yatay çizgi, vurgu rengi
/// 2,5 dp çizgi, %14 dolgu, son noktada kenarlı 5 dp daire ve altta Türkçe ay adları.
class RankHistoryPainter extends CustomPainter {
  const RankHistoryPainter({
    required this.points,
    required this.accentColor,
    required this.surfaceColor,
    required this.mutedColor,
    required this.borderColor,
    this.textScaler = TextScaler.noScaling,
  });

  final List<({DateTime day, int score})> points;
  final Color accentColor;
  final Color surfaceColor;
  final Color mutedColor;
  final Color borderColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;

    const horizontalPad = 6.0;
    const topPad = 6.0;
    final labelHeight = 12.0 * textScaler.scale(1.0) + 8.0;

    final plotLeft = horizontalPad;
    final plotRight = math.max(plotLeft + 1.0, size.width - horizontalPad);
    final plotWidth = plotRight - plotLeft;
    final plotTop = topPad;
    final plotBottom = math.max(plotTop + 1.0, size.height - labelHeight);
    final plotHeight = plotBottom - plotTop;

    var minScore = points.first.score;
    var maxScore = points.first.score;
    for (final p in points) {
      if (p.score < minScore) minScore = p.score;
      if (p.score > maxScore) maxScore = p.score;
    }

    var yMin = math.max(0.0, (minScore - 40).toDouble());
    var yMax = math.min(1500.0, (maxScore + 40).toDouble());
    if (yMax - yMin < 120.0) {
      final center = ((minScore + maxScore) / 2.0).clamp(60.0, 1440.0);
      yMin = math.max(0.0, center - 60.0);
      yMax = math.min(1500.0, yMin + 120.0);
      if (yMax - yMin < 120.0) {
        yMin = math.max(0.0, yMax - 120.0);
      }
    }
    final ySpan = math.max(1.0, yMax - yMin);

    // Basamak sınırları (her 100 puan) ince yatay çizgi olarak çizilir.
    for (var s = 100; s < 1500; s += 100) {
      if (s <= yMin || s >= yMax) continue;
      final y = plotBottom - ((s - yMin) / ySpan) * plotHeight;
      final isTierBoundary = s % 300 == 0;
      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotRight, y),
        Paint()
          ..color = isTierBoundary
              ? mutedColor.withValues(alpha: 0.35)
              : borderColor.withValues(alpha: 0.75)
          ..strokeWidth = isTierBoundary ? 1.2 : 0.8,
      );
    }

    double yForScore(int score) => plotBottom - ((score - yMin) / ySpan) * plotHeight;

    if (points.length == 1) {
      final dot = Offset(plotLeft + plotWidth / 2, yForScore(points.first.score));
      _drawEndDot(canvas, dot);
      _paintMonthLabels(
        canvas: canvas,
        size: size,
        y: plotBottom + 6.0,
        firstDay: points.first.day,
        lastDay: points.last.day,
        xForDay: (_) => dot.dx,
      );
      return;
    }

    final firstEpoch = _epochDay(points.first.day);
    final lastEpoch = _epochDay(points.last.day);
    final xSpan = math.max(1, lastEpoch - firstEpoch);
    double xForDay(int epochDay) => plotLeft + ((epochDay - firstEpoch) / xSpan) * plotWidth;

    final offsets = <Offset>[
      for (final p in points) Offset(xForDay(_epochDay(p.day)), yForScore(p.score)),
    ];

    final fillPath = Path()..moveTo(offsets.first.dx, plotBottom);
    for (final o in offsets) {
      fillPath.lineTo(o.dx, o.dy);
    }
    fillPath
      ..lineTo(offsets.last.dx, plotBottom)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = accentColor.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );

    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      linePath.lineTo(offsets[i].dx, offsets[i].dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    _drawEndDot(canvas, offsets.last);

    _paintMonthLabels(
      canvas: canvas,
      size: size,
      y: plotBottom + 6.0,
      firstDay: points.first.day,
      lastDay: points.last.day,
      xForDay: xForDay,
    );
  }

  void _drawEndDot(Canvas canvas, Offset center) {
    canvas.drawCircle(
      center,
      5.0,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      5.0,
      Paint()
        ..color = surfaceColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  void _paintMonthLabels({
    required Canvas canvas,
    required Size size,
    required double y,
    required DateTime firstDay,
    required DateTime lastDay,
    required double Function(int epochDay) xForDay,
  }) {
    final startYear = firstDay.year;
    final startMonth = firstDay.month;
    final endYear = lastDay.year;
    final endMonth = lastDay.month;

    final anchors = <({String label, double x})>[];
    var year = startYear;
    var month = startMonth;
    var isFirst = true;
    while (year < endYear || (year == endYear && month <= endMonth)) {
      final anchor = isFirst ? firstDay : DateTime.utc(year, month, 1);
      anchors.add((label: turkishMonthName(month), x: xForDay(_epochDay(anchor))));
      isFirst = false;
      month++;
      if (month > 12) {
        month = 1;
        year++;
      }
    }

    final painters = <({TextPainter tp, double x})>[];
    final style = TextStyle(color: mutedColor, fontSize: 12);
    for (final a in anchors) {
      final tp = TextPainter(
        text: TextSpan(text: a.label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final maxX = math.max(0.0, size.width - tp.width);
      painters.add((tp: tp, x: a.x.clamp(0.0, maxX)));
    }

    var startIndex = 0;
    if (painters.length > 1 && painters[1].x < painters[0].x + painters[0].tp.width + 10) {
      startIndex = 1;
    }

    var lastRight = -double.infinity;
    for (var i = startIndex; i < painters.length; i++) {
      final item = painters[i];
      if (item.x < lastRight + 10) continue;
      item.tp.paint(canvas, Offset(item.x, y));
      lastRight = item.x + item.tp.width;
    }
  }

  @override
  bool shouldRepaint(RankHistoryPainter oldDelegate) {
    if (oldDelegate.accentColor != accentColor ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.mutedColor != mutedColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.points.length != points.length) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i].day != points[i].day ||
          oldDelegate.points[i].score != points[i].score) {
        return true;
      }
    }
    return false;
  }
}
