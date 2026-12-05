import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/today_tip.dart';

const catalog = {
  'pike-push-up': 'Pike şınav',
  'dips': 'Dips (Paralel Bar)',
  'hollow-hold': 'Hollow body tutuş',
  'handstand-hold': 'Handstand (duvarsız tutuş)',
  'wall-handstand': 'Duvarda handstand',
  'australian-row': 'Australian row',
  'hanging-leg-raise': 'Asılı Bacak Kaldırma',
  'tuck-front-lever': 'Toplu front lever',
  'front-lever': 'Front lever',
  'push-up': 'Şınav',
  'bench-press': 'Bench Press',
  'plank': 'Plank',
  'back-squat': 'Squat',
  'lunge': 'Lunge (Hamle)',
  'romanian-deadlift': 'Romanian Deadlift',
  'mobility-flow': 'Esneme / mobilite',
};

TipInputs inputs({
  int now = 600,
  bool active = false,
  bool trainedToday = false,
  int consecutive = 0,
  Map<BodyRegion, int?> days = const {},
  Map<BodyRegion, double> sets = const {},
  List<String> goals = const [],
  double protein = 0,
  int? proteinTarget,
  bool hasAny = true,
  Map<String, String> names = catalog,
}) => TipInputs(
  nowMinutes: now,
  activeWorkout: active,
  trainedToday: trainedToday,
  consecutiveTrainingDays: consecutive,
  daysSinceRegion: {for (final r in BodyRegion.values) r: days.containsKey(r) ? days[r] : 1},
  setsLast7: {for (final r in BodyRegion.values) r: sets[r] ?? 6},
  goalKeys: goals,
  proteinG: protein,
  proteinTargetG: proteinTarget,
  currentMeal: Meal.dinner,
  hasAnyWorkout: hasAny,
  catalogNames: names,
);

final src = RuleTipSource();

void main() {
  test('1 active workout hides tip', () {
    expect(src.tipFor(inputs(active: true, trainedToday: true, proteinTarget: 140)), isNull);
  });

  test('kural sırası: aktif antrenman diğerlerini ezer', () {
    expect(src.tipFor(inputs(active: true, hasAny: false)), isNull);
  });

  test('2 trained today with protein short shows protein', () {
    final t = src.tipFor(inputs(trainedToday: true, protein: 92, proteinTarget: 140))!;
    expect(t.title, 'Protein: 48 g kaldı');
    expect(t.action, const TipAddFood(Meal.dinner));
    expect(t.actionLabel, 'Yemek ekle');
  });

  test('2 trained today with protein done', () {
    final t = src.tipFor(inputs(trainedToday: true, protein: 150, proteinTarget: 140))!;
    expect(t.title, 'Bugünkü iş tamam');
    expect(t.action, const TipNone());
    expect(t.actionLabel, isNull);
  });

  test('3 three days in a row suggests rest and mobility', () {
    final t = src.tipFor(inputs(consecutive: 3, goals: ['handstand']))!;
    expect(t.title, 'Dinlenme günü');
    expect(t.body, '3 gündür üst üste çalıştın. Bugün esneme yap, kaslar dinlenirken büyür.');
    expect(t.action, const TipStartWorkout(['mobility-flow']));
    expect(t.actionLabel, 'Esneme yap');
  });

  test('4 late evening with protein done shows nothing', () {
    expect(
      src.tipFor(inputs(now: 21 * 60 + 30, goals: ['handstand'], protein: 150, proteinTarget: 140)),
      isNull,
    );
  });

  test('4 late evening with protein short shows protein', () {
    final t = src.tipFor(inputs(now: 21 * 60 + 30, protein: 100, proteinTarget: 140))!;
    expect(t.title, 'Protein: 40 g kaldı');
  });

  test('5 handstand goal with shoulders 4 days', () {
    final t = src.tipFor(inputs(goals: ['handstand'], days: {BodyRegion.shoulders: 4}))!;
    expect(t.title, 'Omuz günü');
    expect(
      t.body,
      '4 gündür omuz çalışmadın. Handstand hedefin için Pike şınav ve Dips seni en hızlı ilerletir.',
    );
    expect(t.actionLabel, 'Antrenmana başla');
    final a = t.action as TipStartWorkout;
    expect(a.slugs.length, lessThanOrEqualTo(4));
    expect(a.slugs.first, 'pike-push-up');
    expect(a.slugs, everyElement(isIn(catalog.keys)));
  });

  test('5 drops moves missing from catalog', () {
    final names = Map.of(catalog)..remove('pike-push-up');
    final t = src.tipFor(
      inputs(goals: ['handstand'], days: {BodyRegion.shoulders: 4}, names: names),
    )!;
    final a = t.action as TipStartWorkout;
    expect(a.slugs, isNot(contains('pike-push-up')));
    expect(t.body, contains('Dips ve Hollow body tutuş'));
  });

  test('5 front lever picks the longer untrained region', () {
    final t = src.tipFor(
      inputs(goals: ['front_lever'], days: {BodyRegion.back: 3, BodyRegion.core: 5}),
    )!;
    expect(t.title, 'Karın günü');
  });

  test('5 region not trained in two weeks', () {
    final t = src.tipFor(inputs(goals: ['handstand'], days: {BodyRegion.shoulders: null}))!;
    expect(t.body, startsWith('Son iki haftada omuz çalışmadın.'));
  });

  test('6 goal regions fresh falls back to least trained region', () {
    final t = src.tipFor(
      inputs(goals: ['handstand'], days: {BodyRegion.shoulders: 1}, sets: {BodyRegion.legs: 2}),
    )!;
    expect(t.title, 'Bacak günü');
    expect(t.body, isNot(contains('hedefin')));
    final a = t.action as TipStartWorkout;
    expect(a.slugs, everyElement(isIn(catalog.keys)));
    expect(a.slugs, isNotEmpty);
  });

  test('6 no goals uses least trained region', () {
    final t = src.tipFor(inputs(sets: {BodyRegion.core: 0}))!;
    expect(t.title, 'Karın günü');
  });

  test('7 no history suggests first workout', () {
    final t = src.tipFor(inputs(hasAny: false, goals: ['handstand']))!;
    expect(t.title, 'İlk antrenmanını başlat');
    expect(t.action, const TipOpenTraining());
  });

  test('every goal key has support slugs entry', () {
    for (final k in goalSupportSlugs.keys) {
      expect(goalSupportSlugs[k], isNotNull);
    }
    expect(goalSupportSlugs.length, 24);
  });
}
