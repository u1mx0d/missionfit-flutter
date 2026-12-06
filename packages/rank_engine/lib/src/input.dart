/// Motor girdisi ve çıktısı.
library;

import 'tiers.dart';
import 'types.dart';

class RankMeasurement {
  const RankMeasurement({
    required this.day,
    required this.source,
    required this.bodyFatPct,
    this.musclePct,
  });
  final DateTime day;
  final MeasurementSource source;
  final double bodyFatPct;
  final double? musclePct;
}

/// Tamamlanmış tek set; bölgeler hareketin kas eşlemesinden gelir.
class RankSet {
  const RankSet({required this.day, required this.primary, required this.secondary});
  final DateTime day;
  final Set<RankRegion> primary;
  final Set<RankRegion> secondary;
}

/// Kaydı olan bir günün toplamları.
class DietDay {
  const DietDay({required this.day, required this.kcal, required this.proteinG});
  final DateTime day;
  final double kcal;
  final double proteinG;
}

class RankInput {
  const RankInput({
    required this.today,
    this.sex,
    this.heightCm,
    this.profileWeightKg,
    this.weights = const [],
    this.measurements = const [],
    this.sets = const [],
    this.dietDays = const [],
    this.calorieTarget,
    this.proteinTargetG,
  });
  final DateTime today;
  final RankSex? sex;
  final double? heightCm;
  final double? profileWeightKg;
  final List<({DateTime day, double kg})> weights;
  final List<RankMeasurement> measurements;
  final List<RankSet> sets;
  final List<DietDay> dietDays;

  /// Bugünkü hedefler; geçmiş günlere de uygulanır.
  final int? calorieTarget;
  final int? proteinTargetG;
}

class BodyFacts {
  const BodyFacts({
    required this.day,
    required this.bodyFatPct,
    required this.ffmi,
    required this.source,
    this.musclePct,
  });
  final DateTime day;
  final double bodyFatPct;
  final double ffmi;
  final double? musclePct;
  final MeasurementSource source;
}

class RegionRank {
  const RegionRank({required this.score, required this.change7d, this.daysSinceTrained});
  final TierScore score;
  final int change7d;
  final int? daysSinceTrained;
}

class RankResult {
  const RankResult({
    required this.engineVersion,
    required this.general,
    required this.body,
    required this.training,
    required this.diet,
    required this.trainingDays28,
    required this.dietLoggedDays28,
    required this.dietOnTargetDays28,
    required this.regions,
    required this.weakestRegion,
    required this.history,
    required this.latestBody,
    required this.measurementStale,
    required this.pointsToNextDivision,
    required this.daysToNextDivision,
  });
  final int engineVersion;
  final TierScore general;

  /// Bugünkü bileşenler (0..1); ölçüm yoksa `body` null.
  final double? body;
  final double training;
  final double diet;
  final int trainingDays28;
  final int dietLoggedDays28;

  /// Kalori ±tolerans içinde ve protein hedefte olan günler.
  final int dietOnTargetDays28;
  final Map<RankRegion, RegionRank> regions;
  final RankRegion weakestRegion;

  /// Yeniden oynatmanın genel puanları (başlangıçtan bugüne).
  final List<({DateTime day, int score})> history;
  final BodyFacts? latestBody;
  final bool measurementStale;
  final int pointsToNextDivision;
  final int? daysToNextDivision;
}
