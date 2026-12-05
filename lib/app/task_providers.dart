import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/tasks/task_queries.dart';
import '../data/tasks/task_repository.dart';
import '../domain/auto_tasks.dart';
import '../domain/dates.dart';
import '../domain/tasks.dart';
import '../domain/week.dart';
import 'food_providers.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'today_provider.dart';
import 'weight_providers.dart';
import 'workout_providers.dart';

// UI katmanı veri katmanını içe aktaramaz; sorgu, depo ve otomatik görev modelleri buradan açılır.
export '../data/tasks/task_queries.dart'
    show DefaultTaskOption, LocalDateRange, TaskItem, TaskQueries;
export '../data/tasks/task_repository.dart' show TaskRepository;
export '../domain/auto_tasks.dart' show AutoKind, AutoProgress, autoKindForSlug;
export 'task_reminders.dart' show TaskReminders, taskRemindersProvider, taskRemindersSyncProvider;

final taskQueriesProvider = Provider<TaskQueries>(
  (ref) => TaskQueries(ref.watch(databaseProvider)),
);

final taskRepositoryProvider = Provider<TaskRepository>(
  (ref) => TaskRepository(
    ref.watch(databaseProvider),
    ref.watch(outboxProvider),
    userId: ref.watch(signedInUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Kullanıcının tüm görevleri (aktif ve durdurulmuş).
final tasksProvider = StreamProvider<List<TaskItem>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return ref.watch(taskQueriesProvider).watchTasks(userId);
});

/// Bugün dahil son 35 gün penceresindeki görev tamamlamaları.
final taskCompletionsProvider = StreamProvider<List<TaskCompletion>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const []);
  final today = ref.watch(todayProvider.select((t) => t.date));
  return ref
      .watch(taskQueriesProvider)
      .watchCompletions(userId, LocalDateRange(addDays(today, -34), today));
});

/// Katalogdaki varsayılan görev önerileri (`sort_order` sırasıyla).
final defaultTasksProvider = FutureProvider<List<DefaultTaskOption>>(
  (ref) => ref.watch(taskQueriesProvider).defaultTasks(),
);

/// Bugün planlı otomatik bir görevin canlı ilerlemesini döner; otomatik değilse,
/// bugün planlı değilse ya da ilgili veri henüz yüklenmediyse `null`.
final autoTaskProgressProvider = Provider.family<AutoProgress?, String>((ref, taskId) {
  final today = ref.watch(todayProvider.select((t) => t.date));
  final tasks = ref.watch(tasksProvider).value;
  if (tasks == null) return null;

  TaskItem? item;
  for (final t in tasks) {
    if (t.def.id == taskId) {
      item = t;
      break;
    }
  }
  if (item == null || !occursOn(item.def, today)) return null;

  final kind = autoKindForSlug(item.defaultSlug);
  if (kind == null) return null;

  switch (kind) {
    case AutoKind.workout:
      final count = ref.watch(completedSessionCountProvider(today)).value;
      if (count == null) return null;
      return autoProgressFor(kind, AutoTaskSignals(completedWorkouts: count));
    case AutoKind.meals:
      final foods = ref.watch(dayFoodsProvider(today)).value;
      if (foods == null) return null;
      return autoProgressFor(kind, AutoTaskSignals(loggedMeals: {for (final f in foods) f.meal}));
    case AutoKind.protein:
      final foods = ref.watch(dayFoodsProvider(today)).value;
      if (foods == null) return null;
      final target = ref.watch(macroTargetsProvider.select((m) => m.protein));
      final protein = foods.fold<double>(
        0,
        (sum, f) => sum + (f.protein.isFinite && f.protein > 0 ? f.protein : 0),
      );
      return autoProgressFor(kind, AutoTaskSignals(proteinGrams: protein, proteinTargetG: target));
    case AutoKind.weighIn:
      final entries = ref.watch(weightEntriesProvider).value;
      if (entries == null) return null;
      final weekStartsOn =
          ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
      final week = weekWindowForDate(today, weekStartsOn);
      final weighed = entries.any((e) => isInWindow(e.date, week));
      return autoProgressFor(kind, AutoTaskSignals(weighedThisWeek: weighed));
  }
});
