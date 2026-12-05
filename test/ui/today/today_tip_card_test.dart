import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/goal_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/tip_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/app/active_workout_controller.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:missionfit/domain/today_tip.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/today/today_screen.dart';
import 'package:missionfit/ui/today/today_tip_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-12-05';

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

class _StartCall {
  _StartCall(this.plan, this.templateId, this.name);
  final List<PlannedExercise> plan;
  final String? templateId;
  final String name;
}

class _FakeWorkoutRepo extends Fake implements WorkoutRepository {
  _FakeWorkoutRepo();
  ActiveWorkout? active;
  final starts = <_StartCall>[];

  @override
  Future<ActiveWorkout?> loadActive(String userId) async => active;

  @override
  Future<ActiveWorkout> start({
    required String userId,
    required List<PlannedExercise> plan,
    String? templateId,
    String name = 'Antrenman',
    required String timeZone,
    required WeekStartsOn weekStartsOn,
  }) async {
    starts.add(_StartCall(plan, templateId, name));
    return active = ActiveWorkout(
      sessionId: 's-new',
      startedAt: DateTime.utc(2026, 12, 5, 10),
      plan: plan,
      sets: const [],
      currentExerciseId: plan.isEmpty ? null : plan.first.exerciseId,
    );
  }
}

class _FakeWorkoutQueries extends Fake implements WorkoutQueries {
  _FakeWorkoutQueries({
    this.idsBySlug = const {},
    this.exercises = const {},
    this.lastSetsByExercise = const {},
  });

  final Map<String, String> idsBySlug;
  final Map<String, ExerciseOption> exercises;
  final Map<String, List<LoggedSet>> lastSetsByExercise;

  @override
  Future<Map<String, String>> exerciseIdsBySlugs(Iterable<String> slugs) async => {
    for (final s in slugs)
      if (idsBySlug[s] != null) s: idsBySlug[s]!,
  };

  @override
  Future<Map<String, ExerciseOption>> exercisesByIds(Iterable<String> ids) async => {
    for (final id in ids)
      if (exercises[id] != null) id: exercises[id]!,
  };

  @override
  Future<List<LoggedSet>> lastSessionSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async => lastSetsByExercise[exerciseId] ?? const [];

  @override
  Stream<WeeklyWorkouts> watchWeeklyWorkouts(String userId, WeekWindow window) =>
      Stream.value(WeeklyWorkouts.empty);

  @override
  Future<LastWorkoutSummary?> lastWorkout(String userId) async => null;
}

class _FakeFoodQueries extends Fake implements FoodQueries {
  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) => Stream.value(const []);

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) =>
      Stream.value(const {});

  @override
  Future<List<LoggedFood>> mealOn(String userId, LocalDate date, Meal meal) async => const [];

  @override
  Future<List<RecentFood>> recents(String userId, {int days = 30, int limit = 20}) async =>
      const [];

  @override
  Future<List<RecentFood>> favorites(String userId) async => const [];
}

class _FakeTaskQueries extends Fake implements TaskQueries {
  @override
  Stream<List<TaskItem>> watchTasks(String userId) => Stream.value(const []);

  @override
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) =>
      Stream.value(const []);
}

