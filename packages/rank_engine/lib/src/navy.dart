/// ABD Donanması mezura formülü (cm).
library;

import 'dart:math' as math;

import 'types.dart';

double _log10(double v) => math.log(v) / math.ln10;

/// Mezura ölçüsünden yağ oranı (%, 1 ondalık). Kadında kalça gerekir. Ölçüler formülü
/// tanımsız yapıyorsa ya da sonuç %3–60 dışındaysa `null`.
double? navyBodyFatPct({
  required RankSex sex,
  required double heightCm,
  required double waistCm,
  required double neckCm,
  double? hipCm,
}) {
  if (heightCm <= 0) return null;
  final double denom;
  if (sex == RankSex.male) {
    final girth = waistCm - neckCm;
    if (girth <= 0) return null;
    denom = 1.0324 - 0.19077 * _log10(girth) + 0.15456 * _log10(heightCm);
  } else {
    if (hipCm == null) return null;
    final girth = waistCm + hipCm - neckCm;
    if (girth <= 0) return null;
    denom = 1.29579 - 0.35004 * _log10(girth) + 0.22100 * _log10(heightCm);
  }
  if (denom <= 0) return null;
  final pct = 495 / denom - 450;
  if (!pct.isFinite || pct < 3 || pct > 60) return null;
  return (pct * 10).round() / 10;
}
