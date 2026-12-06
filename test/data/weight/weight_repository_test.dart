import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/profile/profile_repository.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/data/sync/outbox_queue.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:uuid/uuid.dart';

const _uid = '00000000-0000-0000-0000-000000000001';
const _ts = '2026-12-01T00:00:00.000Z';

void main() {
  // todayProvider AppLifecycleListener kullanır; bağlayıcı gerekir.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);

  late AppDatabase db;
  late OutboxRepository outbox;
  late ProfileRepository profiles;
  late WeightRepository repo;
  late DateTime now;

  Future<void> seedProfile({double? weightKg = 80, String timezone = 'Europe/Istanbul'}) => db
      .into(db.profiles)
      .insertOnConflictUpdate(
        ProfilesCompanion.insert(
          userId: _uid,
          weightKg: Value(weightKg),
          timezone: Value(timezone),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<double?> profileWeight() async =>
      (await (db.select(db.profiles)..where((t) => t.userId.equals(_uid))).getSingle()).weightKg;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 12, 4, 9, 30);
    profiles = ProfileRepository(db, outbox, clock: () => now);
    repo = WeightRepository(db, outbox, profiles, userId: _uid, clock: () => now);
    await seedProfile();
  });

  tearDown(() => db.close());

  test('same day same id', () async {
    const date = '2026-12-04';
    final expectedId = const Uuid().v5(Namespace.url.value, 'missionfit:wl:$_uid:$date');
    expect(WeightRepository.logId(_uid, date), expectedId);

    await repo.log(date, 79.4);
    now = now.add(const Duration(hours: 2));
    await repo.log(date, 78.9);

    final rows = await db.select(db.weightLogs).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, expectedId);
    expect(rows.single.loggedOn, date);
    expect(rows.single.weightKg, 78.9);
    expect(rows.single.createdAt, '2026-12-04T09:30:00.000Z');
    expect(rows.single.updatedAt, '2026-12-04T11:30:00.000Z');
    expect(await profileWeight(), 78.9);
  });

  test('log newest updates profile', () async {
    await repo.log('2026-12-02', 79.5);
    expect(await profileWeight(), 79.5);

    await repo.log('2026-12-04', 78.4);
    expect(await profileWeight(), 78.4);

    // En yeni günle eşit tarihte güncelleme de profili günceller.
    await repo.log('2026-12-04', 78.2);
    expect(await profileWeight(), 78.2);
  });

  test('edit older keeps profile', () async {
    await repo.log('2026-12-04', 78.4);
    expect(await profileWeight(), 78.4);

    await repo.log('2026-12-01', 81.0);
    expect(await profileWeight(), 78.4);

    final entries = await repo.watchAll().first;
    expect(entries, [
      const WeightEntry(date: '2026-12-01', kg: 81.0),
      const WeightEntry(date: '2026-12-04', kg: 78.4),
    ]);
  });

  test('delete newest reverts profile', () async {
    await repo.log('2026-12-01', 80.5);
    await repo.log('2026-12-04', 78.4);
    expect(await profileWeight(), 78.4);

    final deleted = await repo.delete('2026-12-04');
    expect(deleted, const WeightEntry(date: '2026-12-04', kg: 78.4));
    expect(await profileWeight(), 80.5);
    expect(await repo.watchAll().first, [const WeightEntry(date: '2026-12-01', kg: 80.5)]);
  });

  test('delete only entry keeps profile', () async {
    await repo.log('2026-12-04', 77.2);
    expect(await profileWeight(), 77.2);

    final deleted = await repo.delete('2026-12-04');
    expect(deleted, const WeightEntry(date: '2026-12-04', kg: 77.2));
    expect(await profileWeight(), 77.2);
    expect(await repo.watchAll().first, isEmpty);
  });

  test('delete older keeps profile and missing returns null', () async {
    await repo.log('2026-12-01', 80.0);
    await repo.log('2026-12-04', 78.0);

    final deleted = await repo.delete('2026-12-01');
    expect(deleted, const WeightEntry(date: '2026-12-01', kg: 80.0));
    expect(await profileWeight(), 78.0);

    expect(await repo.delete('2026-12-02'), isNull);
  });

  test('outbox ops for upsert and delete', () async {
    const date = '2026-12-04';
    final id = WeightRepository.logId(_uid, date);
    await repo.log(date, 78.4);

    var ops = await outbox.pending();
    var byKey = {for (final op in ops) op.key: op};
    expect(byKey['weight_logs:$id']?.type, 'weight_logs.upsert');
    expect(byKey['weight_logs:$id']?.payload, {
      'id': id,
      'user_id': _uid,
      'logged_on': date,
      'weight_kg': 78.4,
    });
    expect(byKey['profiles:$_uid']?.type, 'profiles.upsert');
    expect(byKey['profiles:$_uid']?.payload['weight_kg'], 78.4);

    await outbox.remove(byKey['weight_logs:$id']!.opId);
    await outbox.remove(byKey['profiles:$_uid']!.opId);

    await repo.delete(date);
    ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.type, 'weight_logs.delete');
    expect(ops.single.key, 'weight_logs:$id');
    expect(ops.single.payload, {'id': id});
  });

  test('aralık dışı veya geçersiz tarih ArgumentError fırlatır', () async {
    await expectLater(repo.log('2026-12-04', 29.9), throwsArgumentError);
    await expectLater(repo.log('2026-12-04', 300.1), throwsArgumentError);
    await expectLater(repo.log('2026-12-04', double.nan), throwsArgumentError);
    await expectLater(repo.log('2026-13-40', 70.0), throwsArgumentError);
  });

  test('log date uses profile timezone', () async {
    // 22:00 UTC → UTC'de 2026-12-04, Europe/Istanbul (+03:00)'da 2026-12-05.
    now = DateTime.utc(2026, 12, 4, 22, 0);
    await seedProfile(weightKg: 80, timezone: 'Europe/Istanbul');

    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        signedInUserIdProvider.overrideWithValue(_uid),
        clockProvider.overrideWithValue(() => now),
        // Uzak çekme olmadan yerel profil deposu (Supabase istemcisi testte yok).
        profileRepositoryProvider.overrideWithValue(profiles),
      ],
    );
    addTearDown(c.dispose);

    // Profil akışının Europe/Istanbul değerini yaymasını bekle.
    // Riverpod 3 dinleyicisiz sağlayıcıyı duraklatır; akışı canlı tut.
    c.listen(profileProvider, (_, _) {});
    await c.read(profileProvider.future);
    final today = c.read(todayProvider).date;
    expect(today, '2026-12-05');

    await c.read(weightRepositoryProvider).log(today, 76.5);
    final entries = await c.read(weightRepositoryProvider).watchAll().first;
    expect(entries, [const WeightEntry(date: '2026-12-05', kg: 76.5)]);
  });

  test('log does not fetch profile inside transaction', () async {
    await db.delete(db.profiles).go();
    var fetchCount = 0;
    late List<WeightLog> weightRowsAtFetch;
    late List<OutboxOp> outboxAtFetch;
    final remoteProfiles = ProfileRepository(
      db,
      outbox,
      clock: () => now,
      fetchRemote: (uid) async {
        fetchCount++;
        weightRowsAtFetch = await db.select(db.weightLogs).get();
        outboxAtFetch = await outbox.pending();
        return {
          'user_id': uid,
          'weight_kg': 80.0,
          'timezone': 'Europe/Istanbul',
          'created_at': _ts,
          'updated_at': _ts,
        };
      },
    );
    final remoteRepo = WeightRepository(db, outbox, remoteProfiles, userId: _uid, clock: () => now);

    await remoteRepo.log('2026-12-04', 77.5);

    expect(fetchCount, 1);
    expect(weightRowsAtFetch, isEmpty);
    expect(outboxAtFetch, isEmpty);
    expect(await profileWeight(), 77.5);
  });
}
