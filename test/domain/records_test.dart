import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/records.dart';
import 'package:missionfit/domain/units.dart';

int _n = 0;
LoggedSet set(String exId, int idx, {int order = 0, double? w, int? reps, int? dur}) => LoggedSet(
  id: 'r${_n++}',
  exerciseId: exId,
  exerciseOrder: order,
  setIndex: idx,
  reps: reps,
  durationSeconds: dur,
  weightKg: w,
  completedAt: DateTime.utc(2026, 11, 20, 10),
);

void main() {
  test('recordMetricFor', () {
    expect(recordMetricFor('weight_reps', 'barbell'), RecordMetric.weight);
    expect(recordMetricFor('weight_reps', 'bodyweight'), RecordMetric.reps);
    expect(recordMetricFor('duration', 'bodyweight'), RecordMetric.duration);
  });

  group('brokenRecord', () {
    test('reps: kesin geçiş kırar', () {
      final s = set('dips', 1, reps: 12);
      final br = brokenRecord(s, [
        set('dips', 1, reps: 10),
        set('dips', 2, reps: 11),
      ], RecordMetric.reps);
      expect(br, isNotNull);
      expect(br!.value, 12);
      expect(br.previous, 11);
    });

    // Review Focus #3
    test('eşitlik rekor değildir', () {
      final s = set('dips', 1, reps: 12);
      expect(brokenRecord(s, [set('dips', 1, reps: 12)], RecordMetric.reps), isNull);
    });

    // Review Focus #3
    test('ilk kez yapılan harekette kutlama olmaz', () {
      final s = set('dips', 1, reps: 12);
      expect(brokenRecord(s, const [], RecordMetric.reps), isNull);
    });

    test('weight: 62,5×1 kırar; 70×0 ölçülemez', () {
      final prior = [set('bench', 1, w: 60, reps: 5)];
      final br = brokenRecord(set('bench', 1, w: 62.5, reps: 1), prior, RecordMetric.weight);
      expect(br, isNotNull);
      expect(br!.value, 62.5);
      expect(br.previous, 60);
      expect(brokenRecord(set('bench', 2, w: 70, reps: 0), prior, RecordMetric.weight), isNull);
    });

    test('duration: 45 sn → 50 sn kırılır', () {
      final br = brokenRecord(set('plank', 1, dur: 50), [
        set('plank', 1, dur: 45),
      ], RecordMetric.duration);
      expect(br, isNotNull);
      expect(br!.value, 50);
      expect(br.previous, 45);
    });
  });

  group('sessionRecords', () {
    test('aynı oturumda art arda kırılışta son değer, oturum öncesi previous', () {
      final s1 = set('dips', 1, reps: 11);
      final s2 = set('dips', 2, reps: 12);
      final recs = sessionRecords(
        sessionSets: [s2, s1],
        historyByExercise: {
          'dips': [set('dips', 1, reps: 10)],
        },
        metricByExercise: const {'dips': RecordMetric.reps},
      );
      expect(recs, hasLength(1));
      expect(recs.single.setId, s2.id);
      expect(recs.single.value, 12);
      expect(recs.single.previous, 10);
    });

    test('geçmişi olmayan hareket → boş', () {
      final recs = sessionRecords(
        sessionSets: [set('dips', 1, reps: 10), set('dips', 2, reps: 12)],
        historyByExercise: const {},
        metricByExercise: const {'dips': RecordMetric.reps},
      );
      expect(recs, isEmpty);
    });
  });

  group('recordValueText', () {
    test('reps → tekrar metni', () {
      expect(recordValueText(RecordMetric.reps, 12, 'bodyweight', WeightUnit.kg), '12 tekrar');
    });

    test('duration → formatSeconds', () {
      expect(recordValueText(RecordMetric.duration, 45, 'bodyweight', WeightUnit.kg), '0:45');
      expect(recordValueText(RecordMetric.duration, 125, 'bodyweight', WeightUnit.lb), '2:05');
    });

    test('weight → kg ve lb (adım ızgarasına oturtularak)', () {
      expect(recordValueText(RecordMetric.weight, 62.5, 'barbell', WeightUnit.kg), '62,5 kg');
      expect(recordValueText(RecordMetric.weight, 60, 'barbell', WeightUnit.kg), '60 kg');
      expect(recordValueText(RecordMetric.weight, 61.2, 'barbell', WeightUnit.lb), '135 lb');
    });
  });
}
