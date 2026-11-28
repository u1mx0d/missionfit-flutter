import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/motivation.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/units.dart';

int _n = 0;
LoggedSet set(String exId, int idx, {double? w, int? reps, int? dur}) => LoggedSet(
  id: 'm${_n++}',
  exerciseId: exId,
  exerciseOrder: 0,
  setIndex: idx,
  reps: reps,
  durationSeconds: dur,
  weightKg: w,
  completedAt: DateTime.utc(2026, 11, 25, 10),
);

void main() {
  group('weeklyTotal', () {
    test('reps [8, 9] → 17', () {
      expect(
        weeklyTotal(
          [set('dips', 1, reps: 8), set('dips', 2, reps: 9)],
          'reps',
          'bodyweight',
          WeightUnit.kg,
        ),
        17,
      );
    });

    test('duration [30, 45] → 75', () {
      expect(
        weeklyTotal(
          [set('plank', 1, dur: 30), set('plank', 2, dur: 45)],
          'duration',
          'bodyweight',
          WeightUnit.kg,
        ),
        75,
      );
    });

    test('barbell kg 60×8 + 60×8 → 960', () {
      expect(
        weeklyTotal(
          [set('bench', 1, w: 60, reps: 8), set('bench', 2, w: 60, reps: 8)],
          'weight_reps',
          'barbell',
          WeightUnit.kg,
        ),
        960,
      );
    });

    test('barbell lb 61.235 kg ×1 → 135 (±0,1)', () {
      expect(
        weeklyTotal([set('bench', 1, w: 61.235, reps: 1)], 'weight_reps', 'barbell', WeightUnit.lb),
        closeTo(135, 0.1),
      );
    });

    test('bodyweight weight_reps [10] → 10', () {
      expect(
        weeklyTotal([set('pushup', 1, reps: 10)], 'weight_reps', 'bodyweight', WeightUnit.kg),
        10,
      );
    });
  });

  group('consecutiveWeeks', () {
    test('bu hafta + önceki 2 hafta → 3', () {
      expect(consecutiveWeeks({'2026-11-23', '2026-11-16', '2026-11-09'}, '2026-11-23'), 3);
    });

    test('bu hafta yok → 0', () {
      expect(consecutiveWeeks({'2026-11-16', '2026-11-09'}, '2026-11-23'), 0);
    });

    test('arada boşluk → bu haftadan boşluğa kadar', () {
      expect(consecutiveWeeks({'2026-11-23', '2026-11-09', '2026-11-02'}, '2026-11-23'), 1);
    });
  });

  group('motivationLine', () {
    test('satır 1: Dips reps', () {
      final line = motivationLine(
        MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: [
            set('dips', 1, reps: 9),
            set('dips', 2, reps: 9),
            set('dips', 3, reps: 9),
          ],
          exerciseLastWeek: [
            set('dips', 1, reps: 8),
            set('dips', 2, reps: 8),
            set('dips', 3, reps: 8),
          ],
        ),
        WeightUnit.kg,
      );
      expect(line, 'Dips: bu hafta 27 tekrar, geçen hafta 24.');
    });

    test('satır 1 atlanır → satır 2: omuz ve hedef eki', () {
      final line = motivationLine(
        MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: [set('dips', 1, reps: 8)],
          exerciseLastWeek: [set('dips', 1, reps: 12)],
          region: BodyRegion.shoulders,
          regionSetsThisWeek: 11,
          regionSetsLastWeek: 6,
          goalMoves: const ['handstand'],
        ),
        WeightUnit.kg,
      );
      expect(line, 'Bu hafta omuz: 11 set, geçen hafta 6 · Handstand hedefin için.');
    });

    test('satır 2 yarım set: 5,5 / 4', () {
      final line = motivationLine(
        MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: const [],
          exerciseLastWeek: const [],
          region: BodyRegion.shoulders,
          regionSetsThisWeek: 5.5,
          regionSetsLastWeek: 4,
        ),
        WeightUnit.kg,
      );
      expect(line, 'Bu hafta omuz: 5,5 set, geçen hafta 4.');
    });

    test('satır 3: süreklilik 3 hafta', () {
      final line = motivationLine(
        MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: const [],
          exerciseLastWeek: const [],
          consecutiveWeeks: 3,
        ),
        WeightUnit.kg,
      );
      expect(line, '3 haftadır her hafta antrenmandasın.');
    });

    // Review Focus #5
    test('hiçbiri uygun değil → null', () {
      final line = motivationLine(
        const MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: [],
          exerciseLastWeek: [],
          region: null,
          consecutiveWeeks: 1,
        ),
        WeightUnit.kg,
      );
      expect(line, isNull);
    });

    test('olumsuz yok: iki karşılaştırma da düşüşte → null', () {
      final line = motivationLine(
        MotivationFacts(
          exerciseName: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
          exerciseThisWeek: [set('dips', 1, reps: 10)],
          exerciseLastWeek: [set('dips', 1, reps: 20)],
          region: BodyRegion.chest,
          regionSetsThisWeek: 3,
          regionSetsLastWeek: 8,
          consecutiveWeeks: 0,
        ),
        WeightUnit.kg,
      );
      expect(line, isNull);
    });
  });
}
