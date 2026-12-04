import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/calories/food_amount_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _chickenItem = FoodItem(
  foodId: 'f-chicken',
  name: 'Tavuk göğsü',
  per100: FoodNutrients(
    kcalPer100g: 165,
    proteinPer100g: 31,
    carbPer100g: 0,
    fatPer100g: 3.6,
    defaultServingGrams: 150,
  ),
  servingGrams: 150,
  servingLabel: '1 porsiyon (150 g)',
);

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries({List<RecentFood> favorites = const []}) : favoritesList = List.of(favorites);

  final List<RecentFood> favoritesList;

  @override
  Future<List<RecentFood>> favorites(String userId) async => List.of(favoritesList);

  @override
  Future<List<FoodItem>> search(String userId, String query, {int limit = 30}) async => const [];
}

class _FakeFoodRepository extends Fake implements FoodRepository {
  _FakeFoodRepository(this.queries);

  final _FakeFoodQueries queries;
  final List<({FoodItem item, bool favorite})> setFavoriteCalls = [];

  @override
  Future<void> setFavorite(FoodItem item, {required bool favorite}) async {
    setFavoriteCalls.add((item: item, favorite: favorite));
    final key = item.foodId ?? (item.customFoodId != null ? 'c:${item.customFoodId}' : null);
    if (key == null) return;
    if (favorite) {
      final exists = queries.favoritesList.any(
        (r) =>
            (r.item?.foodId ??
                (r.item?.customFoodId != null ? 'c:${r.item!.customFoodId}' : null)) ==
            key,
      );
      if (!exists) {
        final portion = defaultPortion(item);
        final calc = foodEntryCalc(item.per100, portion.amount, portion.unit);
        final kcal = calc is FoodCalcOk ? calc.values.kcal : item.per100.kcalPer100g;
        queries.favoritesList.add(
          RecentFood(
            item: item,
            name: item.name,
            amount: portion.amount,
            unit: portion.unit,
            kcal: kcal,
            lastAt: DateTime.utc(2026, 11, 28, 12, 0),
          ),
        );
      }
    } else {
      queries.favoritesList.removeWhere(
        (r) =>
            (r.item?.foodId ??
                (r.item?.customFoodId != null ? 'c:${r.item!.customFoodId}' : null)) ==
            key,
      );
    }
  }
}

Profile _profile() => const Profile(
  userId: 'u1',
  calorieTarget: 2400,
  calorieTargetIsManual: true,
  weightKg: 80,
  goal: Goal.lose,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<({_FakeFoodQueries queries, _FakeFoodRepository repo})> _pumpAmount(
  WidgetTester tester, {
  required FoodAmountArgs args,
  List<RecentFood> favorites = const [],
  TextScaler? textScaler,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final queries = _FakeFoodQueries(favorites: favorites);
  final repo = _FakeFoodRepository(queries);

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(_profile())),
      foodQueriesProvider.overrideWithValue(queries),
      foodRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildThemeData(
          MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi),
        ),
        builder: textScaler == null
            ? null
            : (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(textScaler: textScaler),
                child: child!,
              ),
        home: FoodAmountScreen(args: args),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (queries: queries, repo: repo);
}

