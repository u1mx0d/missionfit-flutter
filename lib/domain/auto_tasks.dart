/// Otomatik görev kuralları ve canlı ilerleme hesabı.
///
/// Saf Dart; veritabanı veya Flutter'a bağımlı değildir. Otomatik görevler yalnızca
/// varsayılan görev slug'ına göre tanınır (`workout-3x`, `log-meals`, `protein-goal`) ve
/// yalnızca **bugün** için değerlendirilir.
library;

import 'dates.dart';
import 'format.dart';
import 'nutrition.dart';

/// Kendiliğinden tamamlanabilen görev türleri.
enum AutoKind { workout, meals, protein, weighIn }

/// Varsayılan görev slug'ını otomatik görev türüne eşler; eşleşmezse `null`.
AutoKind? autoKindForSlug(String? slug) => switch (slug) {
  'workout-3x' => AutoKind.workout,
  'log-meals' => AutoKind.meals,
  'protein-goal' => AutoKind.protein,
  'weigh-in' => AutoKind.weighIn,
  _ => null,
};

/// Öğün tamamlama kuralı için gereken üç ana öğün.
const requiredAutoMeals = {Meal.breakfast, Meal.lunch, Meal.dinner};

/// Otomatik görevin bugünkü canlı ilerleme durumu.
class AutoProgress {
  const AutoProgress({required this.met, this.value, this.target, this.label});

  final bool met;
  final double? value;
  final double? target;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is AutoProgress &&
      other.met == met &&
      other.value == value &&
      other.target == target &&
      other.label == label;

  @override
  int get hashCode => Object.hash(met, value, target, label);
}

/// Otomatik görev kuralları için bugünkü ölçüm verileri.
class AutoTaskSignals {
  const AutoTaskSignals({
    this.completedWorkouts = 0,
    this.loggedMeals = const {},
    this.proteinGrams = 0,
    this.proteinTargetG,
    this.weighedThisWeek = false,
  });

  final int completedWorkouts;
  final Set<Meal> loggedMeals;
  final double proteinGrams;
  final int? proteinTargetG;

  /// Bu hafta (kullanıcının hafta başlangıcıyla) en az bir tartı kaydı var mı.
  final bool weighedThisWeek;
}

/// Verilen [kind] için [signals] üzerinden ilerleme ve tamamlama durumunu hesaplar.
AutoProgress autoProgressFor(AutoKind kind, AutoTaskSignals signals) => switch (kind) {
  AutoKind.workout => AutoProgress(met: signals.completedWorkouts >= 1),
  AutoKind.weighIn => AutoProgress(met: signals.weighedThisWeek),
  AutoKind.meals => () {
    final count = requiredAutoMeals.where(signals.loggedMeals.contains).length;
    return AutoProgress(
      met: count == requiredAutoMeals.length,
      value: count.toDouble(),
      target: requiredAutoMeals.length.toDouble(),
      label: '$count / ${requiredAutoMeals.length} öğün',
    );
  }(),
  AutoKind.protein => () {
    final protein = signals.proteinGrams.isFinite && signals.proteinGrams > 0
        ? signals.proteinGrams
        : 0.0;
    final target = signals.proteinTargetG;
    if (target == null || target <= 0) {
      return const AutoProgress(met: false);
    }
    return AutoProgress(
      met: protein >= target,
      value: protein,
      target: target.toDouble(),
      label: '${formatInt(protein)} / ${formatInt(target)} g',
    );
  }(),
};

/// [slug] otomatik bir göreve aitse ve [date] == [today] ise ilerlemeyi döndürür.
/// Geçmiş/gelecek günler ve elle eklenen görevler için `null` döner.
AutoProgress? evaluateAutoTask({
  required String? slug,
  required AutoTaskSignals signals,
  required LocalDate date,
  required LocalDate today,
}) {
  if (date != today) return null;
  final kind = autoKindForSlug(slug);
  if (kind == null) return null;
  return autoProgressFor(kind, signals);
}
