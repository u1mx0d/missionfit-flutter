import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/food_categories.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/calories/calories_screen.dart';
import 'package:missionfit/ui/calories/manual_food_screen.dart';
import 'package:missionfit/ui/calories/food_amount_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-11-28';
const _yesterdayDate = '2026-11-27';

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

const _oatsItem = FoodItem(
  foodId: 'f-oats',
  name: 'Yulaf',
  per100: FoodNutrients(
    kcalPer100g: 389,
    proteinPer100g: 17,
    carbPer100g: 66,
    fatPer100g: 7,
    defaultServingGrams: 0,
  ),
  servingGrams: 0,
  servingLabel: '',
);

class _FakeFoodStore {
  _FakeFoodStore({
    List<LoggedFood> entries = const [],
    List<RecentFood> recents = const [],
    List<RecentFood> favorites = const [],
    List<FoodItem> catalog = const [],
    Map<String, String> categories = const {},
    this.onSearch,
  }) : entries = List.of(entries),
       recents = List.of(recents),
       favorites = List.of(favorites),
       catalog = List.of(catalog),
       categories = Map.of(categories);

  final List<LoggedFood> entries;
  final List<RecentFood> recents;
  final List<RecentFood> favorites;
  final List<FoodItem> catalog;
  final Map<String, String> categories;
  final List<FoodItem> customs = [];
  final Future<List<FoodItem>> Function(String query)? onSearch;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() => _changes.close();
}

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries(this.store);
  final _FakeFoodStore store;

  List<LoggedFood> _dayEntries(LocalDate date) => [
    for (final e in store.entries)
      if (e.date == date) e,
  ]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));

  Map<LocalDate, double> _kcalMap(LocalDate from, LocalDate to) {
    final map = <LocalDate, double>{};
    for (final d in daysBetween(from, to)) {
      final sum = store.entries.where((e) => e.date == d).fold<double>(0, (s, e) => s + e.kcal);
      if (sum > 0) map[d] = sum;
    }
    return map;
  }

  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) async* {
    yield _dayEntries(date);
    await for (final _ in store._changes.stream) {
      yield _dayEntries(date);
    }
  }

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(
    String userId,
    LocalDate from,
    LocalDate to,
  ) async* {
    yield _kcalMap(from, to);
    await for (final _ in store._changes.stream) {
      yield _kcalMap(from, to);
    }
  }

  @override
  Future<List<LoggedFood>> mealOn(String userId, LocalDate date, Meal meal) async => [
    for (final e in _dayEntries(date))
      if (e.meal == meal) e,
  ];

  @override
  Future<List<RecentFood>> recents(String userId, {int days = 30, int limit = 15}) async =>
      store.recents.take(limit).toList();

  @override
  Future<List<RecentFood>> favorites(String userId) async => List.of(store.favorites);

  @override
  Future<List<FoodItem>> search(String userId, String query, {int limit = 30}) async {
    if (store.onSearch != null) {
      return store.onSearch!(query);
    }
    return [
      ...store.customs,
      ...store.catalog,
    ].where((f) => f.name.toLowerCase().contains(query.trim().toLowerCase())).take(limit).toList();
  }

  @override
  Future<List<FoodItem>> byCategory(String userId, String category) async => [
    for (final c in store.customs)
      if ((store.categories[c.customFoodId] ?? 'other') == category) c,
    for (final f in store.catalog)
      if ((store.categories[f.foodId] ?? 'other') == category) f,
  ];
}

class _FakeFoodRepository extends Fake implements FoodRepository {
  _FakeFoodRepository(this.store);
  final _FakeFoodStore store;
  int _ids = 0;

  final List<LoggedFood> addCalls = [];
  final List<LoggedFood> updateCalls = [];
  final List<String> deleteCalls = [];
  final List<LoggedFood> restoreCalls = [];
  final List<({LocalDate from, LocalDate to, Meal meal})> copyCalls = [];
  final List<String> saveCustomCalls = [];
  final List<({FoodItem item, bool favorite})> setFavoriteCalls = [];
  final Set<String> throwOnDeleteIds = {};

