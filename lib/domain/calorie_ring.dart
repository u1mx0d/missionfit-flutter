/// Bugün ekranı üst kat kuralları: kalori halkası, öğün düğmesi, son antrenman satırı (Aşama 5).
/// Saf Dart.
library;

import 'date_labels.dart';
import 'dates.dart';
import 'js_math.dart';
import 'nutrition.dart';

enum RingMode { remaining, over, noTarget }

class CalorieRing {
  const CalorieRing({required this.mode, required this.fill, required this.centerKcal});

  final RingMode mode;

  /// 0..1 doluluk.
  final double fill;

  /// Halkanın ortasındaki sayı: kalan, fazla ya da (hedef yokken) alınan kcal.
  final int centerKcal;

  @override
  bool operator ==(Object other) =>
      other is CalorieRing &&
      other.mode == mode &&
      other.fill == fill &&
      other.centerKcal == centerKcal;

  @override
  int get hashCode => Object.hash(mode, fill, centerKcal);
}

/// Kalan = hedef − alınan; aşım = alınan − hedef. Yakılan kalana eklenmez
/// (`calorie_sentence.dart` ile aynı).
CalorieRing calorieRing({required double consumed, required int? target}) {
  final c = jsRound(consumed);
  if (target == null || target <= 0) {
    return CalorieRing(mode: RingMode.noTarget, fill: 0, centerKcal: c);
  }
  if (c > target) {
    return CalorieRing(mode: RingMode.over, fill: 1, centerKcal: c - target);
  }
  return CalorieRing(
    mode: RingMode.remaining,
    fill: (consumed / target).clamp(0.0, 1.0),
    centerKcal: target - c,
  );
}

String mealButtonLabel(Meal m) => switch (m) {
  Meal.breakfast => 'Kahvaltı ekle',
  Meal.lunch => 'Öğle yemeği ekle',
  Meal.dinner => 'Akşam yemeği ekle',
  Meal.snack => 'Ara öğün ekle',
};

/// "Dün · İtiş · 52 dk · 1 rekor". Son 6 gün içinde gün adı, daha eskide "20 Kasım".
String lastWorkoutLine({
  required LocalDate date,
  required LocalDate today,
  required String name,
  required int minutes,
  required int records,
}) {
  final d = diffDays(date, today);
  final String when;
  if (d <= 0) {
    when = 'Bugün';
  } else if (d == 1) {
    when = 'Dün';
  } else {
    final full = formatTurkishDate(date); // "Çarşamba, 2 Aralık"
    final comma = full.indexOf(', ');
    when = d < 7 ? full.substring(0, comma) : full.substring(comma + 2);
  }
  return [when, name, '$minutes dk', if (records > 0) '$records rekor'].join(' · ');
}
