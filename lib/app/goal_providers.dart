import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/dates.dart';
import '../domain/goal_progress.dart';
import '../domain/week.dart';
import 'profile_controller.dart';
import 'today_provider.dart';
import 'workout_providers.dart';

// UI katmanı veri katmanını içe aktaramaz; hedef ilerleme modelleri buradan açılır.
export '../domain/goal_progress.dart'
    show
        GoalMetric,
        GoalProgress,
        GoalSession,
        GoalSpec,
        GoalStep,
        goalProgress,
        goalSpecs,
        goalValueText;

class _GoalWindow implements DateRange {
  const _GoalWindow({required this.start, required this.end});

  @override
  final LocalDate start;

  @override
  final LocalDate end;
}

final Set<String> _allGoalSlugs = {
  for (final spec in goalSpecs.values) ...[...spec.slugs, for (final step in spec.steps) step.slug],
};

/// Seçili hedef hareket anahtarı; cihazdaki son seçim `today.selectedGoal.<userId>`
/// anahtarıyla saklanır, profil hedeflerinde yoksa ilk hedefe döner.
class SelectedGoalNotifier extends Notifier<String?> {
  static String prefsKey(String userId) => 'today.selectedGoal.$userId';

  @override
  String? build() {
    final userId = ref.watch(signedInUserIdProvider);
    final goals = ref.watch(profileProvider.select((p) => p.value?.goalMoves)) ?? const <String>[];
    if (goals.isEmpty) return null;
    if (userId != null) {
      final saved = ref.read(sharedPreferencesProvider).getString(prefsKey(userId));
      if (saved != null && goals.contains(saved)) return saved;
    }
    return goals.first;
  }

  void select(String goalKey) {
    final goals = ref.read(profileProvider).value?.goalMoves ?? const <String>[];
    if (!goals.contains(goalKey)) return;
    final userId = ref.read(signedInUserIdProvider);
    if (userId != null) {
      unawaited(ref.read(sharedPreferencesProvider).setString(prefsKey(userId), goalKey));
    }
    if (state != goalKey) state = goalKey;
  }
}

final selectedGoalProvider = NotifierProvider<SelectedGoalNotifier, String?>(
  SelectedGoalNotifier.new,
);

/// Son 8 haftanın tamamlanmış oturumları (hedef ilerlemesi hesabı için).
final goalSessionsProvider = FutureProvider<List<GoalSession>>((ref) async {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  final today = ref.watch(todayProvider.select((t) => t.date));
  final weekStartsOn =
      ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
  final thisWeek = weekWindowForDate(today, weekStartsOn);
  final start = addDays(thisWeek.start, -7 * 7);
  // Oturum/set/katalog değişince (bitirme, silme, senkron, katalog yenileme) yeniden hesapla.
  ref.watch(workoutDataVersionProvider);
  return ref
      .watch(workoutQueriesProvider)
      .goalSessions(
        userId,
        window: _GoalWindow(start: start, end: thisWeek.end),
      );
});

/// Seçili hedef anahtarının son 8 haftalık ilerlemesi; bilinmeyen anahtar → null.
final goalProgressProvider = FutureProvider.family<GoalProgress?, String>((ref, goalKey) async {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return null;
  final today = ref.watch(todayProvider.select((t) => t.date));
  final weekStartsOn =
      ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
  final sessions = await ref.watch(goalSessionsProvider.future);
  return goalProgress(goalKey, sessions, today, weekStartsOn);
});

/// Hedef hareketlerde geçen slug'ların katalogdaki Türkçe adları.
final goalExerciseNamesProvider = StreamProvider<Map<String, String>>(
  (ref) => ref.watch(workoutQueriesProvider).watchExerciseNamesBySlugs(_allGoalSlugs),
);