  @override
  Future<LoggedFood> add({
    required LocalDate date,
    required Meal meal,
    required DateTime loggedAt,
    FoodItem? item,
    required String name,
    required double amount,
    required AmountUnit unit,
    required double grams,
    required double kcal,
    required double protein,
    required double carb,
    required double fat,
    bool manualKcal = false,
  }) async {
    final entry = LoggedFood(
      id: 'added-${++_ids}',
      date: date,
      meal: meal,
      name: name,
      foodId: item?.foodId,
      customFoodId: item?.customFoodId,
      amount: amount,
      unit: unit,
      grams: grams,
      kcal: kcal,
      protein: protein,
      carb: carb,
      fat: fat,
      manualKcal: manualKcal,
      loggedAt: loggedAt,
    );
    store.entries.add(entry);
    addCalls.add(entry);
    store.notify();
    return entry;
  }

  @override
  Future<void> update(LoggedFood e) async {
    final i = store.entries.indexWhere((x) => x.id == e.id);
    if (i >= 0) store.entries[i] = e;
    updateCalls.add(e);
    store.notify();
  }

  @override
  Future<void> delete(String id) async {
    if (throwOnDeleteIds.contains(id)) throw StateError('Zaten silinmiş: $id');
    store.entries.removeWhere((x) => x.id == id);
    deleteCalls.add(id);
    store.notify();
  }

  @override
  Future<void> restore(LoggedFood e) async {
    store.entries.add(e);
    restoreCalls.add(e);
    store.notify();
  }

  @override
  Future<List<LoggedFood>> copyMeal({
    required LocalDate from,
    required LocalDate to,
    required Meal meal,
    required DateTime at,
  }) async {
    copyCalls.add((from: from, to: to, meal: meal));
    final source = [
      for (final e in store.entries)
        if (e.date == from && e.meal == meal) e,
    ];
    final copied = <LoggedFood>[];
    for (final e in source) {
      final entry = LoggedFood(
        id: 'copied-${++_ids}',
        date: to,
        meal: meal,
        name: e.name,
        foodId: e.foodId,
        customFoodId: e.customFoodId,
        amount: e.amount,
        unit: e.unit,
        grams: e.grams,
        kcal: e.kcal,
        protein: e.protein,
        carb: e.carb,
        fat: e.fat,
        manualKcal: e.manualKcal,
        loggedAt: at,
      );
      store.entries.add(entry);
      copied.add(entry);
    }
    store.notify();
    return copied;
  }

  @override
  Future<FoodItem?> saveCustom({
    required String name,
    required double grams,
    required double kcal,
    double protein = 0,
    double carb = 0,
    double fat = 0,
  }) async {
    final factor = 100 / grams;
    if (kcal * factor > 950 ||
        protein * factor > 100 ||
        carb * factor > 100 ||
        fat * factor > 100) {
      return null;
    }
    saveCustomCalls.add(name);
    final item = FoodItem(
      customFoodId: 'custom-${++_ids}',
      name: name,
      per100: FoodNutrients(
        kcalPer100g: kcal * factor,
        proteinPer100g: protein * factor,
        carbPer100g: carb * factor,
        fatPer100g: fat * factor,
        defaultServingGrams: grams,
      ),
      servingGrams: grams,
      servingLabel: '${grams.toInt()} g',
    );
    store.customs.add(item);
    return item;
  }

