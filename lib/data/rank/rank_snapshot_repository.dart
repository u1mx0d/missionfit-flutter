import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/dates.dart';
import '../db/database.dart';
import '../sync/outbox.dart';
import '../sync/outbox_queue.dart';

String _iso(DateTime t) => t.toUtc().toIso8601String();

bool _sameRegionScores(String rawJson, Map<String, int> next) {
  final Object? decoded;
  try {
    decoded = jsonDecode(rawJson);
  } catch (_) {
    return false;
  }
  if (decoded is! Map<String, Object?>) return false;
  if (decoded.length != next.length) return false;
  for (final entry in next.entries) {
    final value = decoded[entry.key];
    if (value is! int || value != entry.value) return false;
  }
  return true;
}

/// Günlük rank özetini yerel drift satırına ve outbox kuyruğuna yazar.
class RankSnapshotRepository {
  RankSnapshotRepository(this._db, this._outbox, {String? userId, DateTime Function()? clock})
    : _userId = userId,
      _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final String? _userId;
  final DateTime Function() _clock;
  int _counter = 0;

  /// Gün başına tek satır üreten deterministik UUID v5 kimliği.
  static String snapshotId(String userId, LocalDate day) =>
      const Uuid().v5(Namespace.url.value, 'missionfit:rs:$userId:$day');

  String get _requireUserId {
    final uid = _userId;
    if (uid == null) throw StateError('Oturum yok');
    return uid;
  }

  Future<void> _enqueue(String id, Map<String, Object?> payload) {
    final now = _clock();
    return _outbox.enqueue(
      OutboxOp(
        opId: 'rank_snapshots-$id-${now.microsecondsSinceEpoch}-${_counter++}',
        key: 'rank_snapshots:$id',
        type: 'rank_snapshots.upsert',
        payload: payload,
        attempts: 0,
        createdAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  // `created_at`/`updated_at` sunucuda damgalanır; `region_scores` sunucuda jsonb olarak Map bekler.
  Map<String, Object?> _payload(RankSnapshot r, Map<String, int> regionScores) => {
    'id': r.id,
    'user_id': r.userId,
    'day': r.day,
    'engine_version': r.engineVersion,
    'general_score': r.generalScore,
    'region_scores': Map<String, int>.from(regionScores),
  };

  /// [day] günü için rank puanlarını kaydeder; mevcut satırla aynıysa yazmaz ve `false` döner.
  Future<bool> save(
    LocalDate day, {
    required int engineVersion,
    required int generalScore,
    required Map<String, int> regionScores,
  }) async {
    final userId = _requireUserId;
    if (!isLocalDate(day)) {
      throw ArgumentError.value(day, 'day', 'Geçersiz tarih');
    }

    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.rankSnapshots)
                ..where((t) => t.userId.equals(userId) & t.day.equals(day))
                ..limit(1))
              .getSingleOrNull();
      if (existing != null &&
          existing.engineVersion == engineVersion &&
          existing.generalScore == generalScore &&
          _sameRegionScores(existing.regionScores, regionScores)) {
        return false;
      }

      final nowIso = _iso(_clock());
      final id = existing?.id ?? snapshotId(userId, day);
      final row = RankSnapshot(
        id: id,
        userId: userId,
        day: day,
        engineVersion: engineVersion,
        generalScore: generalScore,
        regionScores: jsonEncode(regionScores),
        createdAt: existing?.createdAt ?? nowIso,
        updatedAt: nowIso,
      );
      await _db.into(_db.rankSnapshots).insertOnConflictUpdate(row);
      await _enqueue(id, _payload(row, regionScores));
      return true;
    });
  }
}
