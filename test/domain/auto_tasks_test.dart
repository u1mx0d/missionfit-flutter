import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/auto_tasks.dart';
import 'package:missionfit/domain/nutrition.dart';

void main() {
  group('autoKindForSlug', () {
    test('autoKindForSlug maps three slugs', () {
      expect(autoKindForSlug('workout-3x'), AutoKind.workout);
      expect(autoKindForSlug('log-meals'), AutoKind.meals);
      expect(autoKindForSlug('protein-goal'), AutoKind.protein);
      expect(autoKindForSlug(null), isNull);
      expect(autoKindForSlug(''), isNull);
      expect(autoKindForSlug('water'), isNull);
    });
  });

  group('autoProgressFor', () {
    test('antrenman: tamamlanan oturum >= 1 ise met true, değer yok', () {
      expect(
        autoProgressFor(AutoKind.workout, const AutoTaskSignals(completedWorkouts: 0)),
        const AutoProgress(met: false),
      );
      expect(
        autoProgressFor(AutoKind.workout, const AutoTaskSignals(completedWorkouts: 1)),
        const AutoProgress(met: true),
      );
      expect(
        autoProgressFor(AutoKind.workout, const AutoTaskSignals(completedWorkouts: 3)),
        const AutoProgress(met: true),
      );
    });

    test('meals needs breakfast lunch dinner', () {
      expect(
        autoProgressFor(
          AutoKind.meals,
          const AutoTaskSignals(loggedMeals: {Meal.breakfast, Meal.lunch, Meal.snack}),
        ),
        const AutoProgress(met: false, value: 2, target: 3, label: '2 / 3 öğün'),
      );
      expect(
        autoProgressFor(
          AutoKind.meals,
          const AutoTaskSignals(loggedMeals: {Meal.breakfast, Meal.lunch, Meal.dinner}),
        ),
        const AutoProgress(met: true, value: 3, target: 3, label: '3 / 3 öğün'),
      );
      expect(
        autoProgressFor(AutoKind.meals, const AutoTaskSignals(loggedMeals: {Meal.snack})),
        const AutoProgress(met: false, value: 0, target: 3, label: '0 / 3 öğün'),
      );
    });

    test('protein met at target', () {
      expect(
        autoProgressFor(
          AutoKind.protein,
          const AutoTaskSignals(proteinGrams: 92, proteinTargetG: 140),
        ),
        const AutoProgress(met: false, value: 92, target: 140, label: '92 / 140 g'),
      );
      expect(
        autoProgressFor(
          AutoKind.protein,
          const AutoTaskSignals(proteinGrams: 140, proteinTargetG: 140),
        ),
        const AutoProgress(met: true, value: 140, target: 140, label: '140 / 140 g'),
      );
      expect(
        autoProgressFor(
          AutoKind.protein,
          const AutoTaskSignals(proteinGrams: 155, proteinTargetG: 140),
        ),
        const AutoProgress(met: true, value: 155, target: 140, label: '155 / 140 g'),
      );
      expect(
        autoProgressFor(
          AutoKind.protein,
          const AutoTaskSignals(proteinGrams: 150, proteinTargetG: null),
        ),
        const AutoProgress(met: false),
      );
      expect(
        autoProgressFor(
          AutoKind.protein,
          const AutoTaskSignals(proteinGrams: 150, proteinTargetG: 0),
        ),
        const AutoProgress(met: false),
      );
    });
  });

  group('evaluateAutoTask', () {
    test('only today evaluated', () {
      const signals = AutoTaskSignals(
        completedWorkouts: 1,
        loggedMeals: {Meal.breakfast, Meal.lunch, Meal.dinner},
        proteinGrams: 150,
        proteinTargetG: 140,
      );
      expect(
        evaluateAutoTask(
          slug: 'workout-3x',
          signals: signals,
          date: '2026-12-03',
          today: '2026-12-04',
        ),
        isNull,
      );
      expect(
        evaluateAutoTask(
          slug: 'log-meals',
          signals: signals,
          date: '2026-12-05',
          today: '2026-12-04',
        ),
        isNull,
      );
      expect(
        evaluateAutoTask(
          slug: 'workout-3x',
          signals: signals,
          date: '2026-12-04',
          today: '2026-12-04',
        ),
        const AutoProgress(met: true),
      );
      expect(
        evaluateAutoTask(slug: 'water', signals: signals, date: '2026-12-04', today: '2026-12-04'),
        isNull,
      );
    });
  });

  group('weigh-in', () {
    test('weigh-in slug maps to weighIn', () {
      expect(autoKindForSlug('weigh-in'), AutoKind.weighIn);
    });
    test('weighIn met when weighed this week', () {
      expect(autoProgressFor(AutoKind.weighIn, const AutoTaskSignals()).met, isFalse);
      expect(
        autoProgressFor(AutoKind.weighIn, const AutoTaskSignals(weighedThisWeek: true)).met,
        isTrue,
      );
    });
  });
}
