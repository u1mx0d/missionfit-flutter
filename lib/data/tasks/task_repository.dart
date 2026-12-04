import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/dates.dart';
import '../../domain/tasks.dart';
import '../db/database.dart' hide TaskCompletion;
import '../db/database.dart' as d show TaskCompletion;
import '../sync/outbox.dart';
import '../sync/outbox_queue.dart';
import 'task_queries.dart';

const _keep = Object();

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// [RepeatRule] değerini sunucu/yerel `repeat_rule` JSON metnine dönüştürür.
String encodeRepeatRule(RepeatRule rule) => switch (rule) {
  Once() => jsonEncode({'type': 'once'}),
  Daily() => jsonEncode({'type': 'daily'}),
  Weekly(:final days) => () {
    final sorted = {
      for (final d in days)
        if (d >= 1 && d <= 7) d,
    }.toList()..sort();
    if (sorted.isEmpty) {
      throw ArgumentError.value(days, 'repeat', 'Haftalık görevde en az 1 gün olmalı');
    }
    return jsonEncode({'type': 'weekly', 'days': sorted});
  }(),
};

/// Görev yazımı: yerel drift satırı + aynı transaction'da outbox işlemi.
class TaskRepository {
  TaskRepository(
    this._db,
    this._outbox, {
    this._userId,
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? const Uuid().v4;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final String? _userId;
  final DateTime Function() _clock;
  final String Function() _newId;
  int _counter = 0;

  /// İki cihazda da aynı tamamlama satırını üreten deterministik UUID v5 kimliği.
  static String completionId(String taskId, LocalDate localDate) =>
      const Uuid().v5(Namespace.url.value, 'missionfit:tc:$taskId:$localDate');

  String get _requireUserId {
    final uid = _userId;
    if (uid == null) throw StateError('Oturum yok');
    return uid;
  }

  Future<void> _enqueue(String table, String id, String action, Map<String, Object?> payload) {
    final now = _clock();
    return _outbox.enqueue(
      OutboxOp(
        opId: '$table-$id-${now.microsecondsSinceEpoch}-${_counter++}',
        key: '$table:$id',
        type: '$table.$action',
        payload: payload,
        attempts: 0,
        createdAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  // `created_at`/`updated_at` sunucuda damgalanır; yüke girmez.
  Map<String, Object?> _taskPayload(Task r) => {
    'id': r.id,
    'user_id': r.userId,
    'title': r.title,
    'note': r.note,
    'time': r.time,
    'repeat_rule': r.repeatRule,
    'start_date': r.startDate,
    'default_task_id': r.defaultTaskId,
    'is_active': r.isActive,
  };

  Map<String, Object?> _completionPayload(d.TaskCompletion r) => {
    'id': r.id,
    'user_id': r.userId,
    'task_id': r.taskId,
    'local_date': r.localDate,
    'completed_at': r.completedAt,
  };

  Future<void> _writeTask(Task row) async {
    // Veri sınıfı null alanları "yok" sayar; toCompanion(false) ile not/saat silinebilir.
    await _db.into(_db.tasks).insertOnConflictUpdate(row.toCompanion(false));
    await _enqueue('tasks', row.id, 'upsert', _taskPayload(row));
  }

  String? _normalizeNote(String? note) {
    if (note == null) return null;
    final trimmed = note.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String? _normalizeTime(String? time) {
    if (time == null) return null;
    final trimmed = time.trim();
    if (trimmed.isEmpty) return null;
    if (parseLocalTime(trimmed) == null) {
      throw ArgumentError.value(time, 'time', 'Geçersiz saat biçimi (HH:MM)');
    }
    return trimmed;
  }

  /// Yeni görev oluşturur ve outbox'a `tasks.upsert` yazar; oluşturulan kimliği döner.
  Future<String> create({
    required String title,
    String? note,
    String? time,
    required RepeatRule repeat,
    required LocalDate startDate,
    String? defaultTaskId,
  }) {
    final userId = _requireUserId;
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) throw ArgumentError.value(title, 'title', 'Boş olamaz');
    if (!isLocalDate(startDate)) {
      throw ArgumentError.value(startDate, 'startDate', 'Geçersiz tarih');
    }
    final normalizedNote = _normalizeNote(note);
    final normalizedTime = _normalizeTime(time);
    final repeatJson = encodeRepeatRule(repeat);

    return _db.transaction(() async {
      final nowIso = _iso(_clock());
      final row = Task(
        id: _newId(),
        userId: userId,
        title: trimmedTitle,
        note: normalizedNote,
        time: normalizedTime,
        repeatRule: repeatJson,
        startDate: startDate,
        defaultTaskId: defaultTaskId,
        isActive: true,
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      await _writeTask(row);
      return row.id;
    });
  }

  /// Mevcut görevi günceller ve outbox'a `tasks.upsert` yazar.
  Future<void> update(
    TaskItem item, {
    String? title,
    Object? note = _keep,
    Object? time = _keep,
    RepeatRule? repeat,
    LocalDate? startDate,
    Object? defaultTaskId = _keep,
  }) => _db.transaction(() async {
    final old = await (_db.select(
      _db.tasks,
    )..where((t) => t.id.equals(item.def.id))).getSingleOrNull();
    if (old == null) throw StateError('Görev bulunamadı: ${item.def.id}');

    final nextTitle = (title ?? item.def.title).trim();
    if (nextTitle.isEmpty) throw ArgumentError.value(title, 'title', 'Boş olamaz');

    final nextStartDate = startDate ?? item.def.startDate;
    if (!isLocalDate(nextStartDate)) {
      throw ArgumentError.value(nextStartDate, 'startDate', 'Geçersiz tarih');
    }

    final nextNote = _normalizeNote(identical(note, _keep) ? item.note : note as String?);
    final nextTime = _normalizeTime(identical(time, _keep) ? item.def.time : time as String?);
    final nextRepeat = encodeRepeatRule(repeat ?? item.def.repeatRule);
    final nextDefaultTaskId = identical(defaultTaskId, _keep)
        ? old.defaultTaskId
        : defaultTaskId as String?;

    final row = old.copyWith(
      title: nextTitle,
      note: Value(nextNote),
      time: Value(nextTime),
      repeatRule: nextRepeat,
      startDate: nextStartDate,
      defaultTaskId: Value(nextDefaultTaskId),
      updatedAt: _iso(_clock()),
    );
    await _writeTask(row);
  });

  /// Görevi durdurur (`active: false`) veya sürdürür (`active: true`); geçmiş tamamlamalar kalır.
  Future<void> setActive(String id, {required bool active}) => _db.transaction(() async {
    final old = await (_db.select(_db.tasks)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (old == null) throw StateError('Görev bulunamadı: $id');
    if (old.isActive == active) return;

    final row = old.copyWith(isActive: active, updatedAt: _iso(_clock()));
    await _writeTask(row);
  });

  /// Görevi ve tüm tamamlamalarını yerelden siler; her biri için outbox'a `delete` yazar.
  /// Geri al için silinen görevlerin ilk oluşturulma zamanı (liste sırası korunur).
  final _deletedCreatedAt = <String, String>{};

  Future<void> delete(String id) => _db.transaction(() async {
    final existing = await (_db.select(_db.tasks)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing != null) _deletedCreatedAt[id] = existing.createdAt;
    final completions = await (_db.select(
      _db.taskCompletions,
    )..where((t) => t.taskId.equals(id))).get();
    await (_db.delete(_db.taskCompletions)..where((t) => t.taskId.equals(id))).go();
    for (final c in completions) {
      await _enqueue('task_completions', c.id, 'delete', {'id': c.id});
    }
    await (_db.delete(_db.tasks)..where((t) => t.id.equals(id))).go();
    await _enqueue('tasks', id, 'delete', {'id': id});
  });

  /// Silinen görevi ve tamamlamalarını aynı kimliklerle geri yazar; outbox'ta
  /// `tasks.upsert` ve `task_completions.upsert` durumuna getirir.
  Future<void> restore(TaskItem item, List<TaskCompletion> completions) =>
      _db.transaction(() async {
        final userId = _requireUserId;
        final trimmedTitle = item.def.title.trim();
        if (trimmedTitle.isEmpty) {
          throw ArgumentError.value(item.def.title, 'title', 'Boş olamaz');
        }
        if (!isLocalDate(item.def.startDate)) {
          throw ArgumentError.value(item.def.startDate, 'startDate', 'Geçersiz tarih');
        }
        final normalizedNote = _normalizeNote(item.note);
        final normalizedTime = _normalizeTime(item.def.time);
        final repeatJson = encodeRepeatRule(item.def.repeatRule);

        String? defaultTaskId;
        final slug = item.defaultSlug;
        if (slug != null) {
          final dt = await (_db.select(
            _db.defaultTasks,
          )..where((d) => d.slug.equals(slug))).getSingleOrNull();
          defaultTaskId = dt?.id;
        }

        final nowIso = _iso(_clock());
        final row = Task(
          id: item.def.id,
          userId: userId,
          title: trimmedTitle,
          note: normalizedNote,
          time: normalizedTime,
          repeatRule: repeatJson,
          startDate: item.def.startDate,
          defaultTaskId: defaultTaskId,
          isActive: item.def.isActive,
          createdAt: _deletedCreatedAt.remove(item.def.id) ?? nowIso,
          updatedAt: nowIso,
        );
        await _writeTask(row);

        final seenDates = <LocalDate>{};
        for (final c in completions) {
          if (c.taskId != item.def.id || !isLocalDate(c.localDate) || !seenDates.add(c.localDate)) {
            continue;
          }
          final cRow = d.TaskCompletion(
            id: completionId(c.taskId, c.localDate),
            userId: userId,
            taskId: c.taskId,
            localDate: c.localDate,
            completedAt: nowIso,
            updatedAt: nowIso,
          );
          await _db.into(_db.taskCompletions).insertOnConflictUpdate(cRow);
          await _enqueue('task_completions', cRow.id, 'upsert', _completionPayload(cRow));
        }
      });

  /// Görevin [date] günündeki tamamlamasını ekler veya siler (idempotent, deterministik v5 kimlik).
  Future<void> setCompleted(String taskId, LocalDate date, {required bool completed}) =>
      _db.transaction(() async {
        final userId = _requireUserId;
        if (!isLocalDate(date)) throw ArgumentError.value(date, 'date', 'Geçersiz tarih');

        final existing =
            await (_db.select(_db.taskCompletions)
                  ..where((t) => t.taskId.equals(taskId) & t.localDate.equals(date))
                  ..limit(1))
                .getSingleOrNull();

        if (completed) {
          if (existing != null) return;
          final nowIso = _iso(_clock());
          final row = d.TaskCompletion(
            id: completionId(taskId, date),
            userId: userId,
            taskId: taskId,
            localDate: date,
            completedAt: nowIso,
            updatedAt: nowIso,
          );
          await _db.into(_db.taskCompletions).insertOnConflictUpdate(row);
          await _enqueue('task_completions', row.id, 'upsert', _completionPayload(row));
          return;
        }

        if (existing == null) return;
        await (_db.delete(_db.taskCompletions)..where((t) => t.id.equals(existing.id))).go();
        await _enqueue('task_completions', existing.id, 'delete', {'id': existing.id});
      });
}
