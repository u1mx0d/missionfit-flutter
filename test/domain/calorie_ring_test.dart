import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/calorie_ring.dart';
import 'package:missionfit/domain/nutrition.dart';

void main() {
  group('calorieRing', () {
    test('ring remaining', () {
      final r = calorieRing(consumed: 1450, target: 2200);
      expect(r.mode, RingMode.remaining);
      expect(r.fill, closeTo(1450 / 2200, 1e-9));
      expect(r.centerKcal, 750);
    });

    test('ring exact target', () {
      final r = calorieRing(consumed: 2200, target: 2200);
      expect(r, const CalorieRing(mode: RingMode.remaining, fill: 1, centerKcal: 0));
    });

    test('ring over', () {
      final r = calorieRing(consumed: 2380, target: 2200);
      expect(r, const CalorieRing(mode: RingMode.over, fill: 1, centerKcal: 180));
    });

    test('ring no target', () {
      expect(
        calorieRing(consumed: 900.4, target: null),
        const CalorieRing(mode: RingMode.noTarget, fill: 0, centerKcal: 900),
      );
      expect(calorieRing(consumed: 900, target: 0).mode, RingMode.noTarget);
    });

    test('ring rounds consumed like the calorie sentence', () {
      final r = calorieRing(consumed: 1449.6, target: 2200);
      expect(r.centerKcal, 750);
    });
  });

  test('meal button labels', () {
    expect(mealButtonLabel(Meal.breakfast), 'Kahvaltı ekle');
    expect(mealButtonLabel(Meal.lunch), 'Öğle yemeği ekle');
    expect(mealButtonLabel(Meal.dinner), 'Akşam yemeği ekle');
    expect(mealButtonLabel(Meal.snack), 'Ara öğün ekle');
  });

  group('lastWorkoutLine', () {
    test('yesterday with record', () {
      expect(
        lastWorkoutLine(
          date: '2026-12-04',
          today: '2026-12-05',
          name: 'İtiş',
          minutes: 52,
          records: 1,
        ),
        'Dün · İtiş · 52 dk · 1 rekor',
      );
    });

    test('today without records', () {
      expect(
        lastWorkoutLine(
          date: '2026-12-05',
          today: '2026-12-05',
          name: 'Bacak',
          minutes: 40,
          records: 0,
        ),
        'Bugün · Bacak · 40 dk',
      );
    });

    test('this week uses weekday name', () {
      expect(
        lastWorkoutLine(
          date: '2026-12-02',
          today: '2026-12-05',
          name: 'Çekiş',
          minutes: 45,
          records: 2,
        ),
        'Çarşamba · Çekiş · 45 dk · 2 rekor',
      );
    });

    test('older uses day and month', () {
      expect(
        lastWorkoutLine(
          date: '2026-11-20',
          today: '2026-12-05',
          name: 'Tam vücut',
          minutes: 60,
          records: 0,
        ),
        '20 Kasım · Tam vücut · 60 dk',
      );
    });
  });
}
