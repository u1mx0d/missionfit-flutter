import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart' hide TaskCompletion;
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/data/tasks/task_queries.dart';
import 'package:missionfit/data/tasks/task_repository.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:uuid/uuid.dart';

const uid = '00000000-0000-0000-0000-000000000001';

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late TaskRepository repo;
  late DateTime now;
  late int ids;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 12, 4, 9, 30);
    ids = 0;
    repo = TaskRepository(db, outbox, userId: uid, clock: () => now, newId: () => 'id-${++ids}');
  });

  tearDown(() => db.close());

  group('create', () {
    test('create enqueues upsert', () async {
      final id = await repo.create(
        title: '  Antrenman yap  ',
        note: '  Güçlenmek için  ',
        time: '18:30',
        repeat: const Weekly([5, 1, 3]),
        startDate: '2026-12-04',
        defaultTaskId: 'dt-workout',
      );

      expect(id, 'id-1');

      final row = await db.select(db.tasks).getSingle();
      expect(row.id, 'id-1');
      expect(row.userId, uid);
      expect(row.title, 'Antrenman yap');
      expect(row.note, 'Güçlenmek için');
      expect(row.time, '18:30');
      expect(row.repeatRule, '{"type":"weekly","days":[1,3,5]}');
      expect(row.startDate, '2026-12-04');
      expect(row.defaultTaskId, 'dt-workout');
      expect(row.isActive, isTrue);
      expect(row.createdAt, '2026-12-04T09:30:00.000Z');
      expect(row.updatedAt, '2026-12-04T09:30:00.000Z');

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'tasks.upsert');
      expect(ops.single.key, 'tasks:id-1');
      expect(ops.single.payload, {
        'id': 'id-1',
        'user_id': uid,
        'title': 'Antrenman yap',
        'note': 'Güçlenmek için',
        'time': '18:30',
        'repeat_rule': '{"type":"weekly","days":[1,3,5]}',
        'start_date': '2026-12-04',
        'default_task_id': 'dt-workout',
        'is_active': true,
      });
      expect(ops.single.payload.containsKey('created_at'), isFalse);
      expect(ops.single.payload.containsKey('updated_at'), isFalse);
    });

    test('daily ve once tekrar kurallarını JSON olarak yazar', () async {
      await repo.create(title: 'Su iç', repeat: const Daily(), startDate: '2026-12-04');
      await repo.create(title: 'Tek seferlik', repeat: const Once(), startDate: '2026-12-05');

      final rows = await db.select(db.tasks).get();
      expect(rows.map((r) => r.repeatRule), ['{"type":"daily"}', '{"type":"once"}']);
    });
  });

  group('update', () {
    test('alanları günceller, not/saati temizleyebilir ve outbox\'a upsert yazar', () async {
      final id = await repo.create(
        title: 'Vitamin',
        note: 'Enerji',
        time: '09:00',
        repeat: const Daily(),
        startDate: '2026-12-04',
        defaultTaskId: 'dt-vit',
      );

      final item = TaskItem(
        def: TaskDef(
          id: id,
          title: 'Vitamin',
          time: '09:00',
          repeatRule: const Daily(),
          startDate: '2026-12-04',
          isActive: true,
        ),
        note: 'Enerji',
        defaultSlug: 'vitamin',
      );

      now = DateTime.utc(2026, 12, 4, 11, 0);
      await repo.update(
        item,
        title: 'D Vitamini',
        note: null,
        time: null,
        repeat: const Once(),
        startDate: '2026-12-05',
      );

      final row = await db.select(db.tasks).getSingle();
      expect(row.title, 'D Vitamini');
      expect(row.note, isNull);
      expect(row.time, isNull);
      expect(row.repeatRule, '{"type":"once"}');
      expect(row.startDate, '2026-12-05');
      expect(row.defaultTaskId, 'dt-vit');
      expect(row.isActive, isTrue);
      expect(row.createdAt, '2026-12-04T09:30:00.000Z');
      expect(row.updatedAt, '2026-12-04T11:00:00.000Z');

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'tasks.upsert');
      expect(ops.single.payload['title'], 'D Vitamini');
      expect(ops.single.payload['note'], isNull);
      expect(ops.single.payload['time'], isNull);
      expect(ops.single.payload['repeat_rule'], '{"type":"once"}');
    });
  });

  group('setCompleted', () {
    test('setCompleted is idempotent and uses v5 id', () async {
      const taskId = 'task-1';
      const date = '2026-12-04';
      final expectedId = const Uuid().v5(Namespace.url.value, 'missionfit:tc:$taskId:$date');

      await repo.setCompleted(taskId, date, completed: true);
      await repo.setCompleted(taskId, date, completed: true);

      final rows = await db.select(db.taskCompletions).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, expectedId);
      expect(rows.single.userId, uid);
      expect(rows.single.taskId, taskId);
      expect(rows.single.localDate, date);
      expect(rows.single.completedAt, '2026-12-04T09:30:00.000Z');
      expect(rows.single.updatedAt, '2026-12-04T09:30:00.000Z');

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'task_completions.upsert');
      expect(ops.single.key, 'task_completions:$expectedId');
      expect(ops.single.payload, {
        'id': expectedId,
        'user_id': uid,
        'task_id': taskId,
        'local_date': date,
        'completed_at': '2026-12-04T09:30:00.000Z',
      });
      expect(ops.single.payload.containsKey('updated_at'), isFalse);
    });

    test('setCompleted false deletes', () async {
      const taskId = 'task-1';
      const date = '2026-12-04';
      final expectedId = const Uuid().v5(Namespace.url.value, 'missionfit:tc:$taskId:$date');

      await repo.setCompleted(taskId, date, completed: false);
      expect(await outbox.pending(), isEmpty);

      await repo.setCompleted(taskId, date, completed: true);
      await repo.setCompleted(taskId, date, completed: false);

      expect(await db.select(db.taskCompletions).get(), isEmpty);
      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'task_completions.delete');
      expect(ops.single.key, 'task_completions:$expectedId');
      expect(ops.single.payload, {'id': expectedId});
    });
  });

  group('delete ve setActive', () {
    test('delete removes completions', () async {
      final taskId = await repo.create(
        title: 'Su iç',
        repeat: const Daily(),
        startDate: '2026-12-01',
      );
      final otherTaskId = await repo.create(
        title: 'Yürüyüş',
        repeat: const Daily(),
        startDate: '2026-12-01',
      );

      await repo.setCompleted(taskId, '2026-12-03', completed: true);
      await repo.setCompleted(taskId, '2026-12-04', completed: true);
      await repo.setCompleted(otherTaskId, '2026-12-04', completed: true);

      final c1Id = TaskRepository.completionId(taskId, '2026-12-03');
      final c2Id = TaskRepository.completionId(taskId, '2026-12-04');
      final otherCompId = TaskRepository.completionId(otherTaskId, '2026-12-04');

      await repo.delete(taskId);

      final remainingTasks = await db.select(db.tasks).get();
      expect(remainingTasks.map((t) => t.id), [otherTaskId]);

      final remainingCompletions = await db.select(db.taskCompletions).get();
      expect(remainingCompletions.map((c) => c.id), [otherCompId]);

      final ops = await outbox.pending();
      final byKey = {for (final op in ops) op.key: op};
      expect(byKey['tasks:$taskId']?.type, 'tasks.delete');
      expect(byKey['tasks:$taskId']?.payload, {'id': taskId});
      expect(byKey['task_completions:$c1Id']?.type, 'task_completions.delete');
      expect(byKey['task_completions:$c1Id']?.payload, {'id': c1Id});
      expect(byKey['task_completions:$c2Id']?.type, 'task_completions.delete');
      expect(byKey['task_completions:$c2Id']?.payload, {'id': c2Id});
      expect(byKey['tasks:$otherTaskId']?.type, 'tasks.upsert');
      expect(byKey['task_completions:$otherCompId']?.type, 'task_completions.upsert');
    });

    test('pause keeps completions', () async {
      final taskId = await repo.create(
        title: 'Esneme',
        repeat: const Daily(),
        startDate: '2026-12-01',
      );
      await repo.setCompleted(taskId, '2026-12-04', completed: true);

      await repo.setActive(taskId, active: false);

      final task = await db.select(db.tasks).getSingle();
      expect(task.isActive, isFalse);

      final completions = await db.select(db.taskCompletions).get();
      expect(completions, hasLength(1));

      final ops = await outbox.pending();
      expect(ops.where((o) => o.type == 'task_completions.delete'), isEmpty);
      final taskOp = ops.singleWhere((o) => o.key == 'tasks:$taskId');
      expect(taskOp.type, 'tasks.upsert');
      expect(taskOp.payload['is_active'], false);

      await repo.setActive(taskId, active: true);
      final resumed = await db.select(db.tasks).getSingle();
      expect(resumed.isActive, isTrue);
    });
  });

  group('restore', () {
    test('restore keeps original createdAt so list order is unchanged', () async {
      final taskId = await repo.create(
        title: 'Vitamin al',
        repeat: const Daily(),
        startDate: '2026-12-01',
      );
      final original = (await db.select(db.tasks).getSingle()).createdAt;
      now = now.add(const Duration(hours: 3));

      await repo.delete(taskId);
      await repo.restore(
        TaskItem(
          def: TaskDef(
            id: taskId,
            title: 'Vitamin al',
            time: null,
            repeatRule: const Daily(),
            startDate: '2026-12-01',
            isActive: true,
          ),
        ),
        const [],
      );

      expect((await db.select(db.tasks).getSingle()).createdAt, original);
    });

    test('restore recreates deleted task and completions and enqueues upserts', () async {
      await db
          .into(db.defaultTasks)
          .insert(
            DefaultTasksCompanion.insert(
              id: 'dt-vit',
              slug: 'vitamin',
              titleTr: 'Vitamin al',
              category: 'saglik',
              createdAt: '2026-12-01T00:00:00Z',
            ),
          );

      final taskId = await repo.create(
        title: 'Vitamin al',
        note: 'Kışın enerji',
        time: '09:00',
        repeat: const Weekly([1, 3, 5]),
        startDate: '2026-12-01',
        defaultTaskId: 'dt-vit',
      );
      await repo.setActive(taskId, active: false);
      await repo.setCompleted(taskId, '2026-12-02', completed: true);
      await repo.setCompleted(taskId, '2026-12-04', completed: true);

      final item = TaskItem(
        def: TaskDef(
          id: taskId,
          title: 'Vitamin al',
          time: '09:00',
          repeatRule: const Weekly([1, 3, 5]),
          startDate: '2026-12-01',
          isActive: false,
        ),
        note: 'Kışın enerji',
        defaultSlug: 'vitamin',
      );
      final completions = [
        TaskCompletion(taskId, '2026-12-02'),
        TaskCompletion(taskId, '2026-12-04'),
      ];

      await repo.delete(taskId);
      expect(await db.select(db.tasks).get(), isEmpty);
      expect(await db.select(db.taskCompletions).get(), isEmpty);

      now = DateTime.utc(2026, 12, 4, 10, 0);
      await repo.restore(item, completions);

      final restoredTask = await db.select(db.tasks).getSingle();
      expect(restoredTask.id, taskId);
      expect(restoredTask.userId, uid);
      expect(restoredTask.title, 'Vitamin al');
      expect(restoredTask.note, 'Kışın enerji');
      expect(restoredTask.time, '09:00');
      expect(restoredTask.repeatRule, '{"type":"weekly","days":[1,3,5]}');
      expect(restoredTask.startDate, '2026-12-01');
      expect(restoredTask.defaultTaskId, 'dt-vit');
      expect(restoredTask.isActive, isFalse);

      final restoredCompletions = await db.select(db.taskCompletions).get();
      expect(restoredCompletions, hasLength(2));
      expect(restoredCompletions.map((c) => c.localDate).toSet(), {'2026-12-02', '2026-12-04'});

      final ops = await outbox.pending();
      final byKey = {for (final op in ops) op.key: op};
      final c1Id = TaskRepository.completionId(taskId, '2026-12-02');
      final c2Id = TaskRepository.completionId(taskId, '2026-12-04');
      expect(byKey['tasks:$taskId']?.type, 'tasks.upsert');
      expect(byKey['tasks:$taskId']?.payload['title'], 'Vitamin al');
      expect(byKey['tasks:$taskId']?.payload['is_active'], false);
      expect(byKey['tasks:$taskId']?.payload['default_task_id'], 'dt-vit');
      expect(byKey['task_completions:$c1Id']?.type, 'task_completions.upsert');
      expect(byKey['task_completions:$c2Id']?.type, 'task_completions.upsert');
    });
  });
}
