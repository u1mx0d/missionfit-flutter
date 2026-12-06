import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/dates.dart';
import '../../domain/weight_trend.dart';
import '../db/database.dart' hide Profile;
import '../profile/profile_repository.dart';
import '../sync/outbox.dart';
import '../sync/outbox_queue.dart';

String _iso(DateTime t) => t.toUtc().toIso8601String();
double _round2(double v) => (v * 100).round() / 100;

/// Tartı geçmişi yazımı/okuması: yerel drift satırı + outbox + profil kilosu eşitliği.
class WeightRepository {
  WeightRepository(
    this._db,
    this._outbox,
    this._profiles, {
    this._userId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const minWeightKg = 30.0;
  static const maxWeightKg = 300.0;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final ProfileRepository _profiles;
  final String? _userId;
  final DateTime Function() _clock;
  int _counter = 0;

  /// İki cihazda da aynı günün tartısını tek satıra düşüren deterministik UUID v5 kimliği.
  static String logId(String userId, LocalDate date) =>
      const Uuid().v5(Namespace.url.value, 'missionfit:wl:$userId:$date');

  String get _requireUserId {
    final uid = _userId;
    if (uid == null) throw StateError('Oturum yok');
    return uid;
  }

  Future<void> _enqueue(String id, String action, Map<String, Object?> payload) {
    final now = _clock();
    return _outbox.enqueue(
      OutboxOp(
        opId: 'weight_logs-$id-${now.microsecondsSinceEpoch}-${_counter++}',
        key: 'weight_logs:$id',
        type: 'weight_logs.$action',
        payload: payload,
        attempts: 0,
        createdAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  // `created_at`/`updated_at` sunucuda damgalanır; yüke girmez.
  Map<String, Object?> _payload(WeightLog r) => {
    'id': r.id,
    'user_id': r.userId,
    'logged_on': r.loggedOn,
    'weight_kg': r.weightKg,
  };

  Future<WeightLog?> _latestRow(String userId) =>
      (_db.select(_db.weightLogs)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.desc(t.loggedOn)])
            ..limit(1))
          .getSingleOrNull();

  /// [date] günü için [kg] tartısını ekler veya günceller; tarih en yeniyse (veya eşitse)
  /// profilin `weightKg` alanını günceller. [profileChange] verilirse diğer profil
  /// değişiklikleri tek güncellemede birlikte uygulanır.
  Future<void> log(LocalDate date, double kg, {Profile Function(Profile)? profileChange}) async {
    final userId = _requireUserId;
    if (!isLocalDate(date)) {
      throw ArgumentError.value(date, 'date', 'Geçersiz tarih');
    }
    if (!kg.isFinite || kg < minWeightKg || kg > maxWeightKg) {
      throw ArgumentError.value(kg, 'kg', 'Kilo 30–300 kg arasında olmalı');
    }
    final roundedKg = _round2(kg);

    // Yerel profil satırı yoksa ağ isteği transaction dışında yapılır.
    await _profiles.ensureLocal(userId);
    await _db.transaction(() async {
      final nowIso = _iso(_clock());
      final existing =
          await (_db.select(_db.weightLogs)
                ..where((t) => t.userId.equals(userId) & t.loggedOn.equals(date))
                ..limit(1))
              .getSingleOrNull();
      final id = existing?.id ?? logId(userId, date);
      final row = WeightLog(
        id: id,
        userId: userId,
        loggedOn: date,
        weightKg: roundedKg,
        createdAt: existing?.createdAt ?? nowIso,
        updatedAt: nowIso,
      );
      await _db.into(_db.weightLogs).insertOnConflictUpdate(row);
      await _enqueue(id, 'upsert', _payload(row));

      final latest = await _latestRow(userId);
      final isNewest = latest == null || latest.loggedOn.compareTo(date) <= 0;
      if (isNewest || profileChange != null) {
        await _profiles.update(userId, (p) {
          final changed = profileChange != null ? profileChange(p) : p;
          return isNewest ? changed.copyWith(weightKg: roundedKg) : changed;
        });
      }
    });
  }

  /// [date] günündeki tartıyı siler ve geri alma için silinen kaydı döndürür; yoksa `null`.
  /// En yeni kayıt silinirse profil bir önceki kayda döner; hiç kayıt kalmazsa profil değişmez.
  Future<WeightEntry?> delete(LocalDate date) async {
    final userId = _requireUserId;
    if (!isLocalDate(date)) {
      throw ArgumentError.value(date, 'date', 'Geçersiz tarih');
    }

    // Yerel profil satırı yoksa ağ isteği transaction dışında yapılır.
    await _profiles.ensureLocal(userId);
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.weightLogs)
                ..where((t) => t.userId.equals(userId) & t.loggedOn.equals(date))
                ..limit(1))
              .getSingleOrNull();
      if (existing == null) return null;

      final previousLatest = await _latestRow(userId);
      final wasNewest = previousLatest == null || previousLatest.loggedOn == date;

      await (_db.delete(_db.weightLogs)..where((t) => t.id.equals(existing.id))).go();
      await _enqueue(existing.id, 'delete', {'id': existing.id});

      if (wasNewest) {
        final nextLatest = await _latestRow(userId);
        if (nextLatest != null) {
          await _profiles.update(userId, (p) => p.copyWith(weightKg: nextLatest.weightKg));
        }
      }

      return WeightEntry(date: existing.loggedOn, kg: existing.weightKg);
    });
  }

  /// Kullanıcının tüm tartı kayıtlarını tarih artan sırada izler.
  Stream<List<WeightEntry>> watchAll() {
    final userId = _userId;
    if (userId == null) return Stream.value(const []);
    return (_db.select(_db.weightLogs)
          ..where((t) => t.userId.equals(userId))
          ..orderBy([(t) => OrderingTerm.asc(t.loggedOn)]))
        .watch()
        .map((rows) => [for (final r in rows) WeightEntry(date: r.loggedOn, kg: r.weightKg)]);
  }
}
