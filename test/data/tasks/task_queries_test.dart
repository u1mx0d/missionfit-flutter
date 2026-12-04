import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/tasks/task_queries.dart';
import 'package:missionfit/domain/tasks.dart';

const uid = 'u1';
const ts = '2026-12-04T00:00:00Z';

void main() {
  late AppDatabase db;
  late TaskQueries q;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    q = TaskQueries(db);
  });

  tearDown(() => db.close());

  Future<void> seedDefaultTask(
    String id,
    String slug,
    String titleTr, {
    String category = 'hareket',
    String? suggestedTime,
    String repeatRule = '{"type":"daily"}',
    int sortOrder = 0,
  }) => db
      .into(db.defaultTasks)
      .insert(
        DefaultTasksCompanion.insert(
          id: id,
          slug: slug,
          titleTr: titleTr,
          category: category,
          suggestedTime: Value(suggestedTime),
          repeatRule: Value(repeatRule),
          sortOrder: Value(sortOrder),
          createdAt: ts,
        ),
      );

  Future<void> seedTask(
    String id,
    String title, {
    String userId = uid,
    String? note,
    String? time,
    String repeatRule = '{"type":"daily"}',
    String startDate = '2026-12-01',
    String? defaultTaskId,
    bool isActive = true,
    String createdAt = ts,
  }) => db
      .into(db.tasks)
      .insert(
        TasksCompanion.insert(
          id: id,
          userId: userId,
          title: title,
          note: Value(note),
          time: Value(time),
          repeatRule: Value(repeatRule),
          startDate: startDate,
          defaultTaskId: Value(defaultTaskId),
          isActive: Value(isActive),
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );

  Future<void> seedCompletion(String id, String taskId, String localDate, {String userId = uid}) =>
      db
          .into(db.taskCompletions)
          .insert(
            TaskCompletionsCompanion.insert(
              id: id,
              userId: userId,
              taskId: taskId,
              localDate: localDate,
              completedAt: ts,
              updatedAt: ts,
            ),
          );

  group('watchTasks', () {
    test('watchTasks joins default slug', () async {
      await seedDefaultTask(
        'dt-workout',
        'workout-3x',
        'Antrenman yap',
        repeatRule: '{"type":"weekly","days":[1,3,5]}',
      );
      await seedTask(
        't1',
        'Antrenman yap',
        note: 'Haftada 3 gün',
        time: '18:30',
        repeatRule: '{"type":"weekly","days":[1,3,5]}',
        defaultTaskId: 'dt-workout',
        isActive: true,
        createdAt: '2026-12-01T08:00:00Z',
      );
      await seedTask(
        't2',
        'Eski görev',
        isActive: false,
        repeatRule: '{"type":"once"}',
        createdAt: '2026-12-02T08:00:00Z',
      );
      await seedTask('t_other', 'Başkasının görevi', userId: 'u2');

      final items = await q.watchTasks(uid).first;
      expect(items, hasLength(2));

      expect(items[0].def.id, 't1');
      expect(items[0].def.title, 'Antrenman yap');
      expect(items[0].def.time, '18:30');
      expect(items[0].def.repeatRule, const Weekly([1, 3, 5]));
      expect(items[0].def.isActive, isTrue);
      expect(items[0].note, 'Haftada 3 gün');
      expect(items[0].defaultSlug, 'workout-3x');

      expect(items[1].def.id, 't2');
      expect(items[1].def.repeatRule, const Once());
      expect(items[1].def.isActive, isFalse);
      expect(items[1].defaultSlug, isNull);
    });

    test('yeni görev eklenince akış yeniden yayar', () async {
      final stream = q.watchTasks(uid).map((list) => list.length);
      final expectation = expectLater(stream, emitsInOrder([0, 1]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await seedTask('t1', 'Su iç');
      await expectation;
    });
  });

  group('watchCompletions', () {
    test('yalnızca ilgili kullanıcı ve tarih penceresindeki tamamlamaları izler', () async {
      await seedCompletion('c1', 't1', '2026-12-01');
      await seedCompletion('c2', 't1', '2026-12-07');
      await seedCompletion('c_before', 't1', '2026-11-30');
      await seedCompletion('c_after', 't1', '2026-12-08');
      await seedCompletion('c_other', 't1', '2026-12-04', userId: 'u2');

      final list = await q
          .watchCompletions(uid, const LocalDateRange('2026-12-01', '2026-12-07'))
          .first;
      expect(list, hasLength(2));
      expect(list.map((c) => (c.taskId, c.localDate)), [
        ('t1', '2026-12-01'),
        ('t1', '2026-12-07'),
      ]);
    });
  });

  group('defaultTasks', () {
    test('defaultTasks ordered by sort_order', () async {
      await seedDefaultTask(
        'dt-3',
        'sleep',
        'Erken uyu',
        category: 'zihin',
        suggestedTime: '23:00',
        repeatRule: '{"type":"daily"}',
        sortOrder: 30,
      );
      await seedDefaultTask(
        'dt-1',
        'water',
        'Su iç',
        category: 'saglik',
        suggestedTime: '09:00',
        repeatRule: '{"type":"once"}',
        sortOrder: 10,
      );
      await seedDefaultTask(
        'dt-2',
        'workout-3x',
        'Antrenman yap',
        category: 'hareket',
        suggestedTime: null,
        repeatRule: '{"type":"weekly","days":[1,3,5]}',
        sortOrder: 20,
      );

      final options = await q.defaultTasks();
      expect(options.map((o) => o.id), ['dt-1', 'dt-2', 'dt-3']);
      expect(options[0].slug, 'water');
      expect(options[0].titleTr, 'Su iç');
      expect(options[0].category, 'saglik');
      expect(options[0].suggestedTime, '09:00');
      expect(options[0].repeatRule, const Once());

      expect(options[1].suggestedTime, isNull);
      expect(options[1].repeatRule, const Weekly([1, 3, 5]));

      expect(options[2].repeatRule, const Daily());
    });
  });
}
