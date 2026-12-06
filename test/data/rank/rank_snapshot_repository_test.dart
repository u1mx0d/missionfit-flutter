import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/rank/rank_snapshot_repository.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:uuid/uuid.dart';

const _uid = '00000000-0000-0000-0000-000000000001';

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late RankSnapshotRepository repo;
  late DateTime now;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    now = DateTime.utc(2026, 12, 4, 9, 30);
    repo = RankSnapshotRepository(db, outbox, userId: _uid, clock: () => now);
  });

  tearDown(() => db.close());

  test('snapshot save skips unchanged', () async {
    const day = '2026-12-04';
    final expectedId = const Uuid().v5(Namespace.url.value, 'missionfit:rs:$_uid:$day');
    const scores = {'chest': 120, 'back': 90, 'shoulders': 60, 'arms': 30, 'core': 0, 'legs': 150};

    final firstSaved = await repo.save(
      day,
      engineVersion: 1,
      generalScore: 420,
      regionScores: scores,
    );
    expect(firstSaved, isTrue);

    var rows = await db.select(db.rankSnapshots).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, expectedId);
    expect(rows.single.userId, _uid);
    expect(rows.single.day, day);
    expect(rows.single.engineVersion, 1);
    expect(rows.single.generalScore, 420);
    expect(jsonDecode(rows.single.regionScores), scores);

    var ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.key, 'rank_snapshots:$expectedId');
    expect(ops.single.type, 'rank_snapshots.upsert');
    expect(ops.single.payload['id'], expectedId);
    expect(ops.single.payload['user_id'], _uid);
    expect(ops.single.payload['day'], day);
    expect(ops.single.payload['engine_version'], 1);
    expect(ops.single.payload['general_score'], 420);
    final rawPayloadRegions = ops.single.payload['region_scores'];
    expect(rawPayloadRegions is String ? jsonDecode(rawPayloadRegions) : rawPayloadRegions, scores);
    await outbox.remove(ops.single.opId);

    // Aynı değerlerle ikinci çağrı yazmamalı ve outbox'a yeni işlem eklememeli.
    now = now.add(const Duration(hours: 1));
    final secondSaved = await repo.save(
      day,
      engineVersion: 1,
      generalScore: 420,
      regionScores: Map.of(scores),
    );
    expect(secondSaved, isFalse);
    expect(await outbox.pending(), isEmpty);
    rows = await db.select(db.rankSnapshots).get();
    expect(rows, hasLength(1));
    expect(rows.single.updatedAt, '2026-12-04T09:30:00.000Z');

    // Değer değişince true döner ve tek satırı günceller + outbox'a upsert ekler.
    const updatedScores = {
      'chest': 150,
      'back': 90,
      'shoulders': 60,
      'arms': 30,
      'core': 0,
      'legs': 150,
    };
    final thirdSaved = await repo.save(
      day,
      engineVersion: 1,
      generalScore: 428,
      regionScores: updatedScores,
    );
    expect(thirdSaved, isTrue);

    rows = await db.select(db.rankSnapshots).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, expectedId);
    expect(rows.single.generalScore, 428);
    expect(jsonDecode(rows.single.regionScores), updatedScores);
    expect(rows.single.updatedAt, '2026-12-04T10:30:00.000Z');

    ops = await outbox.pending();
    expect(ops, hasLength(1));
    expect(ops.single.key, 'rank_snapshots:$expectedId');
    expect(ops.single.type, 'rank_snapshots.upsert');
    await outbox.remove(ops.single.opId);

    // Yalnızca bölge puanı değiştiğinde de güncelleme yapılmalı.
    final regionOnlyChanged = await repo.save(
      day,
      engineVersion: 1,
      generalScore: 428,
      regionScores: {...updatedScores, 'legs': 180},
    );
    expect(regionOnlyChanged, isTrue);
    expect(await outbox.pending(), hasLength(1));
  });
}
