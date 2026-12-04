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
        home: FoodAmountScreen(args: args),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (queries: queries, repo: repo);
}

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
}
