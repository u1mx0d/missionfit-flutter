import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/dates.dart';
import '../db/database.dart';
import '../sync/outbox.dart';
import '../sync/outbox_queue.dart';

String _iso(DateTime t) => t.toUtc().toIso8601String();
double _round1(double v) => (v * 10).round() / 10;
double _round2(double v) => (v * 100).round() / 100;

/// Yerel ve UI katmanı için tek vücut ölçümü kaydı.
class BodyMeasurementEntry {
  const BodyMeasurementEntry({
    required this.date,
    required this.source,
    this.waistCm,
    this.neckCm,
    this.hipCm,
    required this.bodyFatPct,
    this.musclePct,
  });

  final LocalDate date;
  final String source;
  final double? waistCm;
  final double? neckCm;
  final double? hipCm;
  final double bodyFatPct;
  final double? musclePct;

  @override
  bool operator ==(Object other) =>
      other is BodyMeasurementEntry &&
      other.date == date &&
      other.source == source &&
      other.waistCm == waistCm &&
      other.neckCm == neckCm &&
      other.hipCm == hipCm &&
      other.bodyFatPct == bodyFatPct &&
      other.musclePct == musclePct;

  @override
  int get hashCode => Object.hash(date, source, waistCm, neckCm, hipCm, bodyFatPct, musclePct);
}

/// Vücut ölçümleri yazımı/okuması: yerel drift satırı + outbox senkronu.
class MeasurementRepository {
  MeasurementRepository(this._db, this._outbox, {String? userId, DateTime Function()? clock})
    : _userId = userId,
      _clock = clock ?? DateTime.now;

  static const minBodyFatPct = 3.0;
  static const maxBodyFatPct = 60.0;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final String? _userId;
  final DateTime Function() _clock;
  int _counter = 0;

  /// İki cihazda da aynı gün ve kaynak için tek satır üreten deterministik UUID v5 kimliği.
  static String measurementId(String userId, LocalDate date, String source) =>
      const Uuid().v5(Namespace.url.value, 'missionfit:bm:$userId:$date:$source');

  String get _requireUserId {
    final uid = _userId;
    if (uid == null) throw StateError('Oturum yok');
    return uid;
  }

