import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/data/db/database.dart';

const _uid = 'u1';
const _ts = '2026-01-01T00:00:00Z';

/// Senkron (ya da geçmişten silme) yerel tabloları değiştirince Bugün'ün antrenman
/// sağlayıcıları yeniden hesaplanmalı; yalnız bu cihazda bitirme yetmez.
void main() {
  late AppDatabase db;
  late ProviderContainer c;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        signedInUserIdProvider.overrideWithValue(_uid),
      ],
    );
    c.listen(lastWorkoutProvider, (_, _) {});
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> insertCompleted(String id, String date) => db
      .into(db.workoutSessions)
      .insert(
        WorkoutSessionsCompanion.insert(
          id: id,
          userId: _uid,
          name: const Value('Pull'),
          startedAt: '${date}T10:00:00Z',
          endedAt: Value('${date}T10:45:00Z'),
          localDate: date,
          weekKey: date,
          status: const Value('completed'),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('last workout refreshes when sessions arrive by sync', () async {
    expect(await c.read(lastWorkoutProvider.future), isNull);
    await insertCompleted('s1', '2026-12-04');
    await settle();
    expect((await c.read(lastWorkoutProvider.future))?.sessionId, 's1');
  });

  test('last workout refreshes when the session is deleted', () async {
    await insertCompleted('s1', '2026-12-03');
    await insertCompleted('s2', '2026-12-04');
    await settle();
    expect((await c.read(lastWorkoutProvider.future))?.sessionId, 's2');
    await (db.delete(db.workoutSessions)..where((r) => r.id.equals('s2'))).go();
    await settle();
    expect((await c.read(lastWorkoutProvider.future))?.sessionId, 's1');
  });

  test('set rows arriving after their session bump the data version', () async {
    // goalSessionsProvider bu sayacı izler: senkron önce oturumları, sonra setleri çeker.
    c.listen(workoutDataVersionProvider, (_, _) {});
    await insertCompleted('s1', '2026-12-04');
    await settle();
    final before = c.read(workoutDataVersionProvider).value!;
    await db
        .into(db.sessionSets)
        .insert(
          SessionSetsCompanion.insert(
            id: 'set1',
            userId: _uid,
            sessionId: 's1',
            exerciseId: 'e1',
            exerciseOrder: 0,
            setIndex: 0,
            completedAt: '2026-12-04T10:10:00Z',
            updatedAt: _ts,
          ),
        );
    await settle();
    expect(c.read(workoutDataVersionProvider).value!, greaterThan(before));
  });
}
