import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/date_labels.dart';
import '../../domain/dates.dart';

/// Haftalık kilo ortalamalarını çizer: vurgu rengi 2,5 dp çizgi, %14 dolgu, son noktada
/// kenarlı 5 dp daire ve alt eksende Türkçe ay adları. Hedef çizgisi yoktur.
class WeightChartPainter extends CustomPainter {
  const WeightChartPainter({
    required this.points,
    required this.accentColor,
    required this.surfaceColor,
    required this.mutedColor,
    this.textScaler = TextScaler.noScaling,
  });

  final List<({LocalDate weekStart, double avgKg})> points;
  final Color accentColor;
  final Color surfaceColor;
  final Color mutedColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    const horizontalPad = 6.0;
    const topPad = 6.0;
    final labelHeight = 12.0 * textScaler.scale(1.0) + 8.0;

    final plotLeft = horizontalPad;
    final plotRight = math.max(plotLeft + 1.0, size.width - horizontalPad);
    final plotWidth = plotRight - plotLeft;
    final plotTop = topPad;
    final plotBottom = math.max(plotTop + 1.0, size.height - labelHeight);
    final plotHeight = plotBottom - plotTop;

    var minKg = points.first.avgKg;
    var maxKg = points.first.avgKg;
    for (final p in points) {
      if (p.avgKg < minKg) minKg = p.avgKg;
      if (p.avgKg > maxKg) maxKg = p.avgKg;
    }
    final yMin = minKg - 0.5;
    final yMax = maxKg + 0.5;
    final ySpan = yMax - yMin;

    final firstEpoch = toEpochDay(points.first.weekStart);
    final lastEpoch = toEpochDay(points.last.weekStart);
    final xSpan = math.max(1, lastEpoch - firstEpoch);

    double xForDay(int epochDay) => plotLeft + ((epochDay - firstEpoch) / xSpan) * plotWidth;

    final offsets = <Offset>[
      for (final p in points)
        Offset(
          xForDay(toEpochDay(p.weekStart)),
          plotBottom - ((p.avgKg - yMin) / ySpan) * plotHeight,
        ),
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

    final last = offsets.last;
    canvas.drawCircle(
      last,
      5.0,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      last,
      5.0,
      Paint()
        ..color = surfaceColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    _paintMonthLabels(
      canvas: canvas,
      size: size,
      y: plotBottom + 6.0,
      firstDate: points.first.weekStart,
      lastDate: points.last.weekStart,
      xForDay: xForDay,
    );
  }

  void _paintMonthLabels({
    required Canvas canvas,
    required Size size,
    required double y,
    required LocalDate firstDate,
    required LocalDate lastDate,
    required double Function(int epochDay) xForDay,
  }) {
    final startYear = int.parse(firstDate.substring(0, 4));
    final startMonth = int.parse(firstDate.substring(5, 7));
    final endYear = int.parse(lastDate.substring(0, 4));
    final endMonth = int.parse(lastDate.substring(5, 7));

    final anchors = <({String label, double x})>[];
    var year = startYear;
    var month = startMonth;
    var isFirst = true;
    while (year < endYear || (year == endYear && month <= endMonth)) {
      final anchorDate = isFirst ? firstDate : formatLocalDate(year, month, 1);
      anchors.add((label: turkishMonthName(month), x: xForDay(toEpochDay(anchorDate))));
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

    // İlk ay çok kısa bir parçaysa ve ikinci ayla çakışıyorsa ilkini atla.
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
  bool shouldRepaint(WeightChartPainter oldDelegate) {
    if (oldDelegate.accentColor != accentColor ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.mutedColor != mutedColor ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.points.length != points.length) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i].weekStart != points[i].weekStart ||
          oldDelegate.points[i].avgKg != points[i].avgKg) {
        return true;
      }
    }
    return false;
  }
}