  Future<void> _enqueue(String id, String action, Map<String, Object?> payload) {
    final now = _clock();
    return _outbox.enqueue(
      OutboxOp(
        opId: 'body_measurements-$id-${now.microsecondsSinceEpoch}-${_counter++}',
        key: 'body_measurements:$id',
        type: 'body_measurements.$action',
        payload: payload,
        attempts: 0,
        createdAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  // `created_at`/`updated_at` sunucuda damgalanır; yüke girmez.
  Map<String, Object?> _payload(BodyMeasurement r) => {
    'id': r.id,
    'user_id': r.userId,
    'measured_on': r.measuredOn,
    'source': r.source,
    'waist_cm': r.waistCm,
    'neck_cm': r.neckCm,
    'hip_cm': r.hipCm,
    'body_fat_pct': r.bodyFatPct,
    'muscle_pct': r.musclePct,
    'device_name': r.deviceName,
  };

  Future<void> _upsert({
    required LocalDate date,
    required String source,
    double? waistCm,
    double? neckCm,
    double? hipCm,
    required double bodyFatPct,
    double? musclePct,
  }) async {
    final userId = _requireUserId;
    if (!isLocalDate(date)) {
      throw ArgumentError.value(date, 'date', 'Geçersiz tarih');
    }
    if (!bodyFatPct.isFinite || bodyFatPct < minBodyFatPct || bodyFatPct > maxBodyFatPct) {
      throw ArgumentError.value(bodyFatPct, 'bodyFatPct', 'Yağ oranı %3–60 arasında olmalı');
    }
    double? roundCm(double? v, String name) {
      if (v == null) return null;
      if (!v.isFinite || v <= 0) {
        throw ArgumentError.value(v, name, 'Ölçü pozitif olmalı');
      }
      return _round2(v);
    }

    final cleanWaist = roundCm(waistCm, 'waistCm');
    final cleanNeck = roundCm(neckCm, 'neckCm');
    final cleanHip = roundCm(hipCm, 'hipCm');
    final cleanFat = _round1(bodyFatPct);
    final cleanMuscle = musclePct == null ? null : _round1(musclePct);

    await _db.transaction(() async {
      final nowIso = _iso(_clock());
      final existing =
          await (_db.select(_db.bodyMeasurements)
                ..where(
                  (t) =>
                      t.userId.equals(userId) & t.measuredOn.equals(date) & t.source.equals(source),
                )
                ..limit(1))
              .getSingleOrNull();
      final id = existing?.id ?? measurementId(userId, date, source);
      final row = BodyMeasurement(
        id: id,
        userId: userId,
        measuredOn: date,
        source: source,
        waistCm: cleanWaist,
        neckCm: cleanNeck,
        hipCm: cleanHip,
        bodyFatPct: cleanFat,
        musclePct: cleanMuscle,
        deviceName: existing?.deviceName,
        createdAt: existing?.createdAt ?? nowIso,
        updatedAt: nowIso,
      );
      await _db.into(_db.bodyMeasurements).insertOnConflictUpdate(row);
      await _enqueue(id, 'upsert', _payload(row));
    });
  }

  /// [date] günü için mezura ölçümünü ekler veya üzerine yazar.
  Future<void> logTape(
    LocalDate date, {
    required double waistCm,
    required double neckCm,
    double? hipCm,
    required double bodyFatPct,
  }) => _upsert(
    date: date,
    source: 'tape',
    waistCm: waistCm,
    neckCm: neckCm,
    hipCm: hipCm,
    bodyFatPct: bodyFatPct,
  );

  /// [date] günündeki [source] kaynağının ölçümünü siler ve geri alma için döndürür; yoksa `null`.
  Future<BodyMeasurementEntry?> delete(LocalDate date, {String source = 'tape'}) async {
    final userId = _requireUserId;
    if (!isLocalDate(date)) {
      throw ArgumentError.value(date, 'date', 'Geçersiz tarih');
    }

    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.bodyMeasurements)
                ..where(
                  (t) =>
                      t.userId.equals(userId) & t.measuredOn.equals(date) & t.source.equals(source),
                )
                ..limit(1))
              .getSingleOrNull();
      if (existing == null) return null;

      await (_db.delete(_db.bodyMeasurements)..where((t) => t.id.equals(existing.id))).go();
      await _enqueue(existing.id, 'delete', {'id': existing.id});

      return BodyMeasurementEntry(
        date: existing.measuredOn,
        source: existing.source,
        waistCm: existing.waistCm,
        neckCm: existing.neckCm,
        hipCm: existing.hipCm,
        bodyFatPct: existing.bodyFatPct,
        musclePct: existing.musclePct,
      );
    });
  }

  /// Silinmiş bir ölçümü aynı deterministik kimlikle yeniden kaydeder.
  Future<void> restore(BodyMeasurementEntry e) => _upsert(
    date: e.date,
    source: e.source,
    waistCm: e.waistCm,
    neckCm: e.neckCm,
    hipCm: e.hipCm,
    bodyFatPct: e.bodyFatPct,
    musclePct: e.musclePct,
  );

  /// Kullanıcının tüm vücut ölçümlerini tarih artan sırada izler.
  Stream<List<BodyMeasurementEntry>> watchAll() {
    final userId = _userId;
    if (userId == null) return Stream.value(const []);
    return (_db.select(_db.bodyMeasurements)
          ..where((t) => t.userId.equals(userId))
          ..orderBy([(t) => OrderingTerm.asc(t.measuredOn), (t) => OrderingTerm.asc(t.source)]))
        .watch()
        .map(
          (rows) => [
            for (final r in rows)
              BodyMeasurementEntry(
                date: r.measuredOn,
                source: r.source,
                waistCm: r.waistCm,
                neckCm: r.neckCm,
                hipCm: r.hipCm,
                bodyFatPct: r.bodyFatPct,
                musclePct: r.musclePct,
              ),
          ],
        );
  }
}
