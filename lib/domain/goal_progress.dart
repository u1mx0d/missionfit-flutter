/// Hedef hareket ölçüleri ve basamaklar (Aşama 5). Saf Dart.
///
/// Her hedef anahtarı (`training_style.dart`) izlenen hareket(ler)e ve haftalık bir ölçüye
/// eşlenir. "Haftalık en iyi" = o haftadaki tamamlanmış antrenmanlarda tek setteki en iyi değer;
/// toplam ölçülerde (set, dakika, antrenman sayısı) haftanın toplamı.
library;

import 'active_workout.dart';
import 'dates.dart';
import 'format.dart';
import 'muscle_coverage.dart';
import 'units.dart';
import 'week.dart';

enum GoalMetric {
  maxReps,
  maxHoldSeconds,
  est1rmKg,
  weeklySets,
  maxWeightKg,
  longestMinutes,
  weeklyMinutes,
  weeklySessions,
}

/// Haftanın toplamı olan ölçüler; tek bir hareket izlenmez.
const _aggregate = {GoalMetric.weeklySets, GoalMetric.weeklyMinutes, GoalMetric.weeklySessions};

class GoalStep {
  const GoalStep(this.slug, this.value, this.label);

  final String slug;
  final double value;
  final String label;
}

class GoalSpec {
  const GoalSpec({
    required this.goalKey,
    required this.metric,
    this.slugs = const [],
    this.region,
    this.type,
    this.steps = const [],
  });

  final String goalKey;

  /// Öncelik sırasıyla izlenen hareketler. Toplam ölçülerde bu hareketlerin hepsi sayılır.
  final List<String> slugs;

  /// `weeklySets` için bölge (slug yerine).
  final BodyRegion? region;

  /// `weeklyMinutes` için hareket türü (ör. `cardio`; slug yerine).
  final String? type;

  final GoalMetric metric;
  final List<GoalStep> steps;
}

const _m = GoalMetric.maxReps;
const _h = GoalMetric.maxHoldSeconds;

