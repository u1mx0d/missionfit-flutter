/// Kişisel rekor kuralları (Aşama 2b). Saf Dart.
library;

import 'active_workout.dart';
import 'format.dart';
import 'units.dart';
import 'weight_step.dart';

enum RecordMetric { reps, duration, weight }

/// Rekor değerini kullanıcı biriminde biçimler (`12 tekrar`, `1:05`, `62,5 kg`).
String recordValueText(RecordMetric m, double value, String equipment, WeightUnit unit) =>
    switch (m) {
      RecordMetric.reps => '${value.round()} tekrar',
      RecordMetric.duration => formatSeconds(value.round()),
      RecordMetric.weight => '${formatAmount(shownWeight(value, equipment, unit))} ${unit.name}',
    };

RecordMetric recordMetricFor(String tracking, String equipment) {
  if (tracksWeight(tracking, equipment)) return RecordMetric.weight;
  if (tracking == 'duration') return RecordMetric.duration;
  return RecordMetric.reps;
}

/// Setin ölçü değeri; ölçülemiyorsa null (weight için reps < 1 ya da ağırlık yok).
double? recordValue(LoggedSet s, RecordMetric m) {
  switch (m) {
    case RecordMetric.weight:
      final w = s.weightKg;
      final r = s.reps ?? 0;
      if (w == null || w <= 0 || r < 1) return null;
      return w;
    case RecordMetric.reps:
      final r = s.reps;
      if (r == null || r <= 0) return null;
      return r.toDouble();
    case RecordMetric.duration:
      final d = s.durationSeconds;
      if (d == null || d <= 0) return null;
      return d.toDouble();
  }
}

class RecordBreak {
  const RecordBreak({
    required this.exerciseId,
    required this.setId,
    required this.metric,
    required this.value,
    required this.previous,
  });

  final String exerciseId;
  final String setId;
  final RecordMetric metric;
  final double value; // weight için kg
  final double previous; // önceki en iyi

  @override
  bool operator ==(Object other) =>
      other is RecordBreak &&
      other.exerciseId == exerciseId &&
      other.setId == setId &&
      other.metric == metric &&
      other.value == value &&
      other.previous == previous;

  @override
  int get hashCode => Object.hash(exerciseId, setId, metric, value, previous);
}

/// [set], [prior] içindeki en iyi değeri kesin geçiyorsa RecordBreak; prior'da ölçülebilir
/// set yoksa (ilk kez) ya da eşit/küçükse null.
RecordBreak? brokenRecord(LoggedSet set, List<LoggedSet> prior, RecordMetric metric) {
  final val = recordValue(set, metric);
  if (val == null) return null;
  double? best;
  for (final p in prior) {
    if (p.exerciseId != set.exerciseId) continue;
    final pv = recordValue(p, metric);
    if (pv != null && (best == null || pv > best)) best = pv;
  }
  if (best == null || val <= best) return null;
  return RecordBreak(
    exerciseId: set.exerciseId,
    setId: set.id,
    metric: metric,
    value: val,
    previous: best,
  );
}

/// Oturumda kırılan rekorlar: [sessionSets] sırayla (exerciseOrder, setIndex) gezilir; her set
/// [history] + oturumdaki önceki setlere göre değerlendirilir. Hareket başına yalnızca son
/// (en büyük) kırılış döner, `previous` = oturum öncesi en iyi.
List<RecordBreak> sessionRecords({
  required List<LoggedSet> sessionSets,
  required Map<String, List<LoggedSet>> historyByExercise,
  required Map<String, RecordMetric> metricByExercise,
}) {
  final ordered = [...sessionSets]
    ..sort((a, b) {
      final byOrder = a.exerciseOrder.compareTo(b.exerciseOrder);
      return byOrder != 0 ? byOrder : a.setIndex.compareTo(b.setIndex);
    });

  final priors = <String, List<LoggedSet>>{};
  final preSessionBest = <String, double?>{};
  final latest = <String, RecordBreak>{};

  for (final s in ordered) {
    final metric = metricByExercise[s.exerciseId];
    if (metric == null) continue;
    final prior = priors.putIfAbsent(s.exerciseId, () {
      final hist = historyByExercise[s.exerciseId] ?? const <LoggedSet>[];
      double? best;
      for (final h in hist) {
        if (h.exerciseId != s.exerciseId) continue;
        final hv = recordValue(h, metric);
        if (hv != null && (best == null || hv > best)) best = hv;
      }
      preSessionBest[s.exerciseId] = best;
      return [...hist];
    });
    if (preSessionBest[s.exerciseId] == null) continue;

    final br = brokenRecord(s, prior, metric);
    prior.add(s);
    if (br != null) {
      latest[s.exerciseId] = RecordBreak(
        exerciseId: br.exerciseId,
        setId: br.setId,
        metric: br.metric,
        value: br.value,
        previous: preSessionBest[s.exerciseId]!,
      );
    }
  }
  return latest.values.toList();
}
