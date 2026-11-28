import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/ui/calories/meal_flow.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:timezone/data/latest.dart' as tzdata;

LoggedFood _entry({
  required String id,
  required Meal meal,
  required String name,
  double amount = 100,
  AmountUnit unit = AmountUnit.g,
  double grams = 100,
  required double kcal,
  double protein = 20,
  double carb = 30,
  double fat = 10,
  required DateTime loggedAt,
}) => LoggedFood(
  id: id,
  date: '2026-11-28',
  meal: meal,
  name: name,
  amount: amount,
  unit: unit,
  grams: grams,
  kcal: kcal,
  protein: protein,
  carb: carb,
  fat: fat,
  loggedAt: loggedAt,
);

Future<void> _pumpFlow(
  WidgetTester tester, {
  List<LoggedFood> foods = const [],
  int? target = 2400,
  int minutesOfDay = 13 * 60,
  bool isToday = true,
  ValueChanged<Meal>? onAddMeal,
  ValueChanged<LoggedFood>? onEditEntry,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  bool disableAnimations = false,
  ScrollController? scrollController,
  Size size = const Size(400, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final consumed = foods.fold<double>(0, (s, e) => s + e.kcal);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildThemeData(
        MfTheme.build(
          family,
          brightness,
          family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
        ),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          controller: scrollController,
          padding: const EdgeInsets.all(16),
          children: [
            MealFlow(
              foods: foods,
              target: target,
              consumedKcal: consumed,
              minutesOfDay: minutesOfDay,
              timeZone: 'UTC',
              isToday: isToday,
              onAddMeal: onAddMeal,
              onEditEntry: onEditEntry,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('dört öğün başlığı her zaman var ve sabit sırayla dizilir', (t) async {
    await _pumpFlow(t);

    expect(find.text('Kahvaltı'), findsOneWidget);
    expect(find.text('Öğle'), findsOneWidget);
    expect(find.text('Akşam'), findsOneWidget);
    expect(find.text('Atıştırmalık'), findsOneWidget);
    expect(find.text('boş'), findsNWidgets(4));
    expect(find.text('+ ekle'), findsNWidgets(4));
    expect(find.byKey(const Key('add-next-meal')), findsNothing);

    final breakfastY = t.getTopLeft(find.byKey(const Key('meal-block-breakfast'))).dy;
    final lunchY = t.getTopLeft(find.byKey(const Key('meal-block-lunch'))).dy;
    final dinnerY = t.getTopLeft(find.byKey(const Key('meal-block-dinner'))).dy;
    final snackY = t.getTopLeft(find.byKey(const Key('meal-block-snack'))).dy;
    expect(breakfastY, lessThan(lunchY));
    expect(lunchY, lessThan(dinnerY));
    expect(dinnerY, lessThan(snackY));
  });

  testWidgets('kayıtlı öğünler de ilk kayıt saatine göre değil sabit öğün sırasıyla dizilir', (
    t,
  ) async {
    final foods = [
      _entry(
        id: 's1',
        meal: Meal.snack,
        name: 'Badem',
        kcal: 180,
        loggedAt: DateTime.utc(2026, 11, 28, 7, 30),
      ),
      _entry(
        id: 'b1',
        meal: Meal.breakfast,
        name: 'Yumurta',
        kcal: 300,
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
      ),
    ];

    await _pumpFlow(t, foods: foods);

    final breakfastY = t.getTopLeft(find.byKey(const Key('meal-block-breakfast'))).dy;
    final lunchY = t.getTopLeft(find.byKey(const Key('meal-block-lunch'))).dy;
    final dinnerY = t.getTopLeft(find.byKey(const Key('meal-block-dinner'))).dy;
    final snackY = t.getTopLeft(find.byKey(const Key('meal-block-snack'))).dy;
    expect(breakfastY, lessThan(lunchY));
    expect(lunchY, lessThan(dinnerY));
    expect(dinnerY, lessThan(snackY));
  });

  testWidgets('boş öğünde "+ ekle" düğmesi onAdd(meal) çağırır', (t) async {
    final added = <Meal>[];
    await _pumpFlow(t, onAddMeal: added.add);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.tap(find.byKey(const Key('meal-add-snack')));

    expect(added, [Meal.lunch, Meal.snack]);
  });

  testWidgets('şu anki öğün yalnızca bugün seçiliyken vurgulanır', (t) async {
    await _pumpFlow(t, minutesOfDay: 13 * 60, isToday: true);

    expect(find.byKey(const Key('meal-current-lunch')), findsOneWidget);
    expect(find.byKey(const Key('meal-current-breakfast')), findsNothing);
    expect(find.byKey(const Key('meal-current-dinner')), findsNothing);
    expect(find.byKey(const Key('meal-current-snack')), findsNothing);

    await _pumpFlow(t, minutesOfDay: 13 * 60, isToday: false);

    expect(find.byKey(const Key('meal-current-breakfast')), findsNothing);
    expect(find.byKey(const Key('meal-current-lunch')), findsNothing);
    expect(find.byKey(const Key('meal-current-dinner')), findsNothing);
    expect(find.byKey(const Key('meal-current-snack')), findsNothing);
  });

  testWidgets('dilime dokununca öğün seçilir, tekrar dokununca seçim kalkar', (t) async {
    await _pumpFlow(t, minutesOfDay: 9 * 60);

    await t.tap(find.byKey(const Key('meal-slice-dinner')));
    await t.pump();
    expect(find.byKey(const Key('meal-selected-dinner')), findsOneWidget);

    await t.tap(find.byKey(const Key('meal-slice-dinner')));
    await t.pump();
    expect(find.byKey(const Key('meal-selected-dinner')), findsNothing);

    await t.tap(find.byKey(const Key('meal-header-snack')));
    await t.pump();
    expect(find.byKey(const Key('meal-selected-snack')), findsOneWidget);

    await t.tap(find.byKey(const Key('meal-slice-lunch')));
    await t.pump();
    expect(find.byKey(const Key('meal-selected-snack')), findsNothing);
    expect(find.byKey(const Key('meal-selected-lunch')), findsOneWidget);
  });

  testWidgets('seçim yapılınca sayfa seçilen öğün bloğuna kayar', (t) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    final foods = [
      for (var i = 0; i < 6; i++)
        _entry(
          id: 'b$i',
          meal: Meal.breakfast,
          name: 'Kahvaltı kalem $i',
          kcal: 150,
          loggedAt: DateTime.utc(2026, 11, 28, 8, i),
        ),
    ];

    await _pumpFlow(t, foods: foods, scrollController: controller, size: const Size(400, 320));
    expect(controller.offset, 0);

    await t.tap(find.byKey(const Key('meal-slice-snack')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));

    // Kaydırma seçimden sonraki karede başlar (post-frame), 280 ms sürer.
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('meal-selected-snack')), findsOneWidget);
    expect(controller.offset, greaterThan(0));
  });

  testWidgets('azaltılmış harekette animasyon yok', (t) async {
    await _pumpFlow(t, disableAnimations: true, minutesOfDay: 9 * 60);

    await t.tap(find.byKey(const Key('meal-slice-dinner')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('meal-selected-dinner')), findsOneWidget);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('dokunma alanları ≥ 48 dp ve Mono temada taşma yok', (t) async {
    final foods = [
      _entry(
        id: 'b1',
        meal: Meal.breakfast,
        name: 'Yulaf',
        kcal: 420,
        loggedAt: DateTime.utc(2026, 11, 28, 8, 15),
      ),
    ];

    await _pumpFlow(t, foods: foods, family: ThemeFamily.mono, brightness: Brightness.dark);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    expect(t.takeException(), isNull);
  });
}
