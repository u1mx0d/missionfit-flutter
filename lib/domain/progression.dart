/// Hareket içi öneri (Aşama 2b). Saf Dart.
library;

import 'active_workout.dart';
import 'units.dart';
import 'weight_step.dart';

/// Hareketin son iki tamamlanmış oturumu. Seti olmayan oturum sayılmaz.
class ExerciseHistory {
  const ExerciseHistory({this.last = const [], this.previous = const [], this.lastAt});

  final List<LoggedSet> last; // setIndex sırasıyla
  final List<LoggedSet> previous; // setIndex sırasıyla
  final DateTime? lastAt; // son oturumun startedAt (UTC)

  static const empty = ExerciseHistory();
}

enum SuggestionKind { none, increase, same, caution }

class Suggestion {
  const Suggestion({required this.values, required this.kind, this.lastValues});

  final SetValues values; // kg cinsinden
  final SuggestionKind kind;
  final SetValues? lastValues; // geçen seansın aynı sıradaki seti (neden satırı için)
}

const cautionGap = Duration(days: 21);

bool metTarget(List<LoggedSet> last, List<LoggedSet> previous, {required bool weighted}) {
  if (previous.isEmpty) return true;
  if (last.length < previous.length) return false;
  for (var i = 0; i < previous.length; i++) {
    final l = last[i];
    final p = previous[i];
    if (weighted) {
      if ((l.weightKg ?? 0) < (p.weightKg ?? 0) || (l.reps ?? 0) < (p.reps ?? 0)) {
        return false;
      }
    } else {
      if ((l.reps ?? 0) < (p.reps ?? 0) || (l.durationSeconds ?? 0) < (p.durationSeconds ?? 0)) {
        return false;
      }
    }
  }
  return true;
}

LoggedSet? _setAt(List<LoggedSet> sets, int setIndex) {
  for (final s in sets) {
    if (s.setIndex == setIndex) return s;
  }
  return null;
}

SetValues _valuesOf(LoggedSet s, {required bool weighted}) => SetValues(
  weightKg: weighted ? s.weightKg : null,
  reps: s.reps,
  durationSeconds: s.durationSeconds,
);

Suggestion _progress(
  LoggedSet base, {
  required PlannedExercise plan,
  required bool met,
  required bool weighted,
  required WeightUnit unit,
}) {
  final lastValues = _valuesOf(base, weighted: weighted);
  if (weighted) {
    final values = met
        ? SetValues(
            weightKg: stepWeight(base.weightKg ?? 0, 1, plan.equipment, unit),
            reps: base.reps,
          )
        : SetValues(weightKg: base.weightKg, reps: (base.reps ?? 0) + 1);
    return Suggestion(values: values, kind: SuggestionKind.increase, lastValues: lastValues);
  }
  if (plan.tracking == 'duration') {
    if (met) {
      return Suggestion(
        values: SetValues(durationSeconds: (base.durationSeconds ?? 0) + 5),
        kind: SuggestionKind.increase,
        lastValues: lastValues,
      );
    }
    return Suggestion(values: lastValues, kind: SuggestionKind.same, lastValues: lastValues);
  }
  if (met) {
    return Suggestion(
      values: SetValues(reps: (base.reps ?? 0) + 1),
      kind: SuggestionKind.increase,
      lastValues: lastValues,
    );
  }
  return Suggestion(values: lastValues, kind: SuggestionKind.same, lastValues: lastValues);
}

bool _differs(
  LoggedSet actual,
  SetValues target, {
  required String tracking,
  required bool weighted,
}) {
  if (weighted) {
    // Ağırlık 0,1 kg'ye yuvarlanıp kaydedilir (lb dönüşümü); bu kadarlık fark sapma değildir.
    return ((actual.weightKg ?? 0) - (target.weightKg ?? 0)).abs() > 0.06 ||
        (actual.reps ?? 0) != (target.reps ?? 0);
  }
  if (tracking == 'duration') {
    return (actual.durationSeconds ?? 0) != (target.durationSeconds ?? 0);
  }
  return (actual.reps ?? 0) != (target.reps ?? 0);
}

Suggestion suggestSet({
  required PlannedExercise plan,
  required ActiveWorkout workout,
  required ExerciseHistory history,
  required DateTime now,
  required WeightUnit unit,
}) {
  final weighted = tracksWeight(plan.tracking, plan.equipment);
  if (history.last.isEmpty) {
    return Suggestion(
      values: prefill(plan.exerciseId, workout, history.last),
      kind: SuggestionKind.none,
    );
  }

  // Hareket set sınırına ulaştıysa sıradaki set yoktur; ekran çökmesin.
  final atLimit = workout.sets.any(
    (s) => s.exerciseId == plan.exerciseId && s.setIndex >= maxSetIndex,
  );
  if (atLimit) {
    return Suggestion(
      values: prefill(plan.exerciseId, workout, history.last),
      kind: SuggestionKind.same,
    );
  }
  final i = workout.nextSetIndex(plan.exerciseId);
  final lastAt = history.lastAt;
  if (lastAt != null && now.toUtc().difference(lastAt.toUtc()) > cautionGap) {
    final base = _setAt(history.last, i) ?? history.last.last;
    final vals = _valuesOf(base, weighted: weighted);
    return Suggestion(values: vals, kind: SuggestionKind.caution, lastValues: vals);
  }

  final base = _setAt(history.last, i);
  if (base == null) {
    return Suggestion(
      values: prefill(plan.exerciseId, workout, history.last),
      kind: SuggestionKind.same,
    );
  }

  final met = metTarget(history.last, history.previous, weighted: weighted);
  if (i > 1) {
    final todaySets = [
      for (final s in workout.sets)
        if (s.exerciseId == plan.exerciseId) s,
    ];
    final todayPrev = _setAt(todaySets, i - 1);
    final prevBase = _setAt(history.last, i - 1);
    if (todayPrev != null && prevBase != null) {
      final prevTarget = _progress(
        prevBase,
        plan: plan,
        met: met,
        weighted: weighted,
        unit: unit,
      ).values;
      // Bugünkü önceki set önerisinden saptıysa (altında ya da üstünde), kullanıcı bugün
      // ona göre gidiyor: aynı değerleri öner.
      if (_differs(todayPrev, prevTarget, tracking: plan.tracking, weighted: weighted)) {
        return Suggestion(
          values: _valuesOf(todayPrev, weighted: weighted),
          kind: SuggestionKind.same,
          lastValues: _valuesOf(base, weighted: weighted),
        );
      }
    }
  }

  return _progress(base, plan: plan, met: met, weighted: weighted, unit: unit);
}
