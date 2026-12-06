import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/body/measurement_repository.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:uuid/uuid.dart';

const _uid = '00000000-0000-0000-0000-000000000001';
const _ts = '2026-12-01T00:00:00.000Z';

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late MeasurementRepository repo;
  late DateTime now;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 12, 4, 9, 30);
    repo = MeasurementRepository(db, outbox, userId: _uid, clock: () => now);
  });

  tearDown(() => db.close());

  test('logTape upserts same id on same day', () async {
    const date = '2026-12-04';
    final expectedId = const Uuid().v5(Namespace.url.value, 'missionfit:bm:$_uid:$date:tape');
    expect(MeasurementRepository.measurementId(_uid, date, 'tape'), expectedId);

    await repo.logTape(date, waistCm: 85.0, neckCm: 38.0, bodyFatPct: 17.2);
    now = now.add(const Duration(hours: 2));
    await repo.logTape(date, waistCm: 84.0, neckCm: 38.0, hipCm: 98.0, bodyFatPct: 16.5);

    final rows = await db.select(db.bodyMeasurements).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, expectedId);
    expect(rows.single.userId, _uid);
    expect(rows.single.measuredOn, date);
    expect(rows.single.source, 'tape');
    expect(rows.single.waistCm, 84.0);
    expect(rows.single.neckCm, 38.0);
    expect(rows.single.hipCm, 98.0);
    expect(rows.single.bodyFatPct, 16.5);
    expect(rows.single.createdAt, '2026-12-04T09:30:00.000Z');
    expect(rows.single.updatedAt, '2026-12-04T11:30:00.000Z');
  });

  test('delete then restore keeps same id', () async {
    const date = '2026-12-04';
    final id = MeasurementRepository.measurementId(_uid, date, 'tape');

    await repo.logTape(date, waistCm: 85.0, neckCm: 38.0, bodyFatPct: 17.2);
    var ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.key, 'body_measurements:$id');
    expect(ops.single.type, 'body_measurements.upsert');
    expect(ops.single.payload['id'], id);
    expect(ops.single.payload['user_id'], _uid);
    expect(ops.single.payload['measured_on'], date);
    expect(ops.single.payload['source'], 'tape');
    expect(ops.single.payload['body_fat_pct'], 17.2);
    await outbox.remove(ops.single.opId);

    final deleted = await repo.delete(date);
    expect(deleted, isNotNull);
    expect(deleted!.date, date);
    expect(deleted.source, 'tape');
    expect(deleted.waistCm, 85.0);
    expect(deleted.neckCm, 38.0);
    expect(deleted.hipCm, isNull);
    expect(deleted.bodyFatPct, 17.2);
    expect(await db.select(db.bodyMeasurements).get(), isEmpty);

    ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.key, 'body_measurements:$id');
    expect(ops.single.type, 'body_measurements.delete');
    expect(ops.single.payload, {'id': id});
    await outbox.remove(ops.single.opId);

    await repo.restore(deleted);
    final rows = await db.select(db.bodyMeasurements).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, id);
    expect(rows.single.waistCm, 85.0);
    expect(rows.single.neckCm, 38.0);
    expect(rows.single.bodyFatPct, 17.2);

    ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.key, 'body_measurements:$id');
    expect(ops.single.type, 'body_measurements.upsert');
    expect(ops.single.payload['id'], id);
  });

  test('delete returns null when missing', () async {
    expect(await repo.delete('2026-12-04'), isNull);
    expect(await outbox.pending(), isEmpty);

    await repo.logTape('2026-12-04', waistCm: 85.0, neckCm: 38.0, bodyFatPct: 17.2);
    // Farklı kaynakla silme mevcut 'tape' satırına dokunmaz.
    expect(await repo.delete('2026-12-04', source: 'manual'), isNull);
    expect(await db.select(db.bodyMeasurements).get(), hasLength(1));
  });

  test('watchAll ascending', () async {
    await repo.logTape('2026-12-05', waistCm: 84.0, neckCm: 38.0, bodyFatPct: 16.5);
    await repo.logTape('2026-12-01', waistCm: 86.0, neckCm: 38.0, bodyFatPct: 18.0);
    await repo.logTape('2026-12-03', waistCm: 85.0, neckCm: 38.0, bodyFatPct: 17.2);

    // Başka kullanıcının ölçümü listeye girmemeli.
    await db
        .into(db.bodyMeasurements)
        .insert(
          BodyMeasurementsCompanion.insert(
            id: MeasurementRepository.measurementId('u2', '2026-12-02', 'tape'),
            userId: 'u2',
            measuredOn: '2026-12-02',
            source: 'tape',
            waistCm: const Value(90.0),
            neckCm: const Value(40.0),
            bodyFatPct: 21.0,
            createdAt: _ts,
            updatedAt: _ts,
          ),
        );

    final entries = await repo.watchAll().first;
    expect(entries.map((e) => e.date), ['2026-12-01', '2026-12-03', '2026-12-05']);
    expect(entries.first.waistCm, 86.0);
    expect(entries.first.neckCm, 38.0);
    expect(entries.first.bodyFatPct, 18.0);
    expect(entries.first.source, 'tape');
  });
}
