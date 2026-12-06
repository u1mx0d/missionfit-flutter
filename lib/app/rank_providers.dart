import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rank_engine/rank_engine.dart';

import '../data/body/measurement_repository.dart';
import '../data/sync/remote_gateway.dart' show syncTables;
import '../data/rank/rank_snapshot_repository.dart';
import '../domain/calories.dart';
import '../domain/dates.dart';
import '../domain/muscle_coverage.dart';
import 'food_providers.dart';
import 'profile_controller.dart';
import 'session_controller.dart';
import 'providers.dart';
import 'today_provider.dart';
import 'weight_providers.dart';
import 'workout_providers.dart';

// UI katmanı veri katmanını içe aktaramaz; ölçüm ve rank tipleri buradan açılır.
export 'package:rank_engine/rank_engine.dart'
    show
        BodyFacts,
        RankRegion,
        RankResult,
        RankSex,
        RankTier,
        RegionRank,
        TierScore,
        navyBodyFatPct,
        rankTierNames;

export '../data/body/measurement_repository.dart' show BodyMeasurementEntry, MeasurementRepository;

/// Rank ekranındaki 6 bölgenin Türkçe adları.
const rankRegionNames = <RankRegion, String>{
  RankRegion.chest: 'Göğüs',
  RankRegion.back: 'Sırt',
  RankRegion.shoulders: 'Omuz',
  RankRegion.arms: 'Kol',
  RankRegion.core: 'Karın',
  RankRegion.legs: 'Bacak',
};

final measurementRepositoryProvider = Provider<MeasurementRepository>(
  (ref) => MeasurementRepository(
    ref.watch(databaseProvider),
    ref.watch(outboxProvider),
    userId: ref.watch(signedInUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Kullanıcının tüm vücut ölçümleri (tarih artan).
final bodyMeasurementsProvider = StreamProvider<List<BodyMeasurementEntry>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return ref.watch(measurementRepositoryProvider).watchAll();
});

final rankSnapshotRepositoryProvider = Provider<RankSnapshotRepository>(
  (ref) => RankSnapshotRepository(
    ref.watch(databaseProvider),
    ref.watch(outboxProvider),
    userId: ref.watch(signedInUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Yemek kayıtları her değiştiğinde artan sayaç; Future tabanlı sağlayıcılar bunu izleyerek tazelenir.
final foodDataVersionProvider = StreamProvider<int>((ref) async* {
  var version = 0;
  yield version;
  await for (final _ in ref.watch(foodQueriesProvider).watchFoodDataChanges()) {
    yield ++version;
  }
});

/// Bu cihazda en az bir kez tam senkron çekmesi bitti mi: son senkron tablosunun imleci
/// yalnızca önceki tüm tablolar çekildikten sonra yazılır.
final deviceSyncedOnceProvider = FutureProvider<bool>((ref) async {
  ref.watch(sessionControllerProvider.select((s) => s.initialPullDone));
  final db = ref.watch(databaseProvider);
  final row = await (db.select(
    db.syncCursors,
  )..where((c) => c.targetTable.equals(syncTables.last))).getSingleOrNull();
  return row != null;
});

/// Rank verisi güvenilir mi: bu oturumda ilk çekme bitti ya da cihaz daha önce tam senkron
/// oldu. Değilse (yeni cihaz, veri henüz inmedi) snapshot yazılmaz ve basamak kutlaması
/// için son görülen basamak kaydedilmez; yoksa düşük geçici puan sunucudaki kaydı ezer ve
/// veri inince sahte "yeni basamak" kutlaması çıkar.
final rankDataReadyProvider = Provider<bool>((ref) {
  if (ref.watch(sessionControllerProvider.select((s) => s.initialPullDone))) return true;
  return ref.watch(deviceSyncedOnceProvider).value ?? false;
});

RankSex? _toRankSex(Sex? sex) => switch (sex) {
  Sex.male => RankSex.male,
  Sex.female => RankSex.female,
  null => null,
};

MeasurementSource _toMeasurementSource(String source) => MeasurementSource.values.firstWhere(
  (s) => s.name == source,
  orElse: () => MeasurementSource.tape,
);

RankRegion _toRankRegion(BodyRegion region) =>
    RankRegion.values.firstWhere((r) => r.name == region.name);

/// Güncel kullanıcı için genel ve bölgesel rank sonucunu hesaplar; ardından günlük snapshot'ı
/// arka planda kaydeder (hata yutulur).
final rankResultProvider = FutureProvider<RankResult>((ref) async {
  final today = ref.watch(todayProvider.select((t) => t.date));
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) {
    return computeRank(RankInput(today: rankDay(today)));
  }

  ref.watch(workoutDataVersionProvider);
  ref.watch(foodDataVersionProvider);

  final profile = await ref.watch(profileProvider.future);
  final macroTargets = ref.watch(macroTargetsProvider);
  final weights = await ref.watch(weightEntriesProvider.future);
  final measurements = await ref.watch(bodyMeasurementsProvider.future);

  // 90 günlük yeniden oynatma + başlangıç gününün 28 günlük düzen penceresi için pay.
  final from = addDays(today, -(90 + 27));
  final to = today;

  final wq = ref.watch(workoutQueriesProvider);
  final fq = ref.watch(foodQueriesProvider);
  final setsRaw = await wq.rankSets(userId, from: from, to: to);
  final roles = await wq.exerciseRegionRoles();
  final nutrition = await fq.nutritionByDay(userId, from, to);

  final sets = <RankSet>[];
  for (final s in setsRaw) {
    final role = roles[s.exerciseId];
    if (role == null) continue;
    sets.add(
      RankSet(
        day: rankDay(s.day),
        primary: {for (final r in role.primary) _toRankRegion(r)},
        secondary: {for (final r in role.secondary) _toRankRegion(r)},
      ),
    );
  }

  final year = int.parse(today.substring(0, 4));
  final result = computeRank(
    RankInput(
      today: rankDay(today),
      sex: _toRankSex(profile?.sex),
      heightCm: profile?.heightCm,
      profileWeightKg: profile?.weightKg,
      weights: [for (final w in weights) (day: rankDay(w.date), kg: w.kg)],
      measurements: [
        for (final m in measurements)
          RankMeasurement(
            day: rankDay(m.date),
            source: _toMeasurementSource(m.source),
            bodyFatPct: m.bodyFatPct,
            musclePct: m.musclePct,
          ),
      ],
      sets: sets,
      dietDays: [
        for (final e in nutrition.entries)
          DietDay(day: rankDay(e.key), kcal: e.value.kcal, proteinG: e.value.protein),
      ],
      calorieTarget: effectiveCalorieTarget(profile, year),
      proteinTargetG: macroTargets.protein,
    ),
  );

  if (ref.read(rankDataReadyProvider)) {
    unawaited(
      ref
          .read(rankSnapshotRepositoryProvider)
          .save(
            today,
            engineVersion: result.engineVersion,
            generalScore: result.general.score,
            regionScores: {for (final e in result.regions.entries) e.key.name: e.value.score.score},
          )
          .then<void>((_) {}, onError: (_, _) {}),
    );
  }

  return result;
});
