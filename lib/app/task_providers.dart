import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/tasks/task_queries.dart';
import '../data/tasks/task_repository.dart';
import '../domain/dates.dart';
import '../domain/tasks.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'today_provider.dart';

// UI katmanı veri katmanını içe aktaramaz; sorgu ve depo modelleri buradan açılır.
export '../data/tasks/task_queries.dart'
    show DefaultTaskOption, LocalDateRange, TaskItem, TaskQueries;
export '../data/tasks/task_repository.dart' show TaskRepository;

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
