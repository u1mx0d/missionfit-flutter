import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/goal_progress.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/training_style.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/week.dart';

int _n = 0;

GoalSet gs(
  String slug, {
  int? reps,
  int? sec,
  double? kg,
  String type = 'strength',
  List<BodyRegion> regions = const [],
}) => (
  slug: slug,
  type: type,
  regions: regions,
  set: LoggedSet(
    id: 's${_n++}',
    exerciseId: slug,
    exerciseOrder: 0,
    setIndex: 0,
    reps: reps,
    durationSeconds: sec,
    weightKg: kg,
    completedAt: DateTime.utc(2026),
  ),
);

GoalSession session(String date, List<GoalSet> sets, {int minutes = 45}) =>
    GoalSession(date: date, sets: sets, minutes: minutes);

const today = '2026-12-05'; // Cumartesi; bu hafta 2026-11-30 başlar
const mon = WeekStartsOn.monday;

void main() {
  test('all 24 goal keys have specs', () {
    final keys = {for (final l in goalMovesByStyle.values) ...l};
    expect(keys.length, 24);
    for (final k in keys) {
      expect(goalSpecs.containsKey(k), isTrue, reason: k);
    }
  });

  test('unknown key null', () {
    expect(goalProgress('nope', const [], today, mon), isNull);
  });

  test('handstand uses wall when no free hold', () {
    final p = goalProgress(
      'handstand',
      [
        session('2026-11-25', [gs('wall-handstand', sec: 25)]),
        session('2026-12-03', [gs('wall-handstand', sec: 40), gs('wall-handstand', sec: 35)]),
      ],
      today,
      mon,
    )!;
    expect(p.trackedSlug, 'wall-handstand');
    expect(p.metric, GoalMetric.maxHoldSeconds);
    expect(p.weekly.length, 8);
    expect(p.weekly.last, 40);
    expect(p.weekly[6], 25);
    expect(p.weekly.sublist(0, 6), everyElement(isNull));
    expect(p.best, 40);
    expect(p.change8w, 15);
    // duvar 30 geçildi, duvar 60 sıradaki
    expect(p.nextStep!.slug, 'wall-handstand');
    expect(p.nextStep!.value, 60);
  });

  test('handstand next step 45 sn duvarsız after 31', () {
    final p = goalProgress(
      'handstand',
      [
        session('2026-11-10', [gs('wall-handstand', sec: 65)]),
        session('2026-12-01', [gs('handstand-hold', sec: 31)]),
      ],
      today,
      mon,
    )!;
    expect(p.trackedSlug, 'handstand-hold');
    expect(p.best, 31);
    expect(p.nextStep!.label, '45 sn duvarsız');
  });

  test('no records tracks first slug with empty weeks', () {
    final p = goalProgress('l_sit', const [], today, mon)!;
    expect(p.trackedSlug, 'l-sit');
    expect(p.weekly, List<double?>.filled(8, null));
    expect(p.best, isNull);
    expect(p.change8w, isNull);
    expect(p.nextStep!.slug, 'tuck-l-sit');
  });

  test('pullup max reps weekly best', () {
    final p = goalProgress(
      'first_pullup',
      [
        session('2026-12-01', [
          gs('pull-up', reps: 3),
          gs('pull-up', reps: 5),
          gs('pull-up', reps: 4),
        ]),
      ],
      today,
      mon,
    )!;
    expect(p.trackedSlug, 'pull-up');
    expect(p.weekly.last, 5);
    expect(p.nextStep!.value, 10);
  });

  test('bench est 1rm epley', () {
    final p = goalProgress(
      'bench_up',
      [
        session('2026-12-02', [
          gs('bench-press', kg: 60, reps: 8),
          gs('bench-press', kg: 70, reps: 1),
        ]),
      ],
      today,
      mon,
    )!;
    expect(p.metric, GoalMetric.est1rmKg);
    expect(p.weekly.last, closeTo(76, 1e-9)); // 60 × (1 + 8/30) = 76
    expect(p.nextStep, isNull);
  });

  test('bigger arms weekly sets by region', () {
    final p = goalProgress(
      'bigger_arms',
      [
        session('2026-12-01', [
          gs('barbell-curl', kg: 30, reps: 10, regions: [BodyRegion.arms]),
          gs('barbell-curl', kg: 30, reps: 10, regions: [BodyRegion.arms]),
          gs('back-squat', kg: 80, reps: 5, regions: [BodyRegion.legs]),
        ]),
        session('2026-12-04', [
          gs('dips', reps: 10, regions: [BodyRegion.chest, BodyRegion.arms]),
        ]),
      ],
      today,
      mon,
    )!;
    expect(p.trackedSlug, isNull);
    expect(p.weekly.last, 3);
  });

  test('consistency weekly sessions', () {
    final p = goalProgress(
      'consistency',
      [
        session('2026-11-24', [gs('push-up', reps: 10)]),
        session('2026-12-01', [gs('push-up', reps: 10)]),
        session('2026-12-03', [gs('push-up', reps: 10)]),
      ],
      today,
      mon,
    )!;
    expect(p.weekly[6], 1);
    expect(p.weekly[7], 2);
  });

  test('hiit endurance sums cardio minutes', () {
    final p = goalProgress(
      'hiit_endurance',
      [
        session('2026-12-01', [
          gs('burpee', sec: 600, type: 'cardio'),
          gs('jump-rope', sec: 300, type: 'cardio'),
          gs('plank', sec: 60),
        ]),
      ],
      today,
      mon,
    )!;
    expect(p.weekly.last, 15);
  });

  test('8 weeks with gaps as null and older sessions ignored', () {
    final p = goalProgress(
      'first_pullup',
      [
        session('2026-09-01', [gs('pull-up', reps: 9)]), // pencere dışı
        session('2026-11-02', [gs('pull-up', reps: 4)]),
        session('2026-12-02', [gs('pull-up', reps: 6)]),
      ],
      today,
      mon,
    )!;
    expect(p.weekly[3], 4); // 2026-11-02 haftası
    expect(p.weekly[4], isNull);
    expect(p.weekly.last, 6);
    expect(p.best, 6);
    expect(p.change8w, 2);
  });

  test('goal value texts', () {
    expect(goalValueText(GoalMetric.maxReps, 8, WeightUnit.kg), '8 tekrar');
    expect(goalValueText(GoalMetric.maxHoldSeconds, 31, WeightUnit.kg), '31 sn');
    expect(goalValueText(GoalMetric.maxHoldSeconds, 75, WeightUnit.kg), '1:15');
    expect(goalValueText(GoalMetric.est1rmKg, 62.5, WeightUnit.kg), '62,5 kg');
    expect(goalValueText(GoalMetric.maxWeightKg, 20, WeightUnit.lb), '44,1 lb');
    expect(goalValueText(GoalMetric.weeklySets, 14, WeightUnit.kg), '14 set');
    expect(goalValueText(GoalMetric.weeklyMinutes, 45, WeightUnit.kg), '45 dk');
    expect(goalValueText(GoalMetric.weeklySessions, 3, WeightUnit.kg), '3 antrenman');
  });
}
