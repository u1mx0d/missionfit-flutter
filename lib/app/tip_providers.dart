import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/greeting.dart';
import '../domain/tip_signals.dart';
import '../domain/today_tip.dart';
import 'active_workout_controller.dart';
import 'food_providers.dart';
import 'goal_providers.dart';
import 'profile_controller.dart';
import 'today_provider.dart';
import 'workout_providers.dart';

final Set<String> _tipCandidateSlugs = {
  'mobility-flow',
  for (final slugs in goalSupportSlugs.values) ...slugs,
  for (final slugs in regionSupportSlugs.values) ...slugs,
  for (final spec in goalSpecs.values) ...spec.slugs,
};

/// "Bugün için" öneri kaynağı; ileride yapay zekâ koçu bu sağlayıcıyı değiştirebilir.
final todayTipSourceProvider = Provider<TodayTipSource>((ref) => RuleTipSource());

/// Öneri kurallarında geçebilecek tüm aday hareket slug'larının katalogdaki Türkçe adları.
final tipCatalogNamesProvider = StreamProvider<Map<String, String>>(
  (ref) => ref.watch(workoutQueriesProvider).watchExerciseNamesBySlugs(_tipCandidateSlugs),
);

/// Bugün için tek öneri; gerekli veriler henüz yüklenmediyse (veya kural null dönerse) null.
final todayTipProvider = Provider<TodayTip?>((ref) {
  final today = ref.watch(todayProvider);
  final activeAsync = ref.watch(activeWorkoutControllerProvider);
  final profileAsync = ref.watch(profileProvider);
  final sessionsAsync = ref.watch(goalSessionsProvider);
  final lastAsync = ref.watch(lastWorkoutProvider);
  final foodsAsync = ref.watch(dayFoodsProvider(today.date));
  final catalogAsync = ref.watch(tipCatalogNamesProvider);

  if (!activeAsync.hasValue ||
      !profileAsync.hasValue ||
      !sessionsAsync.hasValue ||
      !lastAsync.hasValue ||
      !foodsAsync.hasValue ||
      !catalogAsync.hasValue) {
    return null;
  }

  final foods = foodsAsync.value!;
  final proteinG = foods.fold<double>(
    0,
    (sum, f) => sum + (f.protein.isFinite && f.protein > 0 ? f.protein : 0),
  );
  final proteinTargetG = ref.watch(macroTargetsProvider.select((m) => m.protein));
  final signals = tipSignalsFrom(sessionsAsync.value!, today.date);

  return ref
      .watch(todayTipSourceProvider)
      .tipFor(
        TipInputs(
          nowMinutes: today.minutes,
          activeWorkout: activeAsync.value != null,
          trainedToday: signals.trainedToday,
          consecutiveTrainingDays: signals.consecutiveTrainingDays,
          daysSinceRegion: signals.daysSinceRegion,
          setsLast7: signals.setsLast7,
          goalKeys: profileAsync.value?.goalMoves ?? const <String>[],
          proteinG: proteinG,
          proteinTargetG: proteinTargetG,
          currentMeal: suggestedMealFor(today.minutes),
          hasAnyWorkout: lastAsync.value != null,
          catalogNames: catalogAsync.value!,
        ),
      );
});
