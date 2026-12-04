import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/tasks.dart';
import '../../domain/week.dart';
import '../db/database.dart' hide TaskCompletion;

/// Başlangıç ve bitiş günü dahil basit tarih aralığı.
class LocalDateRange implements DateRange {
  const LocalDateRange(this.start, this.end);

  @override
  final LocalDate start;
  @override
  final LocalDate end;

  @override
  bool operator ==(Object other) =>
      other is LocalDateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Veritabanındaki görev satırının alan modeli, not ve varsayılan görev slug'ıyla birleşimi.
class TaskItem {
  const TaskItem({required this.def, this.note, this.defaultSlug});

  final TaskDef def;
  final String? note;
  final String? defaultSlug;
}

/// Katalogdaki (`default_tasks`) varsayılan görev önerisi.
class DefaultTaskOption {
  const DefaultTaskOption({
    required this.id,
    required this.slug,
    required this.titleTr,
    required this.category,
    this.suggestedTime,
    required this.repeatRule,
  });

  final String id;
  final String slug;
  final String titleTr;
  final String category;
  final String? suggestedTime;
  final RepeatRule repeatRule;
}

RepeatRule _decodeRepeatRule(String raw, {required RepeatRule fallback}) {
  try {
    return parseRepeatRule(jsonDecode(raw)) ?? fallback;
  } catch (_) {
    return fallback;
  }
}

/// Görev sekmesinin okuma sorguları (yazım: `TaskRepository`).
class TaskQueries {
  TaskQueries(this._db);

  final AppDatabase _db;

  TaskItem _toTaskItem(Task r, DefaultTask? dt) => TaskItem(
    def: TaskDef(
      id: r.id,
      title: r.title,
      time: r.time,
      repeatRule: _decodeRepeatRule(r.repeatRule, fallback: const Once()),
      startDate: r.startDate,
      isActive: r.isActive,
    ),
    note: r.note,
    defaultSlug: dt?.slug,
  );

  /// Kullanıcının tüm görevlerini (aktif ve durdurulmuş) `default_tasks.slug` ile izler.
  Stream<List<TaskItem>> watchTasks(String userId) {
    final query =
        _db.select(_db.tasks).join([
            leftOuterJoin(_db.defaultTasks, _db.defaultTasks.id.equalsExp(_db.tasks.defaultTaskId)),
          ])
          ..where(_db.tasks.userId.equals(userId))
          ..orderBy([OrderingTerm.asc(_db.tasks.createdAt), OrderingTerm.asc(_db.tasks.id)]);

    return query.watch().map((rows) {
      return [
        for (final row in rows)
          _toTaskItem(row.readTable(_db.tasks), row.readTableOrNull(_db.defaultTasks)),
      ];
    });
  }

  /// Kullanıcının [window] (`[start, end]` dahil) tarih aralığındaki tamamlamalarını izler.
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) =>
      (_db.select(_db.taskCompletions)
            ..where(
              (r) =>
                  r.userId.equals(userId) &
                  r.localDate.isBiggerOrEqualValue(window.start) &
                  r.localDate.isSmallerOrEqualValue(window.end),
            )
            ..orderBy([(r) => OrderingTerm.asc(r.localDate), (r) => OrderingTerm.asc(r.taskId)]))
          .watch()
          .map((rows) => [for (final r in rows) TaskCompletion(r.taskId, r.localDate)]);

  /// Katalogdaki varsayılan görev önerilerini `sort_order` sırasıyla döner.
  Future<List<DefaultTaskOption>> defaultTasks() async {
    final rows = await (_db.select(
      _db.defaultTasks,
    )..orderBy([(r) => OrderingTerm.asc(r.sortOrder), (r) => OrderingTerm.asc(r.id)])).get();
    return [
      for (final r in rows)
        DefaultTaskOption(
          id: r.id,
          slug: r.slug,
          titleTr: r.titleTr,
          category: r.category,
          suggestedTime: r.suggestedTime,
          repeatRule: _decodeRepeatRule(r.repeatRule, fallback: const Daily()),
        ),
    ];
  }
}
