import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/auto_tasks.dart';
import '../domain/nutrition.dart';
import '../domain/tasks.dart';
import '../domain/week.dart';
import 'food_providers.dart';
import 'profile_controller.dart';
import 'task_providers.dart';
import 'today_provider.dart';
import 'weight_providers.dart';
import 'workout_providers.dart';

/// Elle tamamlanan otomatik görevler için yerel `SharedPreferences` anahtar ön eki.
const autoTaskManualPrefix = 'autoTaskManual:';

/// Otomatik görevin [date] günü için elle tamamlandığını işaretleyen yerel anahtar.
String autoTaskManualKey(String taskId, LocalDate date) => '$autoTaskManualPrefix$taskId:$date';

/// Otomatik eşitleme çalıştırması için ilgili akışlardan alınan anlık durum.
class AutoSyncSnapshot {
  const AutoSyncSnapshot({
    required this.tasks,
    required this.completions,
    this.completedWorkouts,
    this.loggedMeals,
    this.proteinGrams,
    this.proteinTargetG,
    this.proteinReady = false,
    this.weighedThisWeek,
    this.week,
  });

  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;
  final int? completedWorkouts;
  final Set<Meal>? loggedMeals;
  final double? proteinGrams;
  final int? proteinTargetG;
  final bool proteinReady;
  final bool? weighedThisWeek;
  final WeekWindow? week;

  /// İlgili türün ölçüm akışı hazırsa koşulun sağlanıp sağlanmadığını döner;
  /// henüz hazır değilse `null` döner (mevcut tamamlama korunur).
  bool? metFor(AutoKind kind) => switch (kind) {
    AutoKind.workout =>
      completedWorkouts == null
          ? null
          : autoProgressFor(
              AutoKind.workout,
              AutoTaskSignals(completedWorkouts: completedWorkouts!),
            ).met,
    AutoKind.meals =>
      loggedMeals == null
          ? null
          : autoProgressFor(AutoKind.meals, AutoTaskSignals(loggedMeals: loggedMeals!)).met,
    AutoKind.protein =>
      !proteinReady
          ? null
          : autoProgressFor(
              AutoKind.protein,
              AutoTaskSignals(proteinGrams: proteinGrams ?? 0, proteinTargetG: proteinTargetG),
            ).met,
    AutoKind.weighIn =>
      weighedThisWeek == null
          ? null
          : autoProgressFor(
              AutoKind.weighIn,
              AutoTaskSignals(weighedThisWeek: weighedThisWeek!),
            ).met,
  };
}

/// Bugünkü otomatik görevlerin tamamlama durumunu antrenman ve beslenme verisiyle eşitler.
///
/// Yalnızca **bugün** planlı otomatik görevleri değerlendirir:
/// - Koşul sağlanınca `setCompleted(..., true)` yazar.
/// - Veri geri alınınca `autoTaskManual:<taskId>:<date>` işareti yoksa tamamlamayı kaldırır.
class AutoTaskSync {
  AutoTaskSync({
    required this._repo,
    required this._prefs,
    required this._today,
    required this._hasUser,
    required this._readSnapshot,
  });

  final TaskRepository _repo;
  final SharedPreferences _prefs;
  final LocalDate _today;
  final bool _hasUser;
  final AutoSyncSnapshot? Function() _readSnapshot;

  bool _disposed = false;
  bool _running = false;
  bool _pending = false;

  bool get isDisposed => _disposed;

  void dispose() {
    _disposed = true;
  }

  /// Otomatik görevi [date] günü için elle tamamlanmış olarak işaretler ve tamamlar.
  ///
  /// Yerel işaret (`autoTaskManual:<taskId>:<date>`) varken veri geri alınsa bile tamamlama silinmez.
  static Future<void> markManual(
    SharedPreferences prefs,
    TaskRepository repo,
    String taskId,
    LocalDate date,
  ) async {
    await prefs.setBool(autoTaskManualKey(taskId, date), true);
    await repo.setCompleted(taskId, date, completed: true);
  }

  /// Otomatik görev kurallarını sırayla uygular; çalışma sürerken yeni tetik gelirse
  /// güncel durumla bir kez daha çalıştırır.
  Future<void> sync() async {
    if (_disposed || !_hasUser) return;
    if (_running) {
      _pending = true;
      return;
    }
    _running = true;
    try {
      do {
        _pending = false;
        if (_disposed) break;
        await _runOnce();
      } while (_pending && !_disposed);
    } finally {
      _running = false;
    }
  }

  Future<void> _runOnce() async {
    final snapshot = _readSnapshot();
    if (snapshot == null || _disposed) return;

    final doneSet = {for (final c in snapshot.completions) '${c.taskId}|${c.localDate}'};

    for (final item in snapshot.tasks) {
      if (_disposed) return;
      final kind = autoKindForSlug(item.defaultSlug);
      if (kind == null) continue;

      final met = snapshot.metFor(kind);
      if (met == null) continue;

      final dates = kind == AutoKind.weighIn
          ? [
              // Yalnız bugüne kadarki oluşumlar; ileriki gün kendi gününde kapanır.
              for (final d in snapshot.week?.days ?? const <LocalDate>[])
                if (d.compareTo(_today) <= 0 && occursOn(item.def, d)) d,
            ]
          : [if (occursOn(item.def, _today)) _today];

      for (final date in dates) {
        if (_disposed) return;
        final isDone = doneSet.contains('${item.def.id}|$date');
        if (met && !isDone) {
          await _repo.setCompleted(item.def.id, date, completed: true);
        } else if (!met && isDone) {
          final isManual = _prefs.getBool(autoTaskManualKey(item.def.id, date)) ?? false;
          if (!isManual) {
            await _repo.setCompleted(item.def.id, date, completed: false);
          }
        }
      }
    }
  }
}