Profile _profile({List<String> goalMoves = const [], int? proteinTargetG = 140}) => Profile(
  userId: 'u1',
  displayName: 'Alperen',
  calorieTarget: 2200,
  calorieTargetIsManual: true,
  weightKg: 75,
  goal: Goal.maintain,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  goalMoves: goalMoves,
  proteinTargetG: proteinTargetG,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<(ProviderContainer, GoRouter?, _FakeWorkoutRepo, List<Meal>)> _pumpCard(
  WidgetTester tester, {
  required TodayTip? tip,
  Map<String, String> idsBySlug = const {},
  Map<String, ExerciseOption> exercises = const {},
  Map<String, List<LoggedSet>> lastSetsByExercise = const {},
  bool withRouter = false,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  Size size = const Size(480, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final repo = _FakeWorkoutRepo();
  final queries = _FakeWorkoutQueries(
    idsBySlug: idsBySlug,
    exercises: exercises,
    lastSetsByExercise: lastSetsByExercise,
  );
  final addedMeals = <Meal>[];

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      sharedPreferencesProvider.overrideWithValue(sp),
      profileProvider.overrideWith((ref) => Stream.value(_profile())),
      todayProvider.overrideWith(
        () => _FixedToday(const Today(date: _todayDate, minutes: 10 * 60)),
      ),
      workoutRepositoryProvider.overrideWithValue(repo),
      workoutQueriesProvider.overrideWithValue(queries),
      todayTipProvider.overrideWithValue(tip),
    ],
  );
  addTearDown(container.dispose);
  // Uygulamada bu sağlayıcıları başka ekranlar zaten dinler; Riverpod 3 dinleyicisiz olanı duraklatır.
  container.listen(profileProvider, (_, _) {});
  container.listen(activeWorkoutControllerProvider, (_, _) {});

  final theme = buildThemeData(
    MfTheme.build(
      family,
      brightness,
      family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
    ),
  );

  final card = TodayTipCard(onAddMeal: addedMeals.add);
  GoRouter? router;
  if (withRouter) {
    router = GoRouter(
      initialLocation: '/bugun',
      routes: [
        GoRoute(
          path: '/bugun',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: card),
          ),
        ),
        GoRoute(
          path: '/antrenman',
          builder: (_, _) => const Scaffold(body: Text('Antrenman')),
        ),
        GoRoute(
          path: '/antrenman/odak',
          builder: (_, _) => const Scaffold(body: Text('Odak')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
  } else {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: card),
          ),
        ),
      ),
    );
  }
  await tester.pumpAndSettle();
  return (container, router, repo, addedMeals);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('tip card hidden when null', (t) async {
    await _pumpCard(t, tip: null);

    expect(find.byKey(const Key('today-tip-card')), findsNothing);
    expect(find.text('Bugün için'), findsNothing);
    expect(find.text('BUGÜN İÇİN'), findsNothing);
  });

  testWidgets('card shows title and body', (t) async {
    await _pumpCard(
      t,
      tip: const TodayTip(
        title: 'Omuz günü',
        body: '4 gündür omuz çalışmadın.',
        actionLabel: 'Antrenmana başla',
        action: TipStartWorkout(['pike-push-up']),
      ),
    );

    expect(find.byKey(const Key('today-tip-card')), findsOneWidget);
    expect(find.text('Bugün için'), findsOneWidget);
    expect(find.text('Omuz günü'), findsOneWidget);
    expect(find.text('4 gündür omuz çalışmadın.'), findsOneWidget);
    expect(find.text('Antrenmana başla'), findsOneWidget);

    // Mono temasında etiket Türkçe büyük harf olur.
    await _pumpCard(
      t,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
      tip: const TodayTip(
        title: 'Omuz günü',
        body: '4 gündür omuz çalışmadın.',
        actionLabel: 'Antrenmana başla',
        action: TipStartWorkout(['pike-push-up']),
      ),
    );
    expect(find.text('BUGÜN İÇİN'), findsOneWidget);
  });

  testWidgets('start workout builds plan from slugs', (t) async {
    final (_, router, repo, _) = await _pumpCard(
      t,
      withRouter: true,
      tip: const TodayTip(
        title: 'Omuz günü',
        body: '4 gündür omuz çalışmadın.',
        actionLabel: 'Antrenmana başla',
        action: TipStartWorkout(['pike-push-up', 'dips', 'missing-slug']),
      ),
      // Sıra karışık döner; kart slug sırasını korumalı.
      idsBySlug: const {'dips': 'id-dips', 'pike-push-up': 'id-pike'},
      exercises: const {
        'id-pike': ExerciseOption(
          id: 'id-pike',
          nameTr: 'Pike şınav',
          tracking: 'reps',
          equipment: 'bodyweight',
        ),
        'id-dips': ExerciseOption(
          id: 'id-dips',
          nameTr: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
        ),
      },
      lastSetsByExercise: {
        'id-pike': [
          for (var i = 1; i <= 4; i++)
            LoggedSet(
              id: 's$i',
              exerciseId: 'id-pike',
              exerciseOrder: 0,
              setIndex: i,
              reps: 10,
              completedAt: DateTime.utc(2026, 12, 1),
            ),
        ],
      },
    );

    await t.tap(find.text('Antrenmana başla'));
    await t.pumpAndSettle();

    expect(repo.starts, hasLength(1));
    expect(repo.starts.single.name, 'Omuz günü');
    expect(repo.starts.single.plan.map((e) => e.exerciseId).toList(), ['id-pike', 'id-dips']);
    expect(repo.starts.single.plan[0].targetSets, 4);
    expect(repo.starts.single.plan[1].targetSets, 3);
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/antrenman/odak');
  });

  testWidgets('add food opens sheet for meal', (t) async {
    // 1) Kart kendi geri çağırmasına ilgili öğünü geçirir.
    final (_, _, _, addedMeals) = await _pumpCard(
      t,
      tip: const TodayTip(
        title: 'Protein: 48 g kaldı',
        body: 'Bugünkü hedefin 140 g. Protein ağırlıklı bir öğün açığı kapatır.',
        actionLabel: 'Yemek ekle',
        action: TipAddFood(Meal.dinner),
      ),
    );
    await t.tap(find.text('Yemek ekle'));
    await t.pumpAndSettle();
    expect(addedMeals, [Meal.dinner]);

    // 2) TodayScreen içinde basılınca yemek ekleme penceresi o öğünle açılır.
    t.view.physicalSize = const Size(480, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        signedInUserIdProvider.overrideWithValue('u1'),
        sharedPreferencesProvider.overrideWithValue(sp),
        profileProvider.overrideWith((ref) => Stream.value(_profile())),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 19, 0)),
        todayProvider.overrideWith(
          () => _FixedToday(const Today(date: _todayDate, minutes: 19 * 60)),
        ),
        foodQueriesProvider.overrideWithValue(_FakeFoodQueries()),
        taskQueriesProvider.overrideWithValue(_FakeTaskQueries()),
        workoutQueriesProvider.overrideWithValue(_FakeWorkoutQueries()),
        workoutRepositoryProvider.overrideWithValue(_FakeWorkoutRepo()),
        weightEntriesProvider.overrideWith((ref) => Stream.value(const [])),
        burnedKcalProvider.overrideWith((ref, date) => 0.0),
        goalExerciseNamesProvider.overrideWith((ref) => Stream.value(const {})),
        goalProgressProvider.overrideWith((ref, key) => null),
        autoTaskSyncProvider.overrideWith((ref) {}),
        taskRemindersSyncProvider.overrideWith((ref) {}),
        todayTipProvider.overrideWithValue(
          const TodayTip(
            title: 'Protein: 48 g kaldı',
            body: 'Bugünkü hedefin 140 g.',
            actionLabel: 'Yemek ekle',
            action: TipAddFood(Meal.dinner),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final theme = buildThemeData(
      MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp(theme: theme, home: const TodayScreen()),
      ),
    );
    await t.pumpAndSettle();

    // Kart kalori bloğunun altında, antrenman satırının üstünde olmalı.
    final calorieY = t.getBottomLeft(find.byKey(const Key('today-calorie-card'))).dy;
    final tipTopY = t.getTopLeft(find.byKey(const Key('today-tip-card'))).dy;
    final tipBottomY = t.getBottomLeft(find.byKey(const Key('today-tip-card'))).dy;
    final workoutY = t.getTopLeft(find.byKey(const Key('today-workout'))).dy;
    expect(tipTopY - calorieY, 12);
    expect(workoutY - tipBottomY, 14);

    await t.tap(find.text('Yemek ekle'));
    await t.pumpAndSettle();
    expect(find.text('Akşama ekle'), findsOneWidget);
  });

  testWidgets('open training navigates to /antrenman', (t) async {
    final (_, router, _, _) = await _pumpCard(
      t,
      withRouter: true,
      tip: const TodayTip(
        title: 'İlk antrenmanını başlat',
        body: 'Hazır bir programla başlayabilirsin.',
        actionLabel: 'Antrenmana git',
        action: TipOpenTraining(),
      ),
    );

    await t.tap(find.text('Antrenmana git'));
    await t.pumpAndSettle();
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/antrenman');
  });

  testWidgets('start workout falls back to /antrenman when no ids found', (t) async {
    final (_, router, repo, _) = await _pumpCard(
      t,
      withRouter: true,
      tip: const TodayTip(
        title: 'Dinlenme günü',
        body: 'Bugün esneme yap.',
        actionLabel: 'Esneme yap',
        action: TipStartWorkout(['mobility-flow']),
      ),
      idsBySlug: const {},
    );

    await t.tap(find.text('Esneme yap'));
    await t.pumpAndSettle();
    expect(repo.starts, isEmpty);
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/antrenman');
  });

  testWidgets('tip without action hides button', (t) async {
    await _pumpCard(
      t,
      tip: const TodayTip(
        title: 'Bugünkü iş tamam',
        body: 'Toparlanma da antrenmanın parçası.',
        action: TipNone(),
      ),
    );

    expect(find.text('Bugünkü iş tamam'), findsOneWidget);
    expect(find.text('Toparlanma da antrenmanın parçası.'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('semantics groups title and body with separate button', (t) async {
    await _pumpCard(
      t,
      tip: const TodayTip(
        title: 'Omuz günü',
        body: '4 gündür omuz çalışmadın.',
        actionLabel: 'Antrenmana başla',
        action: TipStartWorkout(['pike-push-up']),
      ),
    );

    expect(find.bySemanticsLabel('Omuz günü. 4 gündür omuz çalışmadın.'), findsOneWidget);
    expect(find.bySemanticsLabel('Antrenmana başla'), findsOneWidget);
  });

  test('todayTipProvider computes tip when loaded and null while loading', () async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final sessionsCompleter = Completer<List<GoalSession>>();

    final loadingContainer = ProviderContainer(
      overrides: [
        signedInUserIdProvider.overrideWithValue('u1'),
        sharedPreferencesProvider.overrideWithValue(sp),
        profileProvider.overrideWith((ref) => Stream.value(_profile(goalMoves: ['handstand']))),
        todayProvider.overrideWith(
          () => _FixedToday(const Today(date: _todayDate, minutes: 10 * 60)),
        ),
        workoutRepositoryProvider.overrideWithValue(_FakeWorkoutRepo()),
        goalSessionsProvider.overrideWith((ref) => sessionsCompleter.future),
        lastWorkoutProvider.overrideWith(
          (ref) async => const LastWorkoutSummary(
            sessionId: 's1',
            date: '2026-12-01',
            name: 'İtiş',
            minutes: 40,
            records: 0,
          ),
        ),
        dayFoodsProvider(_todayDate).overrideWith((ref) => Stream.value(const [])),
        tipCatalogNamesProvider.overrideWith(
          (ref) => Stream.value(const {'pike-push-up': 'Pike şınav', 'dips': 'Dips'}),
        ),
      ],
    );
    addTearDown(loadingContainer.dispose);

    final sub = loadingContainer.listen(todayTipProvider, (_, _) {});
    addTearDown(sub.close);

    // Veri yüklenmeden önce null.
    expect(sub.read(), isNull);

    sessionsCompleter.complete(const []);
    await pumpEventQueue();

    final tip = sub.read();
    expect(tip, isNotNull);
    expect(tip!.title, 'Omuz günü');
    expect(tip.action, const TipStartWorkout(['pike-push-up', 'dips']));
  });

  testWidgets('no overflow and tap targets at textScale 1.3 on 360 dp', (t) async {
    const tip = TodayTip(
      title: 'Omuz günü',
      body:
          '4 gündür omuz çalışmadın. Handstand hedefin için Pike şınav ve Dips '
          'seni en hızlı ilerletir.',
      actionLabel: 'Antrenmana başla',
      action: TipStartWorkout(['pike-push-up', 'dips']),
    );
    await _pumpCard(t, size: const Size(360, 740), textScale: 1.0, tip: tip);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pumpCard(t, size: const Size(360, 740), textScale: 1.3, tip: tip);
    expect(t.takeException(), isNull);
  });
}