/// Spec "Hedef ölçüleri" tablosu; 24 anahtarın tamamı.
const Map<String, GoalSpec> goalSpecs = {
  'first_pullup': GoalSpec(
    goalKey: 'first_pullup',
    slugs: ['pull-up', 'negative-pull-up'],
    metric: _m,
    steps: [
      GoalStep('negative-pull-up', 5, '5 negatif barfiks'),
      GoalStep('pull-up', 1, 'İlk barfiks'),
      GoalStep('pull-up', 5, '5 barfiks'),
      GoalStep('pull-up', 10, '10 barfiks'),
    ],
  ),
  'muscle_up': GoalSpec(
    goalKey: 'muscle_up',
    slugs: ['muscle-up', 'pull-up'],
    metric: _m,
    steps: [
      GoalStep('pull-up', 10, '10 barfiks'),
      GoalStep('muscle-up', 1, 'İlk muscle-up'),
      GoalStep('muscle-up', 5, '5 muscle-up'),
    ],
  ),
  'handstand': GoalSpec(
    goalKey: 'handstand',
    slugs: ['handstand-hold', 'wall-handstand'],
    metric: _h,
    steps: [
      GoalStep('wall-handstand', 30, 'Duvarda 30 sn'),
      GoalStep('wall-handstand', 60, 'Duvarda 60 sn'),
      GoalStep('handstand-hold', 10, '10 sn duvarsız'),
      GoalStep('handstand-hold', 30, '30 sn duvarsız'),
      GoalStep('handstand-hold', 45, '45 sn duvarsız'),
      GoalStep('handstand-hold', 60, '60 sn duvarsız'),
    ],
  ),
  'front_lever': GoalSpec(
    goalKey: 'front_lever',
    slugs: ['front-lever', 'tuck-front-lever'],
    metric: _h,
    steps: [
      GoalStep('tuck-front-lever', 10, 'Toplu 10 sn'),
      GoalStep('tuck-front-lever', 20, 'Toplu 20 sn'),
      GoalStep('front-lever', 5, 'Tam front lever 5 sn'),
      GoalStep('front-lever', 10, 'Tam front lever 10 sn'),
    ],
  ),
  'pistol_squat': GoalSpec(
    goalKey: 'pistol_squat',
    slugs: ['pistol-squat', 'assisted-pistol-squat'],
    metric: _m,
    steps: [
      GoalStep('assisted-pistol-squat', 10, '10 destekli pistol'),
      GoalStep('pistol-squat', 1, 'İlk pistol squat'),
      GoalStep('pistol-squat', 5, '5 pistol squat'),
      GoalStep('pistol-squat', 10, '10 pistol squat'),
    ],
  ),
  'l_sit': GoalSpec(
    goalKey: 'l_sit',
    slugs: ['l-sit', 'tuck-l-sit'],
    metric: _h,
    steps: [
      GoalStep('tuck-l-sit', 15, 'Toplu 15 sn'),
      GoalStep('tuck-l-sit', 30, 'Toplu 30 sn'),
      GoalStep('l-sit', 10, 'L-sit 10 sn'),
      GoalStep('l-sit', 20, 'L-sit 20 sn'),
      GoalStep('l-sit', 30, 'L-sit 30 sn'),
    ],
  ),
  'planche': GoalSpec(
    goalKey: 'planche',
    slugs: ['tuck-planche', 'planche-lean'],
    metric: _h,
    steps: [
      GoalStep('planche-lean', 30, 'Planche lean 30 sn'),
      GoalStep('tuck-planche', 5, 'Toplu planche 5 sn'),
      GoalStep('tuck-planche', 10, 'Toplu planche 10 sn'),
      GoalStep('tuck-planche', 20, 'Toplu planche 20 sn'),
    ],
  ),
  'bench_up': GoalSpec(goalKey: 'bench_up', slugs: ['bench-press'], metric: GoalMetric.est1rmKg),
  'squat_up': GoalSpec(goalKey: 'squat_up', slugs: ['back-squat'], metric: GoalMetric.est1rmKg),
  'deadlift_up': GoalSpec(goalKey: 'deadlift_up', slugs: ['deadlift'], metric: GoalMetric.est1rmKg),
  'ohp_up': GoalSpec(goalKey: 'ohp_up', slugs: ['overhead-press'], metric: GoalMetric.est1rmKg),
  'bigger_arms': GoalSpec(
    goalKey: 'bigger_arms',
    region: BodyRegion.arms,
    metric: GoalMetric.weeklySets,
  ),
  'wider_back': GoalSpec(
    goalKey: 'wider_back',
    region: BodyRegion.back,
    metric: GoalMetric.weeklySets,
  ),
  'shoulders': GoalSpec(
    goalKey: 'shoulders',
    region: BodyRegion.shoulders,
    metric: GoalMetric.weeklySets,
  ),
  'rope_climb': GoalSpec(goalKey: 'rope_climb', slugs: ['rope-climb'], metric: _m),
  'box_jump': GoalSpec(goalKey: 'box_jump', slugs: ['box-jump'], metric: _m),
  'kb_swing': GoalSpec(
    goalKey: 'kb_swing',
    slugs: ['kettlebell-swing'],
    metric: GoalMetric.maxWeightKg,
  ),
  'get_up': GoalSpec(goalKey: 'get_up', slugs: ['turkish-get-up'], metric: GoalMetric.maxWeightKg),
  'run_5k': GoalSpec(
    goalKey: 'run_5k',
    slugs: ['treadmill-run'],
    metric: GoalMetric.longestMinutes,
  ),
  'run_10k': GoalSpec(
    goalKey: 'run_10k',
    slugs: ['treadmill-run'],
    metric: GoalMetric.longestMinutes,
  ),
  'hiit_endurance': GoalSpec(
    goalKey: 'hiit_endurance',
    type: 'cardio',
    metric: GoalMetric.weeklyMinutes,
  ),
  'consistency': GoalSpec(goalKey: 'consistency', metric: GoalMetric.weeklySessions),
  'flexibility': GoalSpec(
    goalKey: 'flexibility',
    slugs: ['mobility-flow'],
    metric: GoalMetric.weeklyMinutes,
  ),
  'posture': GoalSpec(
    goalKey: 'posture',
    slugs: ['face-pull', 'back-extension', 'hollow-hold'],
    metric: GoalMetric.weeklySets,
  ),
};

typedef GoalSet = ({String slug, String type, List<BodyRegion> regions, LoggedSet set});

class GoalSession {
  const GoalSession({required this.date, required this.sets, required this.minutes});

  final LocalDate date;
  final List<GoalSet> sets;
  final int minutes;
}

class GoalProgress {
  const GoalProgress({
    required this.trackedSlug,
    required this.metric,
    required this.weekly,
    required this.best,
    required this.change8w,
    required this.nextStep,
  });

  /// Gösterilen hareket; toplam ölçülerde null.
  final String? trackedSlug;
  final GoalMetric metric;

  /// 8 hafta, eskiden yeniye; verisi olmayan hafta null.
  final List<double?> weekly;
  final double? best;
  final double? change8w;
  final GoalStep? nextStep;
}

/// Tek setin ölçü değeri (set başına ölçüler için); ölçülemiyorsa null.
double? _setValue(LoggedSet s, GoalMetric m) {
  switch (m) {
    case GoalMetric.maxReps:
      final r = s.reps;
      return r == null || r <= 0 ? null : r.toDouble();
    case GoalMetric.maxHoldSeconds:
      final d = s.durationSeconds;
      return d == null || d <= 0 ? null : d.toDouble();
    case GoalMetric.est1rmKg:
      final w = s.weightKg, r = s.reps ?? 0;
      if (w == null || w <= 0 || r < 1) return null;
      return w * (1 + r / 30);
    case GoalMetric.maxWeightKg:
      final w = s.weightKg, r = s.reps ?? 0;
      if (w == null || w <= 0 || r < 1) return null;
      return w;
    case GoalMetric.longestMinutes:
    case GoalMetric.weeklyMinutes:
      final d = s.durationSeconds;
      return d == null || d <= 0 ? null : d / 60;
    case GoalMetric.weeklySets:
    case GoalMetric.weeklySessions:
      return 1;
  }
}

