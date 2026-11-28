/// Günlük makro hedefleri (algoritma ve elle geçersiz kılma kuralları).
///
/// Saf Dart; Flutter veya veri katmanına bağımlı değildir.
library;

import 'js_math.dart';

/// Günlük makro hedefleri (gram). İlgili girdi eksikse alan `null` kalır.
typedef MacroTargets = ({int? protein, int? carb, int? fat});

int _roundTo5(double v) => jsRound(v / 5) * 5;

/// Kilo ve kalori hedefinden otomatik makro hedeflerini 5 g'a yuvarlayarak hesaplar.
///
/// - Protein: `weightKg × 1,8` (kilo verme hedefinde `2,0`)
/// - Yağ: `calorieTarget × 0,25 / 9`
/// - Karbonhidrat: `(calorieTarget − 4×protein − 9×fat) / 4` (alt sınır 0)
///
/// Kilo yoksa `protein` (ve buna bağlı olarak `carb`) `null`, kalori hedefi yoksa
/// `fat` ve `carb` `null` döner.
MacroTargets autoMacroTargets({double? weightKg, int? calorieTarget, required bool losing}) {
  final hasWeight = weightKg != null && weightKg.isFinite && weightKg > 0;
  final hasCalorie = calorieTarget != null && calorieTarget > 0;

  final protein = hasWeight ? _roundTo5(weightKg * (losing ? 2.0 : 1.8)) : null;
  final fat = hasCalorie ? _roundTo5(calorieTarget * 0.25 / 9) : null;

  final int? carb;
  if (hasCalorie && protein != null && fat != null) {
    final remainingKcal = calorieTarget - 4 * protein - 9 * fat;
    carb = remainingKcal <= 0 ? 0 : _roundTo5(remainingKcal / 4);
  } else {
    carb = null;
  }

  return (protein: protein, carb: carb, fat: fat);
}

/// Alan bazında elle makro hedeflerini otomatik hedeflerin üzerine uygular (`elle > oto`).
MacroTargets effectiveMacroTargets(MacroTargets auto, {int? protein, int? carb, int? fat}) {
  return (protein: protein ?? auto.protein, carb: carb ?? auto.carb, fat: fat ?? auto.fat);
}

/// Makroların toplam enerjisi (`4p + 4c + 9f`) kalori hedefinden %10'dan fazla sapıyorsa `true`.
///
/// Eksik makro hedefi varsa veya `calorieTarget <= 0` ise `false` döner.
bool macrosDeviate(MacroTargets t, int calorieTarget) {
  final p = t.protein;
  final c = t.carb;
  final f = t.fat;
  if (p == null || c == null || f == null || calorieTarget <= 0) return false;
  final macroKcal = 4 * p + 4 * c + 9 * f;
  // Tam sayı çarpımı ile kayan nokta yuvarlama hatasından kaçınılır.
  return 10 * (macroKcal - calorieTarget).abs() > calorieTarget;
}
