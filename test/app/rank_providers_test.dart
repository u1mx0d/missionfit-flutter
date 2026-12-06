import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/rank_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/profile/profile_repository.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

const _uid = '00000000-0000-0000-0000-000000000001';
const _ts = '2026-12-01T00:00:00.000Z';

class _FakeToday extends TodayNotifier {
  _FakeToday(this._initial);
  final Today _initial;

  @override
  Today build() => _initial;

  void setDate(LocalDate date) {
    state = Today(date: date, minutes: 0);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);

  late AppDatabase db;
  late OutboxRepository outbox;
  late DateTime now;
  late ProviderContainer c;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 12, 4, 9, 30);
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        rankDataReadyProvider.overrideWithValue(true),
        signedInUserIdProvider.overrideWithValue(_uid),
        clockProvider.overrideWithValue(() => now),
        // Uzak çekme olmadan yerel profil deposu (Supabase istemcisi testte yok).
        profileRepositoryProvider.overrideWithValue(
          ProfileRepository(db, outbox, clock: () => now),
        ),
        todayProvider.overrideWith(() => _FakeToday(const Today(date: '2026-12-04', minutes: 600))),
      ],
    );
    c.listen(profileProvider, (_, _) {});
    c.listen(rankResultProvider, (_, _) {});
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> seedProfile({String? sex, double? heightCm, double? weightKg}) => db
      .into(db.profiles)
      .insertOnConflictUpdate(
        ProfilesCompanion.insert(
          userId: _uid,
          sex: Value(sex),
          heightCm: Value(heightCm),
          weightKg: Value(weightKg),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedChestExercise() async {
    await db
        .into(db.muscleGroups)
        .insert(
          MuscleGroupsCompanion.insert(
            id: 'm-chest',
            slug: 'chest',
            nameTr: 'Göğüs',
            bodyRegion: 'chest',
            view: 'front',
            createdAt: _ts,
          ),
        );
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: 'bench',
            slug: 'bench',
            nameTr: 'Bench Press',
            nameEn: 'Bench Press',
            equipment: 'barbell',
            type: 'strength',
            tracking: 'weight_reps',
            metValue: 5,
            createdAt: _ts,
          ),
        );
    await db
        .into(db.exerciseMuscles)
        .insert(
          ExerciseMusclesCompanion.insert(
            exerciseId: 'bench',
            muscleGroupId: 'm-chest',
            role: 'primary',
          ),
        );
  }

  Future<void> insertCompletedSet(String sessionId, String date, String exerciseId) async {
    await db
        .into(db.workoutSessions)
        .insert(
          WorkoutSessionsCompanion.insert(
            id: sessionId,
            userId: _uid,
            startedAt: '${date}T10:00:00Z',
            endedAt: Value('${date}T10:45:00Z'),
            localDate: date,
            weekKey: date,
            status: const Value('completed'),
            createdAt: _ts,
            updatedAt: _ts,
          ),
        );
    await db
        .into(db.sessionSets)
        .insert(
          SessionSetsCompanion.insert(
            id: '$sessionId-set1',
            sessionId: sessionId,
            userId: _uid,
            exerciseId: exerciseId,
            exerciseOrder: 0,
            setIndex: 1,
            completedAt: '${date}T10:15:00Z',
            updatedAt: _ts,
          ),
        );
  }

  test('rank recomputes when a set is added', () async {
    await seedProfile();
    await seedChestExercise();
    await settle();

    final before = await c.read(rankResultProvider.future);
    expect(before.general.score, 0);
    expect(before.regions[RankRegion.chest]!.score.score, 0);

    await insertCompletedSet('s1', '2026-12-04', 'bench');
    await settle();

    final after = await c.read(rankResultProvider.future);
    expect(after.general.score, greaterThan(before.general.score));
    expect(
      after.regions[RankRegion.chest]!.score.score,
      greaterThan(before.regions[RankRegion.chest]!.score.score),
    );
    expect(after.trainingDays28, 1);
  });

  test('rollover recomputes and writes new snapshot day', () async {
    await seedProfile();
    await settle();

    await c.read(rankResultProvider.future);
    await settle();

    var snapshots = await db.select(db.rankSnapshots).get();
    expect(snapshots.map((r) => r.day), ['2026-12-04']);

    now = DateTime.utc(2026, 12, 5, 0, 5);
    (c.read(todayProvider.notifier) as _FakeToday).setDate('2026-12-05');
    await settle();
    await c.read(rankResultProvider.future);
    await settle();

    snapshots = await db.select(db.rankSnapshots).get();
    expect(snapshots.map((r) => r.day), unorderedEquals(['2026-12-04', '2026-12-05']));
  });

  test('empty exercise catalog gives zero regions without error', () async {
    await seedProfile();
    await insertCompletedSet('s1', '2026-12-04', 'unknown-ex');
    await settle();

    final result = await c.read(rankResultProvider.future);
    for (final region in RankRegion.values) {
      expect(result.regions[region]!.score.score, 0);
    }
    expect(rankRegionNames.keys, unorderedEquals(RankRegion.values));
  });

  test('measurement changes body score', () async {
    await seedProfile(sex: 'male', heightCm: 180.0, weightKg: 80.0);
    await settle();

    final before = await c.read(rankResultProvider.future);
    expect(before.body, isNull);
    expect(before.latestBody, isNull);

    await c
        .read(measurementRepositoryProvider)
        .logTape('2026-12-04', waistCm: 82.0, neckCm: 38.0, bodyFatPct: 14.0);
    await settle();

    final after = await c.read(rankResultProvider.future);
    expect(after.body, isNotNull);
    expect(after.body!, greaterThan(0));
    expect(after.latestBody, isNotNull);
    expect(after.latestBody!.bodyFatPct, 14.0);
  });

  test('no snapshot before data ready', () async {
    c.dispose(); // kurulumdaki (hazır) konteyner aynı veritabanına yazmasın
    final notReady = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        rankDataReadyProvider.overrideWithValue(false),
        signedInUserIdProvider.overrideWithValue(_uid),
        clockProvider.overrideWithValue(() => now),
        profileRepositoryProvider.overrideWithValue(
          ProfileRepository(db, outbox, clock: () => now),
        ),
        todayProvider.overrideWith(() => _FakeToday(const Today(date: '2026-12-04', minutes: 600))),
      ],
    );
    addTearDown(notReady.dispose);
    notReady.listen(rankResultProvider, (_, _) {});
    await seedProfile();
    await settle();
    await notReady.read(rankResultProvider.future);
    await settle();
    expect(await db.select(db.rankSnapshots).get(), isEmpty);
  });

  test('device synced once counts as ready', () async {
    final fresh = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        signedInUserIdProvider.overrideWithValue(_uid),
      ],
    );
    addTearDown(fresh.dispose);
    expect(await fresh.read(deviceSyncedOnceProvider.future), isFalse);
    await db
        .into(db.syncCursors)
        .insert(SyncCursorsCompanion.insert(targetTable: 'rank_snapshots', cursor: ''));
    fresh.invalidate(deviceSyncedOnceProvider);
    expect(await fresh.read(deviceSyncedOnceProvider.future), isTrue);
  });
}