double? _bestFor(String slug, GoalMetric m, List<GoalSession> sessions) {
  double? best;
  for (final ses in sessions) {
    for (final g in ses.sets) {
      if (g.slug != slug) continue;
      final v = _setValue(g.set, m);
      if (v != null && (best == null || v > best)) best = v;
    }
  }
  return best;
}

bool _counts(GoalSpec spec, GoalSet g) {
  if (spec.region != null) return g.regions.contains(spec.region);
  if (spec.type != null) return g.type == spec.type;
  return spec.slugs.contains(g.slug);
}

/// Haftanın değeri; veri yoksa null.
double? _weekValue(GoalSpec spec, String? tracked, List<GoalSession> week) {
  final m = spec.metric;
  switch (m) {
    case GoalMetric.weeklySessions:
      return week.isEmpty ? null : week.length.toDouble();
    case GoalMetric.weeklySets:
    case GoalMetric.weeklyMinutes:
      var sum = 0.0;
      for (final ses in week) {
        for (final g in ses.sets) {
          if (!_counts(spec, g)) continue;
          sum += _setValue(g.set, m) ?? 0;
        }
      }
      return sum > 0 ? sum : null;
    case GoalMetric.longestMinutes:
      double? best;
      for (final ses in week) {
        var sum = 0.0;
        for (final g in ses.sets) {
          if (g.slug == tracked) sum += _setValue(g.set, m) ?? 0;
        }
        if (sum > 0 && (best == null || sum > best)) best = sum;
      }
      return best;
    case GoalMetric.maxReps:
    case GoalMetric.maxHoldSeconds:
    case GoalMetric.est1rmKg:
    case GoalMetric.maxWeightKg:
      return tracked == null ? null : _bestFor(tracked, m, week);
  }
}

GoalStep? _nextStep(GoalSpec spec, List<GoalSession> sessions) {
  if (spec.steps.isEmpty) return null;
  var passed = -1;
  for (var i = spec.steps.length - 1; i >= 0; i--) {
    final s = spec.steps[i];
    final best = _bestFor(s.slug, spec.metric, sessions);
    if (best != null && best >= s.value) {
      passed = i;
      break;
    }
  }
  return passed + 1 < spec.steps.length ? spec.steps[passed + 1] : null;
}

/// Bilinmeyen anahtar → null. [sessions] tamamlanmış antrenmanlardır (sıra önemsiz).
GoalProgress? goalProgress(
  String goalKey,
  List<GoalSession> sessions,
  LocalDate today,
  WeekStartsOn start,
) {
  final spec = goalSpecs[goalKey];
  if (spec == null) return null;

  String? tracked;
  if (!_aggregate.contains(spec.metric) && spec.slugs.isNotEmpty) {
    tracked = spec.slugs.firstWhere(
      (s) => _bestFor(s, spec.metric, sessions) != null,
      orElse: () => spec.slugs.first,
    );
  }

  const weeks = 8;
  final thisWeek = weekStartOf(today, start);
  final weekly = <double?>[];
  for (var i = weeks - 1; i >= 0; i--) {
    final ws = addDays(thisWeek, -7 * i);
    final we = addDays(ws, 6);
    final inWeek = [
      for (final s in sessions)
        if (s.date.compareTo(ws) >= 0 && s.date.compareTo(we) <= 0) s,
    ];
    weekly.add(_weekValue(spec, tracked, inWeek));
  }

  final present = weekly.whereType<double>().toList();
  final best = present.isEmpty ? null : present.reduce((a, b) => a > b ? a : b);
  final change = present.length < 2 ? null : present.last - present.first;

  return GoalProgress(
    trackedSlug: tracked,
    metric: spec.metric,
    weekly: weekly,
    best: best,
    change8w: change,
    nextStep: _nextStep(spec, sessions),
  );
}

/// "31 sn", "1:15", "8 tekrar", "62,5 kg", "14 set", "45 dk", "3 antrenman".
String goalValueText(GoalMetric m, double v, WeightUnit unit) => switch (m) {
  GoalMetric.maxReps => '${v.round()} tekrar',
  GoalMetric.maxHoldSeconds => v >= 60 ? formatSeconds(v.round()) : '${v.round()} sn',
  GoalMetric.est1rmKg || GoalMetric.maxWeightKg => '${formatAmount(fromKg(v, unit))} ${unit.name}',
  GoalMetric.weeklySets => '${v.round()} set',
  GoalMetric.longestMinutes || GoalMetric.weeklyMinutes => '${v.round()} dk',
  GoalMetric.weeklySessions => '${v.round()} antrenman',
};