AutoSyncSnapshot? _readSyncSnapshot(Ref ref, LocalDate today) {
  final tasksAsync = ref.read(tasksProvider);
  final completionsAsync = ref.read(taskCompletionsProvider);
  if (tasksAsync is! AsyncData<List<TaskItem>> ||
      completionsAsync is! AsyncData<List<TaskCompletion>>) {
    return null;
  }

  final profileAsync = ref.read(profileProvider);
  final weekStartsOn = profileAsync.value?.weekStartsOn ?? WeekStartsOn.monday;
  final week = weekWindowForDate(today, weekStartsOn);

  final tasks = tasksAsync.value;
  var hasWorkoutTask = false;
  var hasMealsTask = false;
  var hasProteinTask = false;
  var hasWeighInTask = false;
  for (final t in tasks) {
    final kind = autoKindForSlug(t.defaultSlug);
    if (kind == AutoKind.weighIn) {
      if (week.days.any((d) => d.compareTo(today) <= 0 && occursOn(t.def, d))) {
        hasWeighInTask = true;
      }
      continue;
    }
    if (!occursOn(t.def, today)) continue;
    switch (kind) {
      case AutoKind.workout:
        hasWorkoutTask = true;
      case AutoKind.meals:
        hasMealsTask = true;
      case AutoKind.protein:
        hasProteinTask = true;
      case AutoKind.weighIn:
      case null:
        break;
    }
  }

  int? completedWorkouts;
  if (hasWorkoutTask) {
    final workoutsAsync = ref.read(completedSessionCountProvider(today));
    if (workoutsAsync is AsyncData<int>) {
      completedWorkouts = workoutsAsync.value;
    }
  }

  Set<Meal>? loggedMeals;
  double? proteinGrams;
  var proteinReady = false;
  int? proteinTargetG;

  if (hasMealsTask || hasProteinTask) {
    final foodsAsync = ref.read(dayFoodsProvider(today));
    if (foodsAsync is AsyncData<List<LoggedFood>>) {
      final foods = foodsAsync.value;
      if (hasMealsTask) {
        loggedMeals = {for (final f in foods) f.meal};
      }
      if (hasProteinTask) {
        final target = ref.read(macroTargetsProvider).protein;
        if (target != null || profileAsync is AsyncData<Profile?>) {
          proteinReady = true;
          proteinTargetG = target;
          proteinGrams = foods.fold<double>(
            0,
            (sum, f) => sum + (f.protein.isFinite && f.protein > 0 ? f.protein : 0),
          );
        }
      }
    }
  }

  bool? weighedThisWeek;
  if (hasWeighInTask && (profileAsync.hasValue || !profileAsync.isLoading)) {
    final weightsAsync = ref.read(weightEntriesProvider);
    if (weightsAsync is AsyncData<List<WeightEntry>>) {
      weighedThisWeek = weightsAsync.value.any((e) => isInWindow(e.date, week));
    }
  }

  return AutoSyncSnapshot(
    tasks: tasks,
    completions: completionsAsync.value,
    completedWorkouts: completedWorkouts,
    loggedMeals: loggedMeals,
    proteinGrams: proteinGrams,
    proteinTargetG: proteinTargetG,
    proteinReady: proteinReady,
    weighedThisWeek: weighedThisWeek,
    week: week,
  );
}

/// Uygulama açıkken otomatik görevleri dinler ve tamamlama durumunu eşitler.
final autoTaskSyncProvider = Provider<void>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  final today = ref.watch(todayProvider.select((t) => t.date));
  final repo = ref.watch(taskRepositoryProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final sync = AutoTaskSync(
    repo: repo,
    prefs: prefs,
    today: today,
    hasUser: userId != null,
    readSnapshot: () => _readSyncSnapshot(ref, today),
  );
  ref.onDispose(sync.dispose);

  void trigger() => unawaited(sync.sync());

  ref.listen(tasksProvider, (_, _) => trigger());
  ref.listen(taskCompletionsProvider, (_, _) => trigger());
  ref.listen(dayFoodsProvider(today), (_, _) => trigger());
  ref.listen(completedSessionCountProvider(today), (_, _) => trigger());
  ref.listen(profileProvider, (_, _) => trigger());
  ref.listen(macroTargetsProvider, (_, _) => trigger());
  ref.listen(weightEntriesProvider, (_, _) => trigger());

  // İlk eşitleme sağlayıcı kurulurken ertelenir.
  Future.microtask(() {
    if (!sync.isDisposed) trigger();
  });
});
