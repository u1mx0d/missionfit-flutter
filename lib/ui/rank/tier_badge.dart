import 'package:material_ui/material_ui.dart';

import '../../app/rank_providers.dart';
import '../components/dot_grid.dart';

const _tierColors = <RankTier, Color>{
  RankTier.bronze: Color(0xFFB87333),
  RankTier.silver: Color(0xFFA7AFB7),
  RankTier.gold: Color(0xFFD4A93A),
  RankTier.platinum: Color(0xFF7FB8C9),
  RankTier.diamond: Color(0xFF8FA8FF),
};

/// Kademe simgesi: sade kalkan/elmas biçimi ve koyu/açık zeminde okunur ince kenar.
/// Kademe rengi yalnızca bu simgede kullanılır.
class TierBadge extends StatelessWidget {
  const TierBadge({super.key, required this.tier, this.size = 28});

  final RankTier tier;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final fillColor = _tierColors[tier]!;
    final isDark = t.brightness == Brightness.dark;
    final borderColor = Color.lerp(
      fillColor,
      isDark ? Colors.white : const Color(0xFF1A1A1A),
      isDark ? 0.36 : 0.38,
    )!;

    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _TierBadgePainter(tier: tier, fillColor: fillColor, borderColor: borderColor),
      ),
    );
  }
}

class _TierBadgePainter extends CustomPainter {
  const _TierBadgePainter({required this.tier, required this.fillColor, required this.borderColor});

  final RankTier tier;
  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final path = _buildPath(w, h);

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Üst sol yüzeyde hafif parlaklık ayrımı; ek renk tonu katmaz.
    final facet = Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..lineTo(w * 0.14, h * 0.22)
      ..lineTo(w * 0.20, h * 0.62)
      ..lineTo(w * 0.50, h * 0.92)
      ..close();
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPath(
      facet,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.restore();

    final strokeWidth = (w * 0.075).clamp(1.2, 2.2);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Path _buildPath(double w, double h) {
    if (tier == RankTier.diamond) {
      return Path()
        ..moveTo(w * 0.50, h * 0.06)
        ..lineTo(w * 0.88, h * 0.36)
        ..lineTo(w * 0.50, h * 0.94)
        ..lineTo(w * 0.12, h * 0.36)
        ..close();
    }
    return Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..lineTo(w * 0.86, h * 0.20)
      ..quadraticBezierTo(w * 0.84, h * 0.58, w * 0.50, h * 0.92)
      ..quadraticBezierTo(w * 0.16, h * 0.58, w * 0.14, h * 0.20)
      ..close();
  }

  @override
  bool shouldRepaint(_TierBadgePainter oldDelegate) =>
      oldDelegate.tier != tier ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}