bool _isChipSelected(WidgetTester t, Key key) => t
    .widget<Semantics>(
      find.descendant(
        of: find.byKey(key),
        matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected != null),
      ),
    )
    .properties
    .selected!;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('amount screen star toggles favorite', (t) async {
    final env = await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 1,
        initialUnit: AmountUnit.serving,
      ),
    );

    final starFinder = find.byKey(const Key('favorite-toggle'));
    expect(starFinder, findsOneWidget);
    expect(t.widget<IconButton>(starFinder).tooltip, 'Favorilere ekle');
    expect(find.byIcon(Icons.star_border), findsOneWidget);
    expect(
      t
          .widget<Semantics>(
            find.ancestor(
              of: starFinder,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.toggled != null,
              ),
            ),
          )
          .properties
          .toggled,
      isFalse,
    );

    await t.tap(starFinder);
    await t.pumpAndSettle();

    expect(env.repo.setFavoriteCalls, hasLength(1));
    expect(env.repo.setFavoriteCalls.single.item.foodId, _chickenItem.foodId);
    expect(env.repo.setFavoriteCalls.single.favorite, isTrue);
    expect(t.widget<IconButton>(starFinder).tooltip, 'Favorilerden çıkar');
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(
      t
          .widget<Semantics>(
            find.ancestor(
              of: starFinder,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.toggled != null,
              ),
            ),
          )
          .properties
          .toggled,
      isTrue,
    );

    await t.tap(starFinder);
    await t.pumpAndSettle();

    expect(env.repo.setFavoriteCalls, hasLength(2));
    expect(env.repo.setFavoriteCalls.last.favorite, isFalse);
    expect(t.widget<IconButton>(starFinder).tooltip, 'Favorilere ekle');
    expect(find.byIcon(Icons.star_border), findsOneWidget);
  });

  testWidgets('amount screen hides star when item is unknown', (t) async {
    final manualEntry = LoggedFood(
      id: 'm1',
      date: '2026-11-28',
      meal: Meal.lunch,
      name: 'Ev yemeği',
      amount: 200,
      unit: AmountUnit.g,
      grams: 200,
      kcal: 300,
      protein: 15,
      carb: 30,
      fat: 10,
      loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
    );

    await _pumpAmount(t, args: FoodAmountArgs.edit(entry: manualEntry));

    expect(find.byKey(const Key('favorite-toggle')), findsNothing);
  });

  testWidgets('kcal is the largest number', (t) async {
    await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 1,
        initialUnit: AmountUnit.serving,
      ),
    );

    final kcalWidget = t.widget<Text>(find.byKey(const Key('amount-kcal')));
    expect(kcalWidget.data, '248');
    expect(kcalWidget.style?.fontSize, 36);

    final macroWidget = t.widget<Text>(find.byKey(const Key('amount-macros')));
    expect(macroWidget.style?.fontSize, 16);
    expect(kcalWidget.style!.fontSize!, greaterThan(macroWidget.style!.fontSize!));
    expect(macroWidget.textSpan?.toPlainText(), 'P 47 · K 0 · Y 5 g');

    final theme = MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi);
    final spans = (macroWidget.textSpan! as TextSpan).children!.whereType<TextSpan>().toList();
    expect(spans.firstWhere((s) => s.text == 'P ').style?.color, theme.macroProtein);
    expect(spans.firstWhere((s) => s.text == 'K ').style?.color, theme.macroCarb);
    expect(spans.firstWhere((s) => s.text == 'Y ').style?.color, theme.macroFat);

    expect(find.text('KCAL'), findsNothing);
    expect(find.text('PROT'), findsNothing);
    expect(find.text('KARB'), findsNothing);
    expect(find.text('YAĞ'), findsNothing);
  });

  testWidgets('serving presets set amount', (t) async {
    await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 1,
        initialUnit: AmountUnit.serving,
      ),
    );

    expect(find.byKey(const Key('preset-0.5')), findsOneWidget);
    expect(find.byKey(const Key('preset-1')), findsOneWidget);
    expect(find.byKey(const Key('preset-1.5')), findsOneWidget);
    expect(find.byKey(const Key('preset-2')), findsOneWidget);
    expect(find.text('½'), findsOneWidget);
    expect(find.text('1½'), findsOneWidget);
    expect(find.byKey(const Key('preset-50')), findsNothing);
    expect(find.byKey(const Key('preset-100')), findsNothing);
    expect(find.byKey(const Key('preset-150')), findsNothing);
    expect(find.byKey(const Key('preset-200')), findsNothing);

    expect(_isChipSelected(t, const Key('preset-1')), isTrue);
    expect(_isChipSelected(t, const Key('preset-1.5')), isFalse);

    await t.tap(find.byKey(const Key('preset-1.5')));
    await t.pumpAndSettle();

    expect(t.widget<Text>(find.byKey(const Key('food-amount-value'))).data, '1,5');
    expect(t.widget<Text>(find.byKey(const Key('amount-kcal'))).data, '371');
    expect(find.text('Öğleye ekle · 371 kcal'), findsOneWidget);
    expect(_isChipSelected(t, const Key('preset-1.5')), isTrue);
    expect(_isChipSelected(t, const Key('preset-1')), isFalse);
  });

  testWidgets('gram presets shown in gram unit', (t) async {
    await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 100,
        initialUnit: AmountUnit.g,
      ),
    );

    expect(find.byKey(const Key('preset-50')), findsOneWidget);
    expect(find.byKey(const Key('preset-100')), findsOneWidget);
    expect(find.byKey(const Key('preset-150')), findsOneWidget);
    expect(find.byKey(const Key('preset-200')), findsOneWidget);
    expect(find.byKey(const Key('preset-0.5')), findsNothing);
    expect(find.byKey(const Key('preset-1')), findsNothing);
    expect(find.byKey(const Key('preset-1.5')), findsNothing);
    expect(find.byKey(const Key('preset-2')), findsNothing);

    expect(_isChipSelected(t, const Key('preset-100')), isTrue);
    expect(_isChipSelected(t, const Key('preset-150')), isFalse);

    await t.tap(find.byKey(const Key('preset-150')));
    await t.pumpAndSettle();

    expect(t.widget<Text>(find.byKey(const Key('food-amount-value'))).data, '150');
    expect(t.widget<Text>(find.byKey(const Key('amount-kcal'))).data, '248');
    expect(_isChipSelected(t, const Key('preset-150')), isTrue);
    expect(_isChipSelected(t, const Key('preset-100')), isFalse);
  });

  testWidgets('preset tap resets manual kcal', (t) async {
    final entry = LoggedFood(
      id: 'e-manual',
      date: '2026-11-28',
      meal: Meal.lunch,
      name: _chickenItem.name,
      foodId: _chickenItem.foodId,
      amount: 100,
      unit: AmountUnit.g,
      grams: 100,
      kcal: 999,
      protein: 31,
      carb: 0,
      fat: 3.6,
      manualKcal: true,
      loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
    );

    await _pumpAmount(
      t,
      args: FoodAmountArgs.edit(entry: entry, item: _chickenItem),
    );

    expect(t.widget<Text>(find.byKey(const Key('amount-kcal'))).data, '999');

    await t.tap(find.byKey(const Key('preset-200')));
    await t.pumpAndSettle();

    expect(t.widget<Text>(find.byKey(const Key('food-amount-value'))).data, '200');
    expect(t.widget<Text>(find.byKey(const Key('amount-kcal'))).data, '330');
  });

  testWidgets('long title wraps to two lines', (t) async {
    const longName =
        'Izgara Tavuk Göğsü Sebzeli Bulgur Pilavı ve Cacık ile Özel Öğle Menüsü Çok Uzun Başlık';
    const longItem = FoodItem(
      foodId: 'f-long',
      name: longName,
      per100: FoodNutrients(
        kcalPer100g: 150,
        proteinPer100g: 20,
        carbPer100g: 10,
        fatPer100g: 4,
        defaultServingGrams: 0,
      ),
      servingGrams: 0,
      servingLabel: '',
    );

    await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: longItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 100,
        initialUnit: AmountUnit.g,
      ),
    );

    final titleFinder = find.descendant(of: find.byType(AppBar), matching: find.text(longName));
    expect(titleFinder, findsOneWidget);
    final titleText = t.widget<Text>(titleFinder);
    expect(titleText.maxLines, 2);
    expect(titleText.overflow, TextOverflow.ellipsis);
    expect(t.takeException(), isNull);
  });

  testWidgets('kcal clamps text scale to 1.3 and does not overflow', (t) async {
    await _pumpAmount(
      t,
      textScaler: const TextScaler.linear(2.0),
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 1,
        initialUnit: AmountUnit.serving,
      ),
    );

    final kcalElement = t.element(find.byKey(const Key('amount-kcal')));
    expect(MediaQuery.textScalerOf(kcalElement).scale(10), closeTo(13.0, 0.01));
    expect(t.takeException(), isNull);
  });

  testWidgets('no calorie text below 12pt', (t) async {
    await _pumpAmount(
      t,
      args: FoodAmountArgs.add(
        item: _chickenItem,
        meal: Meal.lunch,
        date: '2026-11-28',
        loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
        initialAmount: 1,
        initialUnit: AmountUnit.serving,
      ),
    );

    void checkSpan(InlineSpan span) {
      final size = span.style?.fontSize;
      if (size != null) {
        expect(size, greaterThanOrEqualTo(12), reason: 'Span "${span.toPlainText()}" < 12pt');
      }
      if (span is TextSpan && span.children != null) {
        for (final child in span.children!) {
          checkSpan(child);
        }
      }
    }

    final richTexts = t.widgetList<RichText>(find.byType(RichText)).toList();
    expect(richTexts, isNotEmpty);
    for (final rich in richTexts) {
      checkSpan(rich.text);
    }
  });
}
