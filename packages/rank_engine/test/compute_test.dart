import 'package:rank_engine/rank_engine.dart';
import 'package:test/test.dart';

final DateTime _today = rankDay('2026-12-06');

DateTime _daysAgo(int days) => _today.subtract(Duration(days: days));

RankInput base({
  DateTime? today,
  RankSex? sex = RankSex.male,
  double? heightCm = 180,
  double? profileWeightKg = 80,
  List<({DateTime day, double kg})> weights = const [],
  List<RankMeasurement> measurements = const [],
  List<RankSet> sets = const [],
  List<DietDay> dietDays = const [],
  int? calorieTarget = 2500,
  int? proteinTargetG = 160,
}) => RankInput(
  today: today ?? _today,
  sex: sex,
  heightCm: heightCm,
  profileWeightKg: profileWeightKg,
  weights: weights,
  measurements: measurements,
  sets: sets,
  dietDays: dietDays,
  calorieTarget: calorieTarget,
  proteinTargetG: proteinTargetG,
);

List<RankSet> everyDaySets(
  int fromDaysAgo,
  int toDaysAgo, {
  Set<RankRegion> primary = const {RankRegion.chest},
  Set<RankRegion> secondary = const {},
}) => [
  for (var d = fromDaysAgo; d >= toDaysAgo; d--)
    RankSet(day: _daysAgo(d), primary: primary, secondary: secondary),
];

List<DietDay> everyDayDiet(
  int fromDaysAgo,
  int toDaysAgo, {
  double kcal = 2500,
  double proteinG = 160,
}) => [
  for (var d = fromDaysAgo; d >= toDaysAgo; d--)
    DietDay(day: _daysAgo(d), kcal: kcal, proteinG: proteinG),
];