  @override
  Future<void> setFavorite(FoodItem item, {required bool favorite}) async {
    setFavoriteCalls.add((item: item, favorite: favorite));
    final key = item.foodId ?? (item.customFoodId != null ? 'c:${item.customFoodId}' : null);
    if (key == null) return;
    if (favorite) {
      final exists = store.favorites.any(
        (r) =>
            (r.item?.foodId ??
                (r.item?.customFoodId != null ? 'c:${r.item!.customFoodId}' : null)) ==
            key,
      );
      if (!exists) {
        final portion = defaultPortion(item);
        final calc = foodEntryCalc(item.per100, portion.amount, portion.unit);
        final kcal = calc is FoodCalcOk ? calc.values.kcal : item.per100.kcalPer100g;
        store.favorites.add(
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
      store.favorites.removeWhere(
        (r) =>
            (r.item?.foodId ??
                (r.item?.customFoodId != null ? 'c:${r.item!.customFoodId}' : null)) ==
            key,
      );
    }
  }
}

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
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

Future<({_FakeFoodStore store, _FakeFoodRepository repo})> _pump(
  WidgetTester tester, {
  List<LoggedFood> entries = const [],
  List<RecentFood> recents = const [],
  List<RecentFood> favorites = const [],
  List<FoodItem> catalog = const [_chickenItem],
  Map<String, String> categories = const {},
  Future<List<FoodItem>> Function(String query)? onSearch,
  Today today = const Today(date: _todayDate, minutes: 13 * 60 + 30),
  bool useRouter = false,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final store = _FakeFoodStore(
    entries: entries,
    recents: recents,
    favorites: favorites,
    catalog: catalog,
    categories: categories,
    onSearch: onSearch,
  );
  addTearDown(store.dispose);
  final queries = _FakeFoodQueries(store);
  final repo = _FakeFoodRepository(store);

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(_profile())),
      todayProvider.overrideWith(() => _FixedToday(today)),
      foodQueriesProvider.overrideWithValue(queries),
      foodRepositoryProvider.overrideWithValue(repo),
      burnedKcalProvider.overrideWith((ref, _) => 0.0),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: useRouter
          ? MaterialApp.router(
              theme: buildThemeData(
                MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi),
              ),
              // Uygulamadaki gibi: sekme dalı (StatefulShellRoute) + /kalori alt rotaları.
              routerConfig: GoRouter(
                initialLocation: '/kalori',
                routes: [
                  StatefulShellRoute.indexedStack(
                    // Uygulamadaki kabuk gibi: yüzen alt bar sayfaların üstünde çizilir.
                    builder: (_, _, shell) => Stack(
                      children: [
                        shell,
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 100,
                          child: ColoredBox(key: Key('fake-pill-bar'), color: Colors.black),
                        ),
                      ],
                    ),
                    branches: [
                      StatefulShellBranch(
                        routes: [
                          GoRoute(
                            path: '/kalori',
                            builder: (_, _) => const CaloriesScreen(),
                            routes: [
                              GoRoute(
                                path: 'miktar',
                                builder: (_, s) =>
                                    FoodAmountScreen(args: s.extra! as FoodAmountArgs),
                              ),
                              GoRoute(
                                path: 'elle',
                                builder: (_, s) =>
                                    ManualFoodScreen(args: s.extra as ManualFoodArgs?),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            )
          : MaterialApp(
              theme: buildThemeData(
                MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi),
              ),
              home: const CaloriesScreen(),
            ),
    ),
  );
  await tester.pumpAndSettle();
  return (store: store, repo: repo);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('son yemek + ile tek dokunuşta eklenir', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü'), findsOneWidget);
    expect(find.text('200 g · 330 kcal'), findsOneWidget);

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();

    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.name, 'Tavuk göğsü');
    expect(env.repo.addCalls.single.grams, 200);
    expect(env.repo.addCalls.single.kcal, 330);
    expect(find.byKey(const Key('sheet-done')), findsOneWidget);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü 200 g'), findsOneWidget);
    expect(find.text('Öğleye 1 yemek eklendi.'), findsOneWidget);
  });

  testWidgets('tekrarla düğmesi yalnız dünde öğün varken görünür ve kopyalar', (t) async {
    final env = await _pump(
      t,
      entries: [
        LoggedFood(
          id: 'y-breakfast',
          date: _yesterdayDate,
          meal: Meal.breakfast,
          name: 'Yulaf',
          amount: 80,
          unit: AmountUnit.g,
          grams: 80,
          kcal: 300,
          protein: 10,
          carb: 54,
          fat: 5,
          loggedAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    // Dünde Öğle öğünü yok -> tekrarla düğmesi görünmemeli.
    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('repeat-yesterday-meal')), findsNothing);

    Navigator.of(t.element(find.byKey(const Key('food-search-field')))).pop();
    await t.pumpAndSettle();

    // Düne Öğle öğünü ekle -> artık görünmeli ve kopyalamalı.
    env.store.entries.addAll([
      LoggedFood(
        id: 'y-lunch-1',
        date: _yesterdayDate,
        meal: Meal.lunch,
        name: 'Tavuk göğsü',
        foodId: _chickenItem.foodId,
        amount: 200,
        unit: AmountUnit.g,
        grams: 200,
        kcal: 330,
        protein: 62,
        carb: 0,
        fat: 7.2,
        loggedAt: DateTime.utc(2026, 11, 27, 13, 0),
      ),
      LoggedFood(
        id: 'y-lunch-2',
        date: _yesterdayDate,
        meal: Meal.lunch,
        name: 'Pilav',
        amount: 150,
        unit: AmountUnit.g,
        grams: 150,
        kcal: 500,
        protein: 10,
        carb: 100,
        fat: 5,
        loggedAt: DateTime.utc(2026, 11, 27, 13, 5),
      ),
    ]);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('repeat-yesterday-meal')), findsOneWidget);
    expect(find.text('Tavuk göğsü 200 g · Pilav 150 g'), findsOneWidget);
    expect(find.text('830'), findsOneWidget);

    await t.tap(find.byKey(const Key('repeat-yesterday-meal')));
    await t.pumpAndSettle();

    expect(env.repo.copyCalls, hasLength(1));
    expect(env.repo.copyCalls.single.from, _yesterdayDate);
    expect(env.repo.copyCalls.single.to, _todayDate);
    expect(env.repo.copyCalls.single.meal, Meal.lunch);
    expect(find.text('✓ Eklendi'), findsOneWidget);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü 200 g'), findsOneWidget);
    expect(find.text('Pilav 150 g'), findsOneWidget);
  });

  testWidgets('miktar + ile 210 g ve kcal güncellenir', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-food-0')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-amount-value')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('food-amount-value'))).data, '200');
    expect(find.text('Öğleye ekle · 330 kcal'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('miktarı artır'));
    await t.pumpAndSettle();

    expect(t.widget<Text>(find.byKey(const Key('food-amount-value'))).data, '210');
    // 210 g * 165 / 100 = 346.5 -> formatInt(346.5) = 347
    expect(find.text('Öğleye ekle · 347 kcal'), findsOneWidget);

    await t.tap(find.byKey(const Key('save-food-button')));
    await t.pumpAndSettle();

    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.grams, 210);
    expect(find.byKey(const Key('sheet-done')), findsOneWidget);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü 210 g'), findsOneWidget);
  });

  testWidgets('elle girişte gram boşken kaydet düğmesi pasiftir', (t) async {
    await _pump(t);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('manual-food-link')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('manual-name')), 'Evde makarna');
    await t.enterText(find.byKey(const Key('manual-kcal')), '650');
    await t.pumpAndSettle();

    final buttonFinder = find.descendant(
      of: find.byKey(const Key('manual-save-button')),
      matching: find.byType(FilledButton),
    );
    expect(t.widget<FilledButton>(buttonFinder).onPressed, isNull);

    await t.enterText(find.byKey(const Key('manual-grams')), '350');
    await t.pumpAndSettle();

    expect(t.widget<FilledButton>(buttonFinder).onPressed, isNotNull);
    expect(find.text('Öğleye ekle · 650 kcal'), findsOneWidget);
  });

  testWidgets('10 g / 200 kcal sınır aşımında kayıtlı yemekler anahtarı kapalıdır', (t) async {
    final env = await _pump(t);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('manual-food-link')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('manual-name')), 'Şekerleme');
    await t.enterText(find.byKey(const Key('manual-grams')), '10');
    await t.enterText(find.byKey(const Key('manual-kcal')), '200');
    await t.pumpAndSettle();

    final sw = t.widget<Switch>(find.byKey(const Key('save-custom-switch')));
    expect(sw.value, isFalse);
    expect(sw.onChanged, isNull);
    expect(find.byKey(const Key('custom-limit-reason')), findsOneWidget);

    await t.tap(find.byKey(const Key('manual-save-button')));
    await t.pumpAndSettle();

    expect(env.repo.saveCustomCalls, isEmpty);
    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.name, 'Şekerleme');
    expect(env.repo.addCalls.single.grams, 10);
    expect(env.repo.addCalls.single.kcal, 200);
    expect(find.byKey(const Key('sheet-done')), findsOneWidget);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Şekerleme 10 g'), findsOneWidget);
  });

  testWidgets('sil → ana ekranda Geri al kaydı geri getirir', (t) async {
    final existing = LoggedFood(
      id: 'e1',
      date: _todayDate,
      meal: Meal.breakfast,
      name: 'Yulaf',
      amount: 80,
      unit: AmountUnit.g,
      grams: 80,
      kcal: 300,
      protein: 10,
      carb: 54,
      fat: 5,
      loggedAt: DateTime.utc(2026, 11, 28, 8, 10),
    );
    final env = await _pump(t, entries: [existing]);

    expect(find.text('Yulaf 80 g'), findsOneWidget);

    await t.tap(find.byKey(const Key('food-entry-e1')));
    await t.pumpAndSettle();

    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.text('Sil'), findsOneWidget);

    await t.tap(find.byKey(const Key('delete-food-button')));
    await t.pumpAndSettle();

    expect(env.repo.deleteCalls, ['e1']);
    expect(find.text('Yulaf 80 g'), findsNothing);
    expect(find.text('Geri al'), findsOneWidget);

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();

    expect(env.repo.restoreCalls, [existing]);
    expect(find.text('Yulaf 80 g'), findsOneWidget);
  });

  testWidgets('son yedikler (n) açılır/kapanır ve en çok 5 satır + Tümünü göster sunar', (t) async {
    final recents = [
      for (var i = 1; i <= 7; i++)
        RecentFood(
          item: _chickenItem,
          name: 'Yemek $i',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 165,
          lastAt: DateTime.utc(2026, 11, 28, 12, i),
        ),
    ];
    await _pump(t, recents: recents);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    expect(find.text('Son yediklerin (7)'), findsOneWidget);
    expect(find.byKey(const Key('recent-food-0')), findsOneWidget);
    expect(find.byKey(const Key('recent-food-4')), findsOneWidget);
    expect(find.byKey(const Key('recent-food-5')), findsNothing);
    expect(find.text('Tümünü göster'), findsOneWidget);

    await t.tap(find.byKey(const Key('recents-show-all')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('recent-food-5')), findsOneWidget);
    expect(find.byKey(const Key('recent-food-6')), findsOneWidget);
    expect(find.text('Tümünü göster'), findsNothing);

    await t.tap(find.byKey(const Key('recents-toggle')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('recent-food-0')), findsNothing);

    await t.tap(find.byKey(const Key('recents-toggle')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('recent-food-0')), findsOneWidget);
  });

  testWidgets('category grid shows 16 tiles and other link', (t) async {
    const otherItem = FoodItem(
      foodId: 'f-other',
      name: 'Tahin pekmez',
      per100: FoodNutrients(
        kcalPer100g: 400,
        proteinPer100g: 10,
        carbPer100g: 50,
        fatPer100g: 18,
        defaultServingGrams: 0,
      ),
      servingGrams: 0,
      servingLabel: '',
    );
    await _pump(t, catalog: const [otherItem], categories: const {'f-other': 'other'});

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    final gridFinder = find.byKey(const Key('food-category-grid'));
    expect(gridFinder, findsOneWidget);
    final grid = t.widget<GridView>(gridFinder);
    final delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 4);
    expect(foodCategoryOrder, hasLength(17));
    expect(foodCategoryGridOrder, hasLength(16));
    expect(foodCategoryGridOrder, isNot(contains('other')));

    for (final cat in foodCategoryGridOrder) {
      final cell = find.byKey(Key('food-category-$cat'));
      await t.ensureVisible(cell);
      expect(cell, findsOneWidget);
      expect(
        find.descendant(of: cell, matching: find.text(foodCategoryLabel(cat))),
        findsOneWidget,
      );
      expect(find.descendant(of: cell, matching: find.byType(Icon)), findsOneWidget);
      final size = t.getSize(cell);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }

    final otherLink = find.byKey(const Key('food-category-other'));
    await t.ensureVisible(otherLink);
    await t.pumpAndSettle();
    expect(otherLink, findsOneWidget);
    expect(find.descendant(of: gridFinder, matching: otherLink), findsNothing);
    expect(find.descendant(of: otherLink, matching: find.text('Diğer')), findsOneWidget);

    await t.tap(otherLink);
    await t.pumpAndSettle();

    expect(find.text('Tahin pekmez'), findsOneWidget);
  });

  testWidgets('kategori listesi geri döner, + varsayılan porsiyon ekler, satır miktar açar', (
    t,
  ) async {
    const salmonItem = FoodItem(
      foodId: 'f-salmon',
      name: 'Somon',
      per100: FoodNutrients(
        kcalPer100g: 208,
        proteinPer100g: 20,
        carbPer100g: 0,
        fatPer100g: 13,
        defaultServingGrams: 150,
      ),
      servingGrams: 150,
      servingLabel: '1 porsiyon (150 g)',
    );
    final env = await _pump(
      t,
      catalog: const [_chickenItem, salmonItem],
      categories: const {'f-chicken': 'meat', 'f-salmon': 'fish'},
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('food-category-fish')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-category-grid')), findsNothing);
    expect(find.text('Balık'), findsOneWidget);
    expect(find.text('Somon'), findsOneWidget);
    expect(find.text('Tavuk göğsü'), findsNothing);

    await t.tap(find.byKey(const Key('category-back-button')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-category-grid')), findsOneWidget);

    await t.tap(find.byKey(const Key('food-category-fish')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('category-food-0')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-amount-value')), findsOneWidget);
    expect(find.text('Somon'), findsOneWidget);

    Navigator.of(t.element(find.byKey(const Key('food-amount-value')))).pop();
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('category-add-0')));
    await t.pumpAndSettle();

    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.name, 'Somon');
    expect(env.repo.addCalls.single.amount, 1);
    expect(env.repo.addCalls.single.unit, AmountUnit.serving);
    expect(env.repo.addCalls.single.grams, 150);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Somon 1 porsiyon'), findsOneWidget);
  });

  testWidgets('quick add keeps sheet open and shows counter', (t) async {
    await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('recent-add-0')),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(find.text('Kahvaltı · 1 yemek · 330 kcal'), findsOneWidget);

    await t.tap(find.byKey(const Key('recent-add-1')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsOneWidget);
    expect(find.text('Kahvaltı · 2 yemek · 719 kcal'), findsOneWidget);

    await t.pump(const Duration(milliseconds: 1200));
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('done closes sheet and shows summary snackbar', (t) async {
    await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('recent-add-1')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsNothing);
    expect(find.text('Kahvaltıya 2 yemek eklendi.'), findsOneWidget);
    expect(find.text('Geri al'), findsOneWidget);
  });

  testWidgets('closing by barrier still shows summary snackbar', (t) async {
    await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();

    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsNothing);
    expect(find.text('Kahvaltıya 1 yemek eklendi.'), findsOneWidget);
    expect(find.text('Geri al'), findsOneWidget);
  });

  testWidgets('undo all deletes session entries', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('recent-add-1')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(env.store.entries, hasLength(2));

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();

    expect(env.repo.deleteCalls, ['added-1', 'added-2']);
    expect(env.store.entries, isEmpty);
  });

  testWidgets('undo all ignores already deleted entries', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('recent-add-1')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    // İlk kayıt oturum dışında zaten silinmiş olsun ve delete çağrısı hata atsın.
    env.store.entries.removeWhere((e) => e.id == 'added-1');
    env.repo.throwOnDeleteIds.add('added-1');

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(env.repo.deleteCalls, ['added-2']);
    expect(env.store.entries, isEmpty);
  });

  testWidgets('amount screen opens above sheet and returns to it', (t) async {
    await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-food-0')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-amount-value')), findsOneWidget);

    await t.tap(find.byKey(const Key('save-food-button')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('food-amount-value')), findsNothing);
    expect(find.byKey(const Key('sheet-done')), findsOneWidget);
    expect(find.text('Kahvaltı · 1 yemek · 330 kcal'), findsOneWidget);
  });

  testWidgets('with go_router amount and manual screens return to the open sheet', (t) async {
    await _pump(
      t,
      useRouter: true,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('recent-food-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-amount-value')), findsOneWidget);

    await t.tap(find.byKey(const Key('save-food-button')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-amount-value')), findsNothing);
    expect(find.text('Kahvaltı · 1 yemek · 330 kcal'), findsOneWidget);

    await t.tap(find.byKey(const Key('manual-food-link')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('manual-name')), 'Menemen');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('manual-name')), findsOneWidget);

    // Elle girişten kaydetmeden geri dön: pencere açık kalmalı.
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sheet-done')), findsOneWidget);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();
    expect(find.text('Kahvaltıya 1 yemek eklendi.'), findsOneWidget);
  });

  testWidgets('sheet bottom actions are not covered by the floating nav bar', (t) async {
    await _pump(t, useRouter: true, categories: const {'f-chicken': 'meat'});

    await t.tap(find.byKey(const Key('meal-add-breakfast')).hitTestable());
    await t.pumpAndSettle();

    // "Elle gir" bağlantısı alt barın altında kalmamalı.
    expect(find.byKey(const Key('manual-food-link')).hitTestable(), findsOneWidget);

    // Kategorideki son yemek de dokunulabilir olmalı.
    await t.tap(find.byKey(const Key('food-category-meat')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('category-food-0')).hitTestable(), findsOneWidget);
  });

  testWidgets('manual entry returns to sheet with entry counted', (t) async {
    await _pump(t);

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('manual-food-link')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('manual-name')), 'Menemen');
    await t.enterText(find.byKey(const Key('manual-grams')), '250');
    await t.enterText(find.byKey(const Key('manual-kcal')), '320');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('manual-save-button')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsOneWidget);
    expect(find.text('Kahvaltı · 1 yemek · 320 kcal'), findsOneWidget);
  });

  testWidgets('repeat yesterday marks card added and keeps sheet open', (t) async {
    final env = await _pump(
      t,
      entries: [
        LoggedFood(
          id: 'y-b1',
          date: _yesterdayDate,
          meal: Meal.breakfast,
          name: 'Yulaf',
          amount: 80,
          unit: AmountUnit.g,
          grams: 80,
          kcal: 300,
          protein: 10,
          carb: 54,
          fat: 5,
          loggedAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
        LoggedFood(
          id: 'y-b2',
          date: _yesterdayDate,
          meal: Meal.breakfast,
          name: 'Yumurta',
          amount: 100,
          unit: AmountUnit.g,
          grams: 100,
          kcal: 155,
          protein: 13,
          carb: 1,
          fat: 11,
          loggedAt: DateTime.utc(2026, 11, 27, 8, 5),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('repeat-yesterday-meal')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sheet-done')), findsOneWidget);
    expect(find.text('✓ Eklendi'), findsOneWidget);
    expect(find.text('Kahvaltı · 2 yemek · 455 kcal'), findsOneWidget);
    expect(t.widget<InkWell>(find.byKey(const Key('repeat-yesterday-meal'))).onTap, isNull);

    await t.tap(find.byKey(const Key('repeat-yesterday-meal')));
    await t.pumpAndSettle();
    expect(env.repo.copyCalls, hasLength(1));
  });

  testWidgets('session on past day logs to selected date', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('date-cell-$_yesterdayDate')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('recent-add-0')));
    await t.pumpAndSettle();

    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.date, _yesterdayDate);

    await t.tap(find.byKey(const Key('sheet-done')));
    await t.pumpAndSettle();

    expect(find.text('Kahvaltıya 1 yemek eklendi.'), findsOneWidget);

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();
    expect(env.store.entries, isEmpty);
  });

  testWidgets('empty session shows no snackbar', (t) async {
    await _pump(t);

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('eklendi'), findsNothing);
  });

  testWidgets('search keeps previous results while loading', (t) async {
    final secondCompleter = Completer<List<FoodItem>>();
    await _pump(
      t,
      onSearch: (q) async {
        if (q == 'tav') return [_chickenItem];
        if (q == 'tavu') return secondCompleter.future;
        return const [];
      },
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('food-search-field')), 'tav');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü'), findsOneWidget);
    expect(find.byKey(const Key('search-progress')), findsNothing);

    await t.enterText(find.byKey(const Key('food-search-field')), 'tavu');
    await t.pump(const Duration(milliseconds: 150));
    await t.pump();

    expect(find.text('Tavuk göğsü'), findsOneWidget);
    expect(find.byKey(const Key('search-progress')), findsOneWidget);

    secondCompleter.complete(const []);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('search-progress')), findsNothing);
  });

  testWidgets('stale search result does not replace newer one', (t) async {
    final slowTa = Completer<List<FoodItem>>();
    const staleItem = FoodItem(
      foodId: 'f-tahini',
      name: 'Tahin',
      per100: FoodNutrients(
        kcalPer100g: 595,
        proteinPer100g: 17,
        carbPer100g: 21,
        fatPer100g: 53,
        defaultServingGrams: 0,
      ),
      servingGrams: 0,
      servingLabel: '',
    );
    await _pump(
      t,
      onSearch: (q) async {
        if (q == 'ta') return slowTa.future;
        if (q == 'tav') return [_chickenItem];
        return const [];
      },
    );

    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('food-search-field')), 'ta');
    await t.pump(const Duration(milliseconds: 150));
    await t.pump();

    await t.enterText(find.byKey(const Key('food-search-field')), 'tav');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü'), findsOneWidget);
    expect(find.text('Tahin'), findsNothing);

    slowTa.complete([staleItem]);
    await t.pumpAndSettle();

    expect(find.text('Tavuk göğsü'), findsOneWidget);
    expect(find.text('Tahin'), findsNothing);
  });

  testWidgets('no result offers manual add with name', (t) async {
    await _pump(t, catalog: const [_chickenItem]);

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('food-search-field')), 'levrek ızgara');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();

    expect(find.text('"levrek ızgara" bulunamadı.'), findsOneWidget);
    expect(find.byKey(const Key('search-manual-add')), findsOneWidget);
    expect(find.text('Elle ekle: "levrek ızgara"'), findsOneWidget);

    await t.tap(find.byKey(const Key('search-manual-add')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('manual-name')), findsOneWidget);
    final nameField = t.widget<TextField>(find.byKey(const Key('manual-name')));
    expect(nameField.controller?.text, 'levrek ızgara');
  });

  testWidgets('favorites section lists favorites above recents', (t) async {
    final env = await _pump(
      t,
      favorites: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
      recents: [
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    expect(find.text('Favoriler'), findsOneWidget);
    expect(find.byKey(const Key('favorite-food-0')), findsOneWidget);
    expect(find.text('Tavuk göğsü'), findsOneWidget);

    final favY = t.getTopLeft(find.text('Favoriler')).dy;
    final recentsY = t.getTopLeft(find.byKey(const Key('recents-toggle'))).dy;
    expect(favY, lessThan(recentsY));

    await t.tap(find.byKey(const Key('favorite-add-0')));
    await t.pumpAndSettle();

    expect(env.repo.addCalls, hasLength(1));
    expect(env.repo.addCalls.single.name, 'Tavuk göğsü');
    expect(env.repo.addCalls.single.amount, 200);
    expect(env.repo.addCalls.single.unit, AmountUnit.g);
    expect(env.repo.addCalls.single.grams, 200);
    expect(env.repo.addCalls.single.kcal, 330);
  });

  testWidgets('no favorites section when empty', (t) async {
    await _pump(
      t,
      recents: [
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    expect(find.text('Favoriler'), findsNothing);
    expect(find.byKey(const Key('favorite-food-0')), findsNothing);
  });

  testWidgets('long press toggles favorite', (t) async {
    final env = await _pump(
      t,
      recents: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 200,
          unit: AmountUnit.g,
          kcal: 330,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();

    await t.longPress(find.byKey(const Key('recent-food-0')));
    await t.pumpAndSettle();

    expect(find.text('Favorilere ekle'), findsOneWidget);
    await t.tap(find.text('Favorilere ekle'));
    await t.pumpAndSettle();

    expect(env.repo.setFavoriteCalls, hasLength(1));
    expect(env.repo.setFavoriteCalls.single.item.foodId, _chickenItem.foodId);
    expect(env.repo.setFavoriteCalls.single.favorite, isTrue);
    expect(find.text('Favoriler'), findsOneWidget);

    await t.longPress(find.byKey(const Key('favorite-food-0')));
    await t.pumpAndSettle();

    expect(find.text('Favorilerden çıkar'), findsOneWidget);
    await t.tap(find.text('Favorilerden çıkar'));
    await t.pumpAndSettle();

    expect(env.repo.setFavoriteCalls, hasLength(2));
    expect(env.repo.setFavoriteCalls.last.favorite, isFalse);
    expect(find.text('Favoriler'), findsNothing);
  });

  testWidgets('no calorie text below 12pt', (t) async {
    void checkNoFontBelow12() {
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
    }

    await _pump(
      t,
      entries: [
        LoggedFood(
          id: 'y-lunch',
          date: _yesterdayDate,
          meal: Meal.lunch,
          name: 'Tavuk göğsü',
          foodId: _chickenItem.foodId,
          amount: 150,
          unit: AmountUnit.g,
          grams: 150,
          kcal: 248,
          protein: 46.5,
          carb: 0,
          fat: 5.4,
          loggedAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
      favorites: [
        RecentFood(
          item: _chickenItem,
          name: 'Tavuk göğsü',
          amount: 1,
          unit: AmountUnit.serving,
          kcal: 248,
          lastAt: DateTime.utc(2026, 11, 27, 13, 0),
        ),
      ],
      recents: [
        RecentFood(
          item: _oatsItem,
          name: 'Yulaf',
          amount: 100,
          unit: AmountUnit.g,
          kcal: 389,
          lastAt: DateTime.utc(2026, 11, 27, 8, 0),
        ),
      ],
      catalog: const [_chickenItem, _oatsItem],
      categories: const {'f-chicken': 'meat', 'f-oats': 'grain'},
    );

    await t.tap(find.byKey(const Key('meal-add-lunch')));
    await t.pumpAndSettle();
    checkNoFontBelow12();

    final meatCategory = find.byKey(const Key('food-category-meat'));
    await t.ensureVisible(meatCategory);
    await t.pumpAndSettle();
    await t.tap(meatCategory);
    await t.pumpAndSettle();
    checkNoFontBelow12();

    await t.tap(find.byKey(const Key('category-back-button')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('food-search-field')), 'tav');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    checkNoFontBelow12();
  });
}
