/// Rank hesabı: her gün o güne kadarki veriyle hedef puan bulunur, gösterilen puan
/// sınırlı hızla hedefe yaklaşır (yeniden oynatma). Spec §5.
library;

import 'config.dart';
import 'input.dart';
import 'tiers.dart';
import 'types.dart';

const _sourcePriority = {
  MeasurementSource.device: 2,
  MeasurementSource.manual: 1,
  MeasurementSource.tape: 0,
};

double _lerp(double v, double from, double to, double fromScore, double toScore) {
  final t = ((v - from) / (to - from)).clamp(0.0, 1.0);
  return fromScore + (toScore - fromScore) * t;
}

double fatScore(double pct, FatRange r) {
  if (pct >= r.healthyLow && pct <= r.healthyHigh) return 1;
  if (pct > r.healthyHigh) return _lerp(pct, r.healthyHigh, r.zeroAt, 1, 0);
  return _lerp(pct, r.healthyLow, r.floorAt, 1, r.floorScore);
}

double ffmiScore(double ffmi, FfmiRange r) => _lerp(ffmi, r.zeroAt, r.fullAt, 0, 1);

class _Engine {
  _Engine(this.input, this.c)
    : today = input.today,
      setsByDay = {},
      dietByDay = {for (final d in input.dietDays) d.day: d} {
    for (final s in input.sets) {
      (setsByDay[s.day] ??= []).add(s);
    }
  }

  final RankInput input;
  final RankConfig c;
  final DateTime today;
  final Map<DateTime, List<RankSet>> setsByDay;
  final Map<DateTime, DietDay> dietByDay;

  DateTime add(DateTime d, int days) => DateTime.utc(d.year, d.month, d.day + days);

  RankMeasurement? measurementOn(DateTime d) {
    RankMeasurement? best;
    for (final m in input.measurements) {
      if (m.day.isAfter(d)) continue;
      if (best == null ||
          m.day.isAfter(best.day) ||
          (m.day == best.day && _sourcePriority[m.source]! > _sourcePriority[best.source]!)) {
        best = m;
      }
    }
    return best;
  }

  /// [d]'ye kadarki tartılardan [measured] gününe en yakını (eşitlikte yeni olan).
  double? weightNear(DateTime measured, DateTime d) {
    ({DateTime day, double kg})? best;
    var bestGap = 0;
    for (final w in input.weights) {
      if (w.day.isAfter(d)) continue;
      final gap = daysBetween(measured, w.day).abs();
      if (best == null || gap < bestGap || (gap == bestGap && w.day.isAfter(best.day))) {
        best = w;
        bestGap = gap;
      }
    }
    return best?.kg ?? input.profileWeightKg;
  }

  BodyFacts? bodyFacts(DateTime d) {
    final m = measurementOn(d);
    final h = input.heightCm;
    if (m == null || h == null || h <= 0 || input.sex == null) return null;
    final kg = weightNear(m.day, d);
    if (kg == null) return null;
    final lean = kg * (1 - m.bodyFatPct / 100);
    final hm = h / 100;
    return BodyFacts(
      day: m.day,
      bodyFatPct: m.bodyFatPct,
      ffmi: lean / (hm * hm),
      musclePct: m.musclePct,
      source: m.source,
    );
  }

  double? bodyScore(BodyFacts? f) {
    if (f == null) return null;
    final male = input.sex == RankSex.male;
    final fat = fatScore(f.bodyFatPct, male ? c.maleFat : c.femaleFat);
    final ffmi = ffmiScore(f.ffmi, male ? c.maleFfmi : c.femaleFfmi);
    return c.bodyFatWeight * fat + (1 - c.bodyFatWeight) * ffmi;
  }

  ({double training, double diet, int trainingDays, int logged, int onTarget}) regularity(
    DateTime d,
  ) {
    var trainingDays = 0, logged = 0, onTarget = 0;
    var dietSum = 0.0;
    final kcalT = input.calorieTarget, protT = input.proteinTargetG;
    for (var i = 0; i < c.regularityWindowDays; i++) {
      final day = add(d, -i);
      if (setsByDay.containsKey(day)) trainingDays++;
      final diet = dietByDay[day];
      if (diet == null) continue;
      logged++;
      final kcalOk =
          kcalT == null || kcalT <= 0 || (diet.kcal - kcalT).abs() <= kcalT * c.calorieTolerance;
      final protOk = protT == null || protT <= 0 || diet.proteinG >= protT;
      dietSum += 0.5 + (kcalOk ? 0.25 : 0) + (protOk ? 0.25 : 0);
      if (kcalOk && protOk) onTarget++;
    }
    return (
      training: (trainingDays / c.trainingDaysTarget).clamp(0.0, 1.0),
      diet: dietSum / c.regularityWindowDays,
      trainingDays: trainingDays,
      logged: logged,
      onTarget: onTarget,
    );
  }