void main() {
  group('computeRank', () {
    test('veri yokken Bronz III ve 0 puan döner', () {
      // Veri yok → genel = 0 (Bronz III), tüm bölgeler = 0 (eşitlikte enum sırası ilk: chest),
      // history yalnız bugün (1 gün), body/latestBody = null, pointsToNextDivision = 100.
      final result = computeRank(
        base(
          sex: null,
          heightCm: null,
          profileWeightKg: null,
          calorieTarget: null,
          proteinTargetG: null,
        ),
      );

      expect(result.engineVersion, defaultRankConfig.engineVersion);
      expect(result.general, TierScore.fromScore(0));
      expect(result.general.label, 'Bronz III');
      expect(result.body, isNull);
      expect(result.training, 0.0);
      expect(result.diet, 0.0);
      expect(result.trainingDays28, 0);
      expect(result.dietLoggedDays28, 0);
      expect(result.dietOnTargetDays28, 0);
      expect(result.regions.keys, unorderedEquals(RankRegion.values));
      for (final region in RankRegion.values) {
        final rank = result.regions[region]!;
        expect(rank.score.score, 0);
        expect(rank.change7d, 0);
        expect(rank.daysSinceTrained, isNull);
      }
      expect(result.weakestRegion, RankRegion.chest);
      expect(result.history, [(day: _today, score: 0)]);
      expect(result.latestBody, isNull);
      expect(result.measurementStale, isFalse);
      expect(result.pointsToNextDivision, 100);
      expect(result.daysToNextDivision, isNull);
    });

    test('sağlıklı erkek (%12 yağ, FFMI ≥ 23) vücut skoru 1.0 olur', () {
      // Erkek %12 ∈ [10, 15] → yağ skoru = 1.0.
      // Yağsız kütle = 90 × (1 − 0.12) = 79.2 kg; FFMI = 79.2 / 1.80² = 24.444 ≥ 23 → FFMI = 1.0.
      // body = 0.6 × 1.0 + 0.4 × 1.0 = 1.0.
      final result = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
        ),
      );

      expect(result.body, closeTo(1.0, 1e-9));
      expect(result.latestBody, isNotNull);
      expect(result.latestBody!.bodyFatPct, 12.0);
      expect(result.latestBody!.ffmi, closeTo(79.2 / 3.24, 1e-6));
    });

    test('çok düşük yağ oranı (%5 ve %3) ödüllendirilmez (yağ skoru 0.6)', () {
      // Erkek %5 (floorAt = 5) ve %3 (< floorAt) → yağ skoru 0.6'da kalır.
      // 80 kg, 180 cm: %5'te FFMI = 76.0 / 3.24 = 23.46 ≥ 23 (1.0);
      // %3'te FFMI = 77.6 / 3.24 = 23.95 ≥ 23 (1.0).
      // Her ikisinde de body = 0.6 × 0.6 + 0.4 × 1.0 = 0.76.
      final at5 = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 80,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 5.0),
          ],
        ),
      );
      final at3 = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 80,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 3.0),
          ],
        ),
      );

      expect(at5.body, closeTo(0.76, 1e-9));
      expect(at3.body, closeTo(0.76, 1e-9));
    });

    test('yüksek yağ oranı (%35 erkek) yağ skoru 0 verir', () {
      // Erkek %35 (zeroAt = 35) → yağ skoru = 0.0.
      // 120 kg, 180 cm: yağsız kütle = 120 × 0.65 = 78.0; FFMI = 78.0 / 3.24 = 24.07 ≥ 23 → FFMI = 1.0.
      // body = 0.6 × 0.0 + 0.4 × 1.0 = 0.4.
      final result = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 120,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 35.0),
          ],
        ),
      );

      expect(result.body, closeTo(0.4, 1e-9));
    });

    test('boy eksikse vücut skoru null olur', () {
      // heightCm = null → FFMI hesaplanamaz → body = null.
      final result = computeRank(
        base(
          heightCm: null,
          profileWeightKg: 85,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
        ),
      );

      expect(result.body, isNull);
    });

    test('ölçüm yokken tüm günler antrenman ve diyetle genel 599 ile sınırlanır', () {
      // Ölçüm yok → body = null, günlük hedef noMeasurementCap = 599'da kırpılır.
      // Son 90 günde her gün antrenman + hedefte diyet:
      // 28 günlük pencerede training = 1.0, diet = 1.0; S(today − 89) = 89'dan +8/gün ile 599'a tırmanır.
      final result = computeRank(
        base(measurements: const [], sets: everyDaySets(89, 0), dietDays: everyDayDiet(89, 0)),
      );

      expect(result.body, isNull);
      expect(result.training, closeTo(1.0, 1e-9));
      expect(result.diet, closeTo(1.0, 1e-9));
      expect(result.trainingDays28, 28);
      expect(result.dietLoggedDays28, 28);
      expect(result.dietOnTargetDays28, 28);
      expect(result.general.score, lessThanOrEqualTo(599));
      expect(result.general.score, 599);
      expect(result.general.label, 'Gümüş I');
    });

    test('diyet puanlaması: hedefte 1.0, ikisi de dışarıda 0.5, hedefler null iken 1.0', () {
      // Hedef 2000 kcal (±%10 = 1800..2200), 150 g protein.
      // 1) 2150 kcal ve 150 g protein → gün skoru 0.5 + 0.25 + 0.25 = 1.0 → 28 gün ort. = 1.0 / 28.
      final onTarget = computeRank(
        base(
          calorieTarget: 2000,
          proteinTargetG: 150,
          dietDays: [DietDay(day: _today, kcal: 2150, proteinG: 150)],
        ),
      );
      expect(onTarget.diet, closeTo(1.0 / 28, 1e-9));
      expect(onTarget.dietLoggedDays28, 1);
      expect(onTarget.dietOnTargetDays28, 1);

      // 2) 2400 kcal ve 100 g protein → ikisi de dışarıda → gün skoru 0.5 → 28 gün ort. = 0.5 / 28.
      final offTarget = computeRank(
        base(
          calorieTarget: 2000,
          proteinTargetG: 150,
          dietDays: [DietDay(day: _today, kcal: 2400, proteinG: 100)],
        ),
      );
      expect(offTarget.diet, closeTo(0.5 / 28, 1e-9));
      expect(offTarget.dietLoggedDays28, 1);
      expect(offTarget.dietOnTargetDays28, 0);

      // 3) Hedefler null iken kayıt varsa iki 0.25 bonusu da verilir → gün skoru 1.0 → 1.0 / 28.
      final noTargets = computeRank(
        base(
          calorieTarget: null,
          proteinTargetG: null,
          dietDays: [DietDay(day: _today, kcal: 1200, proteinG: 40)],
        ),
      );
      expect(noTargets.diet, closeTo(1.0 / 28, 1e-9));
      expect(noTargets.dietLoggedDays28, 1);
    });

    test('28 günde 12 antrenman günü tam puan (1.0) verir', () {
      // training = min(1, trainingDays28 / 12).
      // 6 gün → 0.5; 12 gün (ve pencere dışındaki today − 28 hariç) → 1.0; 15 gün → 1.0.
      final sixDays = computeRank(base(sets: everyDaySets(5, 0)));
      expect(sixDays.trainingDays28, 6);
      expect(sixDays.training, closeTo(0.5, 1e-9));

      final twelveDays = computeRank(
        base(
          sets: [
            RankSet(day: _daysAgo(28), primary: const {RankRegion.chest}, secondary: const {}),
            ...everyDaySets(11, 0),
          ],
        ),
      );
      expect(twelveDays.trainingDays28, 12);
      expect(twelveDays.training, closeTo(1.0, 1e-9));

      final fifteenDays = computeRank(base(sets: everyDaySets(14, 0)));
      expect(fifteenDays.trainingDays28, 15);
      expect(fifteenDays.training, closeTo(1.0, 1e-9));
    });

    test('genel puan günde en fazla 8 yükselir', () {
      // Veri 20 gün önce başlıyor (history 21 gün), body = 1.0, her gün antrenman + hedefte diyet.
      // Başlangıçta training = 1/12, diet = 1/28 → reg = 1/24 + 1/56 ≈ 0.05952.
      // T(start) = 1500 × (0.5 × 1.0 + 0.5 × 0.05952) = 794.64 → S(start) = 795.
      // Sonraki 20 günün hepsinde T(d) − S(d−1) > 8 (T(today) ≈ 1406) → her gün +8 artar → S(today) = 955.
      final result = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _daysAgo(20), source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
          sets: everyDaySets(20, 0),
          dietDays: everyDayDiet(20, 0),
        ),
      );

      expect(result.history.length, 21);
      for (var i = 1; i < result.history.length; i++) {
        final diff = result.history[i].score - result.history[i - 1].score;
        expect(diff, lessThanOrEqualTo(8));
      }
      expect(result.general.score, 955);
    });

    test('genel puan günde en fazla 4 düşer (14 gün boş → en fazla 56 düşüş)', () {
      // 89 gün boyunca (today − 102 .. today − 14) ölçüm (body = 1.0) + her gün antrenman/diyet,
      // ardından son 14 gün (today − 13 .. today) tamamen boş.
      // start = today − 89: reg = 0.5×1.0 + 0.5×(14/28) = 0.75 → S(start) = 1313; today − 65'te 1500'e ulaşır.
      // today − 14'te S = 1500. Son 14 günde T < S (today'de T = 1313) → her gün −4 düşerek S(today) = 1444.
      // Son 14 gündeki toplam düşüş = 56 ≤ 56 ve her ardışık fark ≥ −4.
      final result = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _daysAgo(102), source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
          sets: everyDaySets(102, 14),
          dietDays: everyDayDiet(102, 14),
        ),
      );

      expect(result.history.length, 90);
      final fourteenDaysAgoEntry = result.history[result.history.length - 15];
      expect(fourteenDaysAgoEntry.day, _daysAgo(14));
      expect(fourteenDaysAgoEntry.score, 1500);
      expect(result.general.score, 1444);
      expect(fourteenDaysAgoEntry.score - result.general.score, lessThanOrEqualTo(56));
      for (var i = 1; i < result.history.length; i++) {
        final diff = result.history[i].score - result.history[i - 1].score;
        expect(diff, greaterThanOrEqualTo(-4));
      }
    });

    test('aynı sette primary ve secondary olan bölge en fazla 1.0 kredi alır', () {
      // Göğüs hem primary hem secondary → set kredisi 1.0 (1.5 değil).
      // sets7 = 1.0, sets28 = 1.0 (haftalık ort. 0.25).
      // T = 1500 × (0.6 × (1.0 / 10) + 0.4 × (0.25 / 10)) = 1500 × (0.06 + 0.01) = 105.
      final result = computeRank(
        base(
          sets: [
            RankSet(
              day: _today,
              primary: const {RankRegion.chest},
              secondary: const {RankRegion.chest},
            ),
          ],
        ),
      );

      expect(result.regions[RankRegion.chest]!.score.score, 105);
    });

    test('yalnızca secondary olan bölge 0.5 kredi alır', () {
      // Göğüs primary (1.0) → 105; kol yalnızca secondary (0.5):
      // sets7 = 0.5, sets28 = 0.5 (haftalık ort. 0.125).
      // T(arms) = 1500 × (0.6 × 0.05 + 0.4 × 0.0125) = 1500 × 0.035 = 52.5 → round = 53.
      final result = computeRank(
        base(
          sets: [
            RankSet(
              day: _today,
              primary: const {RankRegion.chest},
              secondary: const {RankRegion.arms},
            ),
          ],
        ),
      );

      expect(result.regions[RankRegion.chest]!.score.score, 105);
      expect(result.regions[RankRegion.arms]!.score.score, 53);
    });

    test('kol 9 gün çalışılmazsa daysSinceTrained 9 ve change7d negatif olur', () {
      // today − 9'da 10 primary kol seti:
      // S(today − 9) = 1500 × (0.6 × 1.0 + 0.4 × 0.25) = 1050.
      // today − 7'de hâlâ 7 günlük pencerede → S(today − 7) = 1050.
      // today − 2, today − 1, today'de sets7 = 0 → T = 150 < S → 3 gün × (−20) = −60 → S(today) = 990.
      // change7d = 990 − 1050 = −60 < 0, daysSinceTrained = 9.
      final result = computeRank(
        base(
          sets: [
            for (var i = 0; i < 10; i++)
              RankSet(day: _daysAgo(9), primary: const {RankRegion.arms}, secondary: const {}),
          ],
        ),
      );

      final arms = result.regions[RankRegion.arms]!;
      expect(arms.daysSinceTrained, 9);
      expect(arms.change7d, -60);
      expect(arms.change7d, lessThan(0));
    });

    test('aynı gün ölçüm önceliği: device > manual > tape', () {
      // Aynı gün tape %20, device %15 → device (%15) seçilir; body = 1.0 (FFMI = 90×0.85/3.24 = 23.61 ≥ 23).
      final deviceWins = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 20.0),
            RankMeasurement(
              day: _today,
              source: MeasurementSource.device,
              bodyFatPct: 15.0,
              musclePct: 42.0,
            ),
          ],
        ),
      );

      expect(deviceWins.latestBody!.source, MeasurementSource.device);
      expect(deviceWins.latestBody!.bodyFatPct, 15.0);
      expect(deviceWins.latestBody!.musclePct, 42.0);
      expect(deviceWins.body, closeTo(1.0, 1e-9));

      // Aynı gün tape %20, manual %15 → manual (%15) seçilir.
      final manualWins = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 20.0),
            RankMeasurement(day: _today, source: MeasurementSource.manual, bodyFatPct: 15.0),
          ],
        ),
      );

      expect(manualWins.latestBody!.source, MeasurementSource.manual);
      expect(manualWins.latestBody!.bodyFatPct, 15.0);
    });

    test('yeniden oynatma ilk veri gününden başlar (10 gün önce → history 11 gün)', () {
      // İlk veri today − 10 → start = max(today − 89, today − 10) = today − 10 → [today − 10, today] = 11 gün.
      final result = computeRank(
        base(
          sets: [
            RankSet(day: _daysAgo(10), primary: const {RankRegion.chest}, secondary: const {}),
          ],
        ),
      );

      expect(result.history.length, 11);
      expect(result.history.first.day, _daysAgo(10));
      expect(result.history.last.day, _today);
    });

    test('bir sonraki basamağa kalan gün: T yüksekken ceil, T düşükken null', () {
      // 1) T yüksek: today − 13'ten itibaren ölçüm (body = 1.0) + her gün antrenman + diyet (14 gün).
      // S(today − 13) = 795, 13 günde +8/gün yükselir → S(today) = 795 + 13 × 8 = 899.
      // pointsToNextDivision = 100 − 899 % 100 = 1.
      // T(today) = 1500 × (0.5 × 1.0 + 0.5 × (0.5 × 1.0 + 0.5 × 14/28)) = 1312.5 → 1313 ≥ 899 + 1.
      // daysToNextDivision = ceil(1 / 8) = 1.
      final rising = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _daysAgo(13), source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
          sets: everyDaySets(13, 0),
          dietDays: everyDayDiet(13, 0),
        ),
      );
      expect(rising.general.score, 899);
      expect(rising.pointsToNextDivision, 1);
      expect(rising.daysToNextDivision, 1);

      // 2) T düşük: yalnızca bugün ölçüm (body = 1.0), antrenman/diyet yok.
      // T(today) = 750, S(today) = 750, pointsToNextDivision = 50; T(750) < 750 + 50 → null.
      final flat = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _today, source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
        ),
      );
      expect(flat.general.score, 750);
      expect(flat.pointsToNextDivision, 50);
      expect(flat.daysToNextDivision, isNull);

      // 3) 1500 puanda: pointsToNextDivision = 0, daysToNextDivision = null.
      final maxed = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 90,
          measurements: [
            RankMeasurement(day: _daysAgo(102), source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
          sets: everyDaySets(102, 0),
          dietDays: everyDayDiet(102, 0),
        ),
      );
      expect(maxed.general.score, 1500);
      expect(maxed.pointsToNextDivision, 0);
      expect(maxed.daysToNextDivision, isNull);
    });

    test('son ölçüm 60 günden eskiyse measurementStale true olur', () {
      // today − 60 → 60 > 60 yanlış → measurementStale = false.
      final exactly60 = computeRank(
        base(
          measurements: [
            RankMeasurement(day: _daysAgo(60), source: MeasurementSource.tape, bodyFatPct: 15.0),
          ],
        ),
      );
      expect(exactly60.measurementStale, isFalse);

      // today − 61 → 61 > 60 doğru → measurementStale = true.
      final over60 = computeRank(
        base(
          measurements: [
            RankMeasurement(day: _daysAgo(61), source: MeasurementSource.tape, bodyFatPct: 15.0),
          ],
        ),
      );
      expect(over60.measurementStale, isTrue);
    });
    test('ölçüme en yakın tartı kullanılır (sonrasındaki daha yakınsa o)', () {
      // Ölçüm today − 10 (%12). Tartılar: today − 30 → 60 kg, today − 9 → 90 kg.
      // En yakın today − 9 (90 kg): FFMI = 90 × 0.88 / 3.24 = 24.44.
      final result = computeRank(
        base(
          heightCm: 180,
          profileWeightKg: 50,
          weights: [(day: _daysAgo(30), kg: 60.0), (day: _daysAgo(9), kg: 90.0)],
          measurements: [
            RankMeasurement(day: _daysAgo(10), source: MeasurementSource.tape, bodyFatPct: 12.0),
          ],
        ),
      );
      expect(result.latestBody!.ffmi, closeTo(90 * 0.88 / 3.24, 1e-6));
    });
  });
}
