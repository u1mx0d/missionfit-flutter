/// Rank kurallarının tüm eşikleri ve hızları. Salon ya da yeni uygulama yalnızca bunu verir.
library;

class FatRange {
  const FatRange({
    required this.healthyLow,
    required this.healthyHigh,
    required this.zeroAt,
    required this.floorAt,
    this.floorScore = 0.6,
  });

  /// Bu aralıkta skor 1.0.
  final double healthyLow, healthyHigh;

  /// Üstte skorun 0'a indiği yağ oranı.
  final double zeroAt;

  /// Altta skorun [floorScore]'a indiği yağ oranı; daha altı [floorScore]'da kalır.
  final double floorAt;
  final double floorScore;
}

class FfmiRange {
  const FfmiRange({required this.zeroAt, required this.fullAt});
  final double zeroAt, fullAt;
}

class RankConfig {
  const RankConfig({
    this.engineVersion = 1,
    this.historyDays = 90,
    this.regularityWindowDays = 28,
    this.trainingDaysTarget = 12,
    this.generalRiseMax = 8,
    this.generalFallMax = 4,
    this.regionRiseMax = 30,
    this.regionFallMax = 20,
    this.noMeasurementCap = 599,
    this.measurementStaleDays = 60,
    this.maleFat = const FatRange(healthyLow: 10, healthyHigh: 15, zeroAt: 35, floorAt: 5),
    this.femaleFat = const FatRange(healthyLow: 18, healthyHigh: 24, zeroAt: 45, floorAt: 12),
    this.maleFfmi = const FfmiRange(zeroAt: 17, fullAt: 23),
    this.femaleFfmi = const FfmiRange(zeroAt: 14, fullAt: 19),
    this.bodyFatWeight = 0.6,
    this.bodyWeightInGeneral = 0.5,
    this.trainingWeightInRegularity = 0.5,
    this.regionWeeklySetsTarget = 10,
    this.regionRecentWeight = 0.6,
    this.secondaryCredit = 0.5,
    this.calorieTolerance = 0.10,
  });

  /// Formül değiştikçe artar.
  final int engineVersion;
  final int historyDays;
  final int regularityWindowDays;
  final int trainingDaysTarget;
  final int generalRiseMax, generalFallMax;
  final int regionRiseMax, regionFallMax;
  final int noMeasurementCap;
  final int measurementStaleDays;
  final FatRange maleFat, femaleFat;
  final FfmiRange maleFfmi, femaleFfmi;

  /// Vücut = bodyFatWeight × yağ + (1 − bodyFatWeight) × FFMI.
  final double bodyFatWeight;

  /// Genel hedef = bodyWeightInGeneral × vücut + (1 − …) × düzen.
  final double bodyWeightInGeneral;

  /// Düzen = trainingWeightInRegularity × antrenman + (1 − …) × diyet.
  final double trainingWeightInRegularity;
  final double regionWeeklySetsTarget;

  /// Bölge hedefi = regionRecentWeight × son 7 gün + (1 − …) × 28 gün haftalık ortalama.
  final double regionRecentWeight;
  final double secondaryCredit;
  final double calorieTolerance;
}

const defaultRankConfig = RankConfig();