  int generalTarget(DateTime d) {
    final r = regularity(d);
    final reg =
        c.trainingWeightInRegularity * r.training + (1 - c.trainingWeightInRegularity) * r.diet;
    final body = bodyScore(bodyFacts(d));
    if (body == null) {
      final t = (maxRankScore * reg).round();
      return t > c.noMeasurementCap ? c.noMeasurementCap : t;
    }
    return (maxRankScore * (c.bodyWeightInGeneral * body + (1 - c.bodyWeightInGeneral) * reg))
        .round();
  }

  double credit(RankSet s, RankRegion r) {
    if (s.primary.contains(r)) return 1;
    if (s.secondary.contains(r)) return c.secondaryCredit;
    return 0;
  }

  double regionSets(DateTime d, RankRegion r, int days) {
    var sum = 0.0;
    for (var i = 0; i < days; i++) {
      for (final s in setsByDay[add(d, -i)] ?? const <RankSet>[]) {
        sum += credit(s, r);
      }
    }
    return sum;
  }

  int regionTarget(DateTime d, RankRegion r) {
    final recent = (regionSets(d, r, 7) / c.regionWeeklySetsTarget).clamp(0.0, 1.0);
    final weeklyAvg = regionSets(d, r, 28) / 4;
    final longer = (weeklyAvg / c.regionWeeklySetsTarget).clamp(0.0, 1.0);
    return (maxRankScore * (c.regionRecentWeight * recent + (1 - c.regionRecentWeight) * longer))
        .round();
  }

  DateTime? earliestData() {
    DateTime? e;
    void see(DateTime d) {
      if (d.isAfter(today)) return;
      if (e == null || d.isBefore(e!)) e = d;
    }

    for (final w in input.weights) {
      see(w.day);
    }
    for (final m in input.measurements) {
      see(m.day);
    }
    for (final s in input.sets) {
      see(s.day);
    }
    for (final d in input.dietDays) {
      see(d.day);
    }
    return e;
  }

  /// [start]'tan bugüne sınırlı hızla yeniden oynatır; gün başına puan listesi döner.
  List<int> replay(DateTime start, int Function(DateTime) target, int rise, int fall) {
    final out = <int>[];
    var s = target(start);
    out.add(s);
    for (var d = add(start, 1); !d.isAfter(today); d = add(d, 1)) {
      s += (target(d) - s).clamp(-fall, rise);
      out.add(s);
    }
    return out;
  }

  RankResult run() {
    final earliest = earliestData();
    final historyStart = add(today, -(c.historyDays - 1));
    final start = earliest == null || earliest.isBefore(historyStart) ? historyStart : earliest;
    final hasData = earliest != null;

    final generalScores = hasData
        ? replay(start, generalTarget, c.generalRiseMax, c.generalFallMax)
        : <int>[0];
    final historyFirst = hasData ? start : today;
    final history = [
      for (var i = 0; i < generalScores.length; i++)
        (day: add(historyFirst, i), score: generalScores[i]),
    ];

    final regions = <RankRegion, RegionRank>{};
    for (final r in RankRegion.values) {
      final scores = hasData
          ? replay(start, (d) => regionTarget(d, r), c.regionRiseMax, c.regionFallMax)
          : <int>[0];
      final back = scores.length - 1 - 7;
      final weekAgo = scores[back < 0 ? 0 : back];
      DateTime? last;
      for (final s in input.sets) {
        if (s.day.isAfter(today) || credit(s, r) == 0) continue;
        if (last == null || s.day.isAfter(last)) last = s.day;
      }
      regions[r] = RegionRank(
        score: TierScore.fromScore(scores.last),
        change7d: scores.last - weekAgo,
        daysSinceTrained: last == null ? null : daysBetween(last, today),
      );
    }
    var weakest = RankRegion.values.first;
    for (final r in RankRegion.values) {
      if (regions[r]!.score.score < regions[weakest]!.score.score) weakest = r;
    }

    final general = TierScore.fromScore(generalScores.last);
    final reg = regularity(today);
    final facts = bodyFacts(today);
    final lastMeasurement = measurementOn(today);
    final points = general.score >= maxRankScore ? 0 : 100 - general.score % 100;
    final targetNow = hasData ? generalTarget(today) : 0;
    final days = points == 0 || targetNow < general.score + points
        ? null
        : (points / c.generalRiseMax).ceil();

    return RankResult(
      engineVersion: c.engineVersion,
      general: general,
      body: bodyScore(facts),
      training: reg.training,
      diet: reg.diet,
      trainingDays28: reg.trainingDays,
      dietLoggedDays28: reg.logged,
      dietOnTargetDays28: reg.onTarget,
      regions: regions,
      weakestRegion: weakest,
      history: history,
      latestBody: facts,
      measurementStale:
          lastMeasurement != null &&
          daysBetween(lastMeasurement.day, today) > c.measurementStaleDays,
      pointsToNextDivision: points,
      daysToNextDivision: days,
    );
  }
}

RankResult computeRank(RankInput input, [RankConfig config = defaultRankConfig]) =>
    _Engine(input, config).run();
