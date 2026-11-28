import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/progression.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/weight_step.dart';

PlannedExercise ex(String id, {String tracking = 'reps', String equipment = 'bodyweight'}) =>
    PlannedExercise(
      exerciseId: id,
      tracking: tracking,
      equipment: equipment,
      targetSets: 3,
      restSeconds: 90,
    );

int _n = 0;
LoggedSet set(String exId, int idx, {double? w, int? reps, int? dur}) => LoggedSet(
  id: 's${_n++}',
  exerciseId: exId,
  exerciseOrder: 0,
  setIndex: idx,
  reps: reps,
  durationSeconds: dur,
  weightKg: w,
  completedAt: DateTime.utc(2026, 11, 20, 10),
);

ActiveWorkout workout(PlannedExercise p, [List<LoggedSet> sets = const []]) => ActiveWorkout(
  sessionId: 'sess',
  startedAt: DateTime.utc(2026, 11, 25, 9),
  plan: [p],
  sets: sets,
  currentExerciseId: p.exerciseId,
);

void main() {
  final now = DateTime.utc(2026, 11, 25, 10);

  group('metTarget', () {
    test('önceki yok → true', () {
      expect(metTarget([set('dips', 1, reps: 8)], const [], weighted: false), isTrue);
    });

    test('geçen seansta az set → false', () {
      expect(
        metTarget(
          [set('dips', 1, reps: 10)],
          [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
          weighted: false,
        ),
        isFalse,
      );
    });

    test('reps [8,8] / önceki [8,7] → true', () {
      expect(
        metTarget(
          [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
          [set('dips', 1, reps: 8), set('dips', 2, reps: 7)],
          weighted: false,
        ),
        isTrue,
      );
    });

    test('weighted 60×8 → 62,5×6 → false', () {
      expect(
        metTarget(
          [set('bench', 1, w: 62.5, reps: 6)],
          [set('bench', 1, w: 60, reps: 8)],
          weighted: true,
        ),
        isFalse,
      );
    });

    test('weighted 60×8 → 60×8 → true', () {
      expect(
        metTarget(
          [set('bench', 1, w: 60, reps: 8)],
          [set('bench', 1, w: 60, reps: 8)],
          weighted: true,
        ),
        isTrue,
      );
    });
  });

  group('suggestSet', () {
    test('reps: tutturduysa +1', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8), set('dips', 2, reps: 8), set('dips', 3, reps: 7)],
        previous: [set('dips', 1, reps: 8), set('dips', 2, reps: 8), set('dips', 3, reps: 7)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(reps: 9));
      expect(res.kind, SuggestionKind.increase);
      expect(res.lastValues?.reps, 8);
    });

    test('reps tutturmadı: aynı kalır', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8), set('dips', 2, reps: 7)],
        previous: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(reps: 8));
      expect(res.kind, SuggestionKind.same);
    });

    test('duration: tutturduysa +5 sn', () {
      final p = ex('plank', tracking: 'duration');
      final history = ExerciseHistory(
        last: [set('plank', 1, dur: 30)],
        lastAt: now.subtract(const Duration(days: 2)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(durationSeconds: 35));
      expect(res.kind, SuggestionKind.increase);
    });

    test('weight_reps barbell kg: tutturduysa +2,5 kg', () {
      final p = ex('bench', tracking: 'weight_reps', equipment: 'barbell');
      final history = ExerciseHistory(
        last: [set('bench', 1, w: 60, reps: 8)],
        previous: [set('bench', 1, w: 60, reps: 8)],
        lastAt: now.subtract(const Duration(days: 4)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(weightKg: 62.5, reps: 8));
      expect(res.kind, SuggestionKind.increase);
    });

    test('weight_reps tutturmadı: aynı ağırlık + 1 tekrar', () {
      final p = ex('bench', tracking: 'weight_reps', equipment: 'barbell');
      final history = ExerciseHistory(
        last: [set('bench', 1, w: 62.5, reps: 6)],
        previous: [set('bench', 1, w: 60, reps: 8)],
        lastAt: now.subtract(const Duration(days: 4)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(weightKg: 62.5, reps: 7));
      expect(res.kind, SuggestionKind.increase);
    });

    // Review Focus #1
    test('lb adımı: 135 lb → 140 lb', () {
      final p = ex('bench', tracking: 'weight_reps', equipment: 'barbell');
      final history = ExerciseHistory(
        last: [set('bench', 1, w: 61.235, reps: 8)],
        previous: [set('bench', 1, w: 61.235, reps: 8)],
        lastAt: now.subtract(const Duration(days: 4)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.lb,
      );
      expect(shownWeight(res.values.weightKg!, 'barbell', WeightUnit.lb), 140);
    });

    test('bodyweight weight_reps: tekrar artar, weightKg null', () {
      final p = ex('pushup', tracking: 'weight_reps', equipment: 'bodyweight');
      final history = ExerciseHistory(
        last: [set('pushup', 1, reps: 10)],
        lastAt: now.subtract(const Duration(days: 2)),
      );
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: history,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues(reps: 11));
      expect(res.values.weightKg, isNull);
    });

    test('temkin: 22 gün önce → caution, 20 gün önce → increase', () {
      final p = ex('dips');
      final oldHistory = ExerciseHistory(
        last: [set('dips', 1, reps: 8)],
        lastAt: now.subtract(const Duration(days: 22)),
      );
      final caution = suggestSet(
        plan: p,
        workout: workout(p),
        history: oldHistory,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(caution.values, const SetValues(reps: 8));
      expect(caution.kind, SuggestionKind.caution);

      final recentHistory = ExerciseHistory(
        last: [set('dips', 1, reps: 8)],
        lastAt: now.subtract(const Duration(days: 20)),
      );
      final inc = suggestSet(
        plan: p,
        workout: workout(p),
        history: recentHistory,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(inc.values, const SetValues(reps: 9));
      expect(inc.kind, SuggestionKind.increase);
    });

    test('2. set, bugün 1. set öneri altında → bugünkü 1. set, same', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        previous: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final w = workout(p, [set('dips', 1, reps: 7)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.kg);
      expect(res.values, const SetValues(reps: 7));
      expect(res.kind, SuggestionKind.same);
    });

    test('2. set, bugün 1. set öneriye eşit → geçen seansın 2. setinden artış', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        previous: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final w = workout(p, [set('dips', 1, reps: 9)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.kg);
      expect(res.values, const SetValues(reps: 9));
      expect(res.kind, SuggestionKind.increase);
    });

    test('2. set, bugün 1. set önerinin üstünde (ağır gitti) → bugünkü 1. set, same', () {
      final p = ex('bench', tracking: 'weight_reps', equipment: 'barbell');
      final history = ExerciseHistory(
        last: [set('bench', 1, w: 60, reps: 8), set('bench', 2, w: 60, reps: 8)],
        previous: [set('bench', 1, w: 60, reps: 8), set('bench', 2, w: 60, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final w = workout(p, [set('bench', 1, w: 102.5, reps: 8)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.kg);
      expect(res.values, const SetValues(weightKg: 102.5, reps: 8));
      expect(res.kind, SuggestionKind.same);
    });

    test('lb: öneri 0,1 kg yuvarlanıp kaydedildiyse sapma sayılmaz → artış sürer', () {
      final p = ex('bench', tracking: 'weight_reps', equipment: 'barbell');
      final history = ExerciseHistory(
        last: [set('bench', 1, w: 61.235, reps: 8), set('bench', 2, w: 61.235, reps: 8)],
        previous: [set('bench', 1, w: 61.235, reps: 8), set('bench', 2, w: 61.235, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      // 140 lb = 63,50 kg; 0,1'e yuvarlanmış kayıt 63,5.
      final w = workout(p, [set('bench', 1, w: 63.5, reps: 8)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.lb);
      expect(res.kind, SuggestionKind.increase);
      expect(shownWeight(res.values.weightKg!, 'barbell', WeightUnit.lb), 140);
    });

    test('50 set dolmuşsa hata fırlatmaz', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final w = workout(p, [for (var i = 1; i <= maxSetIndex; i++) set('dips', i, reps: 8)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.kg);
      expect(res.values, const SetValues(reps: 8));
    });

    test('geçen seansta 2 set, bugün 3. set → prefill değeri, same', () {
      final p = ex('dips');
      final history = ExerciseHistory(
        last: [set('dips', 1, reps: 8), set('dips', 2, reps: 8)],
        lastAt: now.subtract(const Duration(days: 3)),
      );
      final w = workout(p, [set('dips', 1, reps: 9), set('dips', 2, reps: 9)]);
      final res = suggestSet(plan: p, workout: w, history: history, now: now, unit: WeightUnit.kg);
      expect(res.values, const SetValues(reps: 9));
      expect(res.kind, SuggestionKind.same);
    });

    test('geçmiş yok → boş SetValues, none', () {
      final p = ex('dips');
      final res = suggestSet(
        plan: p,
        workout: workout(p),
        history: ExerciseHistory.empty,
        now: now,
        unit: WeightUnit.kg,
      );
      expect(res.values, const SetValues());
      expect(res.kind, SuggestionKind.none);
    });
  });
}
