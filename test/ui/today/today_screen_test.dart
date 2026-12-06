import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/goal_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/rank_providers.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/tip_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/calories/calories_screen.dart';
import 'package:missionfit/ui/shell/app_shell.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/today/today_screen.dart';
import 'package:rank_engine/rank_engine.dart' show RankInput, computeRank, rankDay;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-11-28'; // Cumartesi

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries({this.foodsByDate = const {}, this.failFirstWatchDay = false});

  final Map<LocalDate, List<LoggedFood>> foodsByDate;
  bool failFirstWatchDay;

  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) {
    // Test "Tekrar dene"ye basmadan önce bayrağı indirir; birden çok izleyici aynı hatayı görür.
    if (failFirstWatchDay) return Stream.error(Exception('db error'));
    return Stream.value(foodsByDate[date] ?? const []);
  }

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) =>
      Stream.value({
        for (final d in daysBetween(from, to))
          if ((foodsByDate[d] ?? const []).isNotEmpty)
            d: foodsByDate[d]!.fold<double>(0, (s, e) => s + e.kcal),
      });

  @override
  Future<List<LoggedFood>> mealOn(String userId, LocalDate date, Meal meal) async => [
    for (final f in foodsByDate[date] ?? const <LoggedFood>[])
      if (f.meal == meal) f,
  ];

  @override
  Future<List<RecentFood>> recents(String userId, {int days = 30, int limit = 20}) async =>
      const [];

  @override
  Future<List<RecentFood>> favorites(String userId) async => const [];
}

class _FakeTaskQueries extends Fake implements TaskQueries {
  _FakeTaskQueries({this.tasks = const [], this.completions = const [], this.tasksStreamOverride});

  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;
  final Stream<List<TaskItem>> Function()? tasksStreamOverride;

  @override
  Stream<List<TaskItem>> watchTasks(String userId) =>
      tasksStreamOverride?.call() ?? Stream.value(tasks);

  @override
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) => Stream.value([
    for (final c in completions)
      if (c.localDate.compareTo(window.start) >= 0 && c.localDate.compareTo(window.end) <= 0) c,
  ]);
}

class _FakeWorkoutQueries extends Fake implements WorkoutQueries {
  _FakeWorkoutQueries({
    this.weekly = WeeklyWorkouts.empty,
    this.last,
    this.exercises = const {},
    this.weeklyStreamOverride,
  });

  final WeeklyWorkouts weekly;
  final LastWorkoutSummary? last;
  final Map<String, ExerciseOption> exercises;
  final Stream<WeeklyWorkouts> Function()? weeklyStreamOverride;

  @override
  Stream<WeeklyWorkouts> watchWeeklyWorkouts(String userId, WeekWindow window) =>
      weeklyStreamOverride?.call() ?? Stream.value(weekly);

  @override
  Future<LastWorkoutSummary?> lastWorkout(String userId) async => last;

  @override
  Future<Map<String, ExerciseOption>> exercisesByIds(Iterable<String> ids) async => {
    for (final id in ids)
      if (exercises[id] != null) id: exercises[id]!,
  };
}

class _FakeWorkoutRepository extends Fake implements WorkoutRepository {
  _FakeWorkoutRepository(this.active);
  final ActiveWorkout? active;

  @override
  Future<ActiveWorkout?> loadActive(String userId) async => active;
}

class _MutableToday extends TodayNotifier {
  _MutableToday(this._today);
  Today _today;

  @override
  Today build() => _today;

  void setToday(Today next) {
    _today = next;
    state = next;
  }
}

TaskItem _task(
  String id,
  String title, {
  String? time = '09:00',
  RepeatRule repeat = const Daily(),
  LocalDate startDate = '2026-11-01',
  bool isActive = true,
}) => TaskItem(
  def: TaskDef(
    id: id,
    title: title,
    time: time,
    repeatRule: repeat,
    startDate: startDate,
    isActive: isActive,
  ),
);

LoggedFood _entry({
  required String id,
  LocalDate date = _todayDate,
  required Meal meal,
  required String name,
  required double kcal,
  double protein = 20,
  double carb = 30,
  double fat = 10,
}) => LoggedFood(
  id: id,
  date: date,
  meal: meal,
  name: name,
  amount: 100,
  unit: AmountUnit.g,
  grams: 100,
  kcal: kcal,
  protein: protein,
  carb: carb,
  fat: fat,
  loggedAt: DateTime.utc(2026, 11, 28, 12, 0),
);

Profile _profile({
  String? displayName = 'Alperen',
  int? calorieTarget = 2200,
  bool calorieTargetIsManual = true,
  double? weightKg = 70,
  Goal? goal = Goal.lose,
  WeekStartsOn weekStartsOn = WeekStartsOn.monday,
  int? proteinTargetG = 140,
  int? carbTargetG = 220,
  int? fatTargetG = 70,
}) => Profile(
  userId: 'u1',
  displayName: displayName,
  calorieTarget: calorieTarget,
  calorieTargetIsManual: calorieTargetIsManual,
  weightKg: weightKg,
  goal: goal,
  weekStartsOn: weekStartsOn,
  timezone: 'UTC',
  proteinTargetG: proteinTargetG,
  carbTargetG: carbTargetG,
  fatTargetG: fatTargetG,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<(ProviderContainer, GoRouter?, _MutableToday)> _pump(
  WidgetTester tester, {
  Map<LocalDate, List<LoggedFood>>? foodsByDate,
  List<LoggedFood> foods = const [],
  bool failFirstWatchDay = false,
  List<TaskItem> tasks = const [],
  List<TaskCompletion> completions = const [],
  Stream<List<TaskItem>> Function()? tasksStreamOverride,
  double burned = 0.0,
  WeeklyWorkouts weeklyWorkouts = WeeklyWorkouts.empty,
  Stream<WeeklyWorkouts> Function()? weeklyStreamOverride,
  LastWorkoutSummary? lastWorkout,
  ActiveWorkout? activeWorkout,
  Map<String, ExerciseOption> exercises = const {},
  List<WeightEntry> weightEntries = const [],
  DateTime? now,
  Profile? profile,
  Today today = const Today(date: _todayDate, minutes: 10 * 60),
  bool withRouter = false,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool disableAnimations = false,
  bool settle = true,
  // 400 dp'de AppShell'in alt bar hapı taşıyor (bilinen, ertelenmiş); testler 480 dp kullanır.
  Size size = const Size(480, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final queries = _FakeFoodQueries(
    foodsByDate: foodsByDate ?? {_todayDate: foods},
    failFirstWatchDay: failFirstWatchDay,
  );
  final taskQueries = _FakeTaskQueries(
    tasks: tasks,
    completions: completions,
    tasksStreamOverride: tasksStreamOverride,
  );
  final workoutQueries = _FakeWorkoutQueries(
    weekly: weeklyWorkouts,
    last: lastWorkout,
    exercises: exercises,
    weeklyStreamOverride: weeklyStreamOverride,
  );
  final workoutRepo = _FakeWorkoutRepository(activeWorkout);
  final todayNotifier = _MutableToday(today);
  final p = profile ?? _profile();
  final fixedNow = now ?? DateTime.utc(2026, 11, 28, today.minutes ~/ 60, today.minutes % 60);
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      sharedPreferencesProvider.overrideWithValue(sp),
      profileProvider.overrideWith((ref) => Stream.value(p)),
      clockProvider.overrideWithValue(() => fixedNow),
      todayProvider.overrideWith(() => todayNotifier),
      foodQueriesProvider.overrideWithValue(queries),
      taskQueriesProvider.overrideWithValue(taskQueries),
      workoutQueriesProvider.overrideWithValue(workoutQueries),
      workoutRepositoryProvider.overrideWithValue(workoutRepo),
      weightEntriesProvider.overrideWith((ref) => Stream.value(weightEntries)),
      burnedKcalProvider.overrideWith((ref, date) => date == _todayDate ? burned : 0.0),
      goalExerciseNamesProvider.overrideWith((ref) => Stream.value(const {})),
      goalProgressProvider.overrideWith((ref, key) => null),
      rankResultProvider.overrideWith(
        (ref) async => computeRank(RankInput(today: rankDay(today.date))),
      ),
      todayTipProvider.overrideWithValue(null),
      autoTaskSyncProvider.overrideWith((ref) {}),
      taskRemindersSyncProvider.overrideWith((ref) {}),
    ],
  );
  addTearDown(container.dispose);

  final theme = buildThemeData(
    MfTheme.build(
      family,
      brightness,
      family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
    ),
  );

  GoRouter? router;
  if (withRouter) {
    router = GoRouter(
      initialLocation: '/bugun',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => AppShell(navigationShell: shell),
          branches: [
            StatefulShellBranch(
              routes: [GoRoute(path: '/bugun', builder: (_, _) => const TodayScreen())],
            ),
            StatefulShellBranch(
              routes: [GoRoute(path: '/antrenman', builder: (_, _) => const SizedBox())],
            ),
            StatefulShellBranch(
              routes: [GoRoute(path: '/kalori', builder: (_, _) => const CaloriesScreen())],
            ),
            StatefulShellBranch(
              routes: [GoRoute(path: '/gorevler', builder: (_, _) => const SizedBox())],
            ),
            StatefulShellBranch(
              routes: [GoRoute(path: '/profil', builder: (_, _) => const SizedBox())],
            ),
          ],
        ),
        GoRoute(
          path: '/profil/vucut',
          builder: (_, _) => const Scaffold(body: Text('Vücut')),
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
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
        ),
      ),
    );
  } else {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: const TodayScreen(),
        ),
      ),
    );
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return (container, router, todayNotifier);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('ring shows remaining 750', (t) async {
    await _pump(
      t,
      foods: [
        _entry(
          id: '1',
          meal: Meal.breakfast,
          name: 'Yulaf',
          kcal: 520,
          protein: 32,
          carb: 60,
          fat: 14,
        ),
        _entry(id: '2', meal: Meal.lunch, name: 'Tavuk', kcal: 930, protein: 60, carb: 80, fat: 26),
      ],
      burned: 420,
    );

    expect(find.text('Günaydın, Alperen'), findsOneWidget);
    expect(find.text('Hedef 2.200'), findsOneWidget);
    expect(find.text('750'), findsOneWidget);
    expect(find.text('kcal kaldı'), findsOneWidget);

    expect(find.text('Alınan'), findsOneWidget);
    expect(find.text('1.450'), findsOneWidget);
    expect(find.text('Yakılan'), findsOneWidget);
    expect(find.text('420'), findsOneWidget);
    expect(find.text('Hedef'), findsOneWidget);
    expect(find.text('2.200'), findsOneWidget);

    expect(find.text('Protein'), findsOneWidget);
    expect(find.text('92/140 g'), findsOneWidget);
    expect(find.text('Karb'), findsOneWidget);
    expect(find.text('140/220 g'), findsOneWidget);
    expect(find.text('Yağ'), findsOneWidget);
    expect(find.text('40/70 g'), findsOneWidget);

    expect(find.text('Kahvaltı'), findsOneWidget);
    expect(find.text('520'), findsOneWidget);
    expect(find.text('Öğle'), findsOneWidget);
    expect(find.text('930'), findsOneWidget);
    expect(find.text('Akşam'), findsOneWidget);
    expect(find.text('Ara'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(2));
  });

  testWidgets('ring over shows danger text 180 kcal fazla', (t) async {
    await _pump(
      t,
      foods: [_entry(id: '1', meal: Meal.dinner, name: 'Kebap', kcal: 2380, protein: 120)],
    );

    expect(find.text('180'), findsOneWidget);
    expect(find.text('kcal fazla'), findsOneWidget);

    final mfTheme = MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil);
    final labelText = t.widget<Text>(find.byKey(const Key('calorie-ring-label')));
    expect(labelText.style?.color, mfTheme.danger);
    final numText = t.widget<Text>(find.byKey(const Key('calorie-ring-number')));
    expect(numText.style?.color, mfTheme.danger);
  });

  testWidgets('ring no target shows consumed and set target link', (t) async {
    final (_, router, _) = await _pump(
      t,
      withRouter: true,
      profile: _profile(
        displayName: null,
        calorieTarget: null,
        calorieTargetIsManual: false,
        weightKg: null,
        proteinTargetG: null,
        carbTargetG: null,
        fatTargetG: null,
      ),
      foods: [_entry(id: '1', meal: Meal.breakfast, name: 'Yumurta', kcal: 900, protein: 30)],
    );

    expect(find.text('Günaydın'), findsOneWidget);
    expect(find.text('900'), findsNWidgets(3)); // halka ortası, Alınan, Kahvaltı kutusu
    expect(find.text('kcal alındı'), findsOneWidget);
    expect(find.byKey(const Key('set-target-link')), findsOneWidget);

    await t.tap(find.byKey(const Key('set-target-link')));
    await t.pumpAndSettle();
    expect(router, isNotNull);
    expect(find.text('Vücut'), findsOneWidget); // push: /profil/vucut açıldı
  });

  testWidgets('meal box tap opens add sheet for that meal', (t) async {
    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 19 * 60),
    );

    await t.tap(find.byKey(const Key('today-meal-breakfast')));
    await t.pumpAndSettle();

    expect(find.text('Kahvaltıya ekle'), findsOneWidget);
  });

  testWidgets('main button label follows current meal', (t) async {
    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 8 * 60),
    );
    expect(find.text('Kahvaltı ekle'), findsOneWidget);

    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 13 * 60),
    );
    expect(find.text('Öğle yemeği ekle'), findsOneWidget);

    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 19 * 60),
    );
    expect(find.text('Akşam yemeği ekle'), findsOneWidget);

    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 22 * 60),
    );
    expect(find.text('Ara öğün ekle'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-add-meal-button')));
    await t.pumpAndSettle();
    expect(find.text('Atıştırmalığa ekle'), findsOneWidget);
  });

  testWidgets('karta dokununca selectedFoodDateProvider bugüne ayarlanır ve /kalori açılır', (
    t,
  ) async {
    final (container, router, _) = await _pump(
      t,
      withRouter: true,
      foods: [_entry(id: '1', meal: Meal.lunch, name: 'Tavuk', kcal: 800, protein: 60)],
    );

    container.read(selectedFoodDateProvider.notifier).select('2026-11-27');
    expect(container.read(selectedFoodDateProvider), '2026-11-27');

    await t.tap(find.byKey(const Key('today-calorie-card-tap')));
    await t.pumpAndSettle();

    expect(container.read(selectedFoodDateProvider), _todayDate);
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/kalori');
    expect(find.byType(CaloriesScreen), findsOneWidget);
  });

  testWidgets('calorie error shows retry', (t) async {
    final (c, _, _) = await _pump(t, failFirstWatchDay: true);

    expect(find.text('Günlük kalori verileri yüklenemedi.'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);

    (c.read(foodQueriesProvider) as _FakeFoodQueries).failFirstWatchDay = false;
    await t.tap(find.text('Tekrar dene'));
    await t.pumpAndSettle();

    expect(find.text('Günlük kalori verileri yüklenemedi.'), findsNothing);
    expect(find.text('2.200'), findsNWidgets(2));
  });

  testWidgets('workout row shows active workout', (t) async {
    final now = DateTime.utc(2026, 11, 28, 10, 24);
    final (_, router, _) = await _pump(
      t,
      withRouter: true,
      now: now,
      activeWorkout: ActiveWorkout(
        sessionId: 's1',
        startedAt: DateTime.utc(2026, 11, 28, 10, 0),
        plan: const [
          PlannedExercise(
            exerciseId: 'dips',
            tracking: 'reps',
            equipment: 'bodyweight',
            targetSets: 3,
            restSeconds: 90,
          ),
        ],
        sets: const [],
        currentExerciseId: 'dips',
      ),
      exercises: {
        'dips': const ExerciseOption(
          id: 'dips',
          nameTr: 'Dips',
          tracking: 'reps',
          equipment: 'bodyweight',
        ),
      },
    );

    expect(find.text('Antrenman sürüyor · 24 dk · Dips'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-workout')));
    await t.pumpAndSettle();
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/antrenman/odak');
  });

  testWidgets('workout row empty state', (t) async {
    final (_, router, _) = await _pump(t, withRouter: true);

    expect(find.byKey(const Key('today-workout')), findsOneWidget);
    expect(find.text('Bu hafta 0'), findsOneWidget);
    expect(find.text('Henüz antrenman yok. İlkini başlat.'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-workout')));
    await t.pumpAndSettle();
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/antrenman');
  });

  testWidgets('workout row shows weekly count, 7 days and last workout line', (t) async {
    await _pump(
      t,
      profile: _profile(weekStartsOn: WeekStartsOn.sunday),
      weeklyWorkouts: const WeeklyWorkouts(
        sessionCount: 2,
        trainedDates: {'2026-11-25', '2026-11-27'},
      ),
      lastWorkout: const LastWorkoutSummary(
        sessionId: 's-last',
        date: '2026-11-27',
        name: 'İtiş',
        minutes: 52,
        records: 1,
      ),
    );

    expect(find.text('Bu hafta 2'), findsOneWidget);
    expect(find.text('Dün · İtiş · 52 dk · 1 rekor'), findsOneWidget);

    // Pazar başlangıçlı haftada Pz solda, Ct sağda olmalı.
    final pzX = t.getCenter(find.text('Pz')).dx;
    final ctX = t.getCenter(find.text('Ct')).dx;
    expect(pzX, lessThan(ctX));
  });

  testWidgets('tasks row shows next up', (t) async {
    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 10 * 60),
      tasks: [
        _task('t1', 'Su iç', time: '09:00'),
        _task('t2', 'Esneme 10 dk', time: '18:00'),
        _task('t3', 'Cumartesi koşusu', time: '08:00', repeat: const Weekly([6])),
        _task('t4', 'Pazar dinlenmesi', time: '12:00', repeat: const Weekly([7])),
        _task('t5', 'Eski görev', isActive: false),
      ],
      completions: const [TaskCompletion('t1', _todayDate), TaskCompletion('t3', _todayDate)],
    );

    expect(find.byKey(const Key('today-tasks')), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('Sıradaki: 18:00 · Esneme 10 dk'), findsOneWidget);

    // Tüm görevler tamamlanınca
    await _pump(
      t,
      tasks: [_task('t1', 'Su iç', time: '09:00')],
      completions: const [TaskCompletion('t1', _todayDate)],
    );
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('Bugünkü görevler tamam'), findsOneWidget);
  });

  testWidgets('tasks row tap opens gorevler tab', (t) async {
    final (_, router, _) = await _pump(
      t,
      withRouter: true,
      tasks: [_task('t1', 'Esneme 10 dk', time: '18:00')],
    );

    await t.tap(find.byKey(const Key('today-tasks')));
    await t.pumpAndSettle();
    expect(router!.routerDelegate.currentConfiguration.uri.path, '/gorevler');
  });

  testWidgets('today without tasks offers add', (t) async {
    final (_, router, _) = await _pump(t, withRouter: true);

    expect(find.byKey(const Key('today-tasks')), findsOneWidget);
    expect(find.text('Görev ekle'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-tasks')));
    await t.pumpAndSettle();

    expect(router!.routerDelegate.currentConfiguration.uri.path, '/gorevler');
  });

  testWidgets('no overflow at textScale 1.3 on 360 dp', (t) async {
    final sampleFoods = [
      _entry(id: '1', meal: Meal.breakfast, name: 'Yumurta', kcal: 420),
      _entry(id: '2', meal: Meal.lunch, name: 'Tavuk', kcal: 680),
    ];
    final sampleTasks = [
      _task('t1', 'Su iç', time: '09:00'),
      _task('t2', 'Esneme 10 dk', time: '18:00'),
    ];
    const sampleLast = LastWorkoutSummary(
      sessionId: 's1',
      date: '2026-11-27',
      name: 'İtiş',
      minutes: 52,
      records: 1,
    );

    await _pump(
      t,
      profile: _profile(calorieTarget: null, calorieTargetIsManual: false, weightKg: null),
      foods: sampleFoods,
      tasks: sampleTasks,
      lastWorkout: sampleLast,
      size: const Size(360, 740),
      textScale: 1.0,
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pump(
      t,
      foods: sampleFoods,
      burned: 250,
      tasks: sampleTasks,
      completions: const [TaskCompletion('t1', _todayDate)],
      weeklyWorkouts: const WeeklyWorkouts(sessionCount: 2, trainedDates: {'2026-11-25'}),
      lastWorkout: sampleLast,
      size: const Size(360, 740),
      textScale: 1.3,
      family: ThemeFamily.canli,
      brightness: Brightness.dark,
    );
    expect(t.takeException(), isNull);

    await _pump(
      t,
      foods: sampleFoods,
      burned: 250,
      tasks: sampleTasks,
      completions: const [TaskCompletion('t1', _todayDate)],
      weeklyWorkouts: const WeeklyWorkouts(sessionCount: 2, trainedDates: {'2026-11-25'}),
      lastWorkout: sampleLast,
      size: const Size(360, 740),
      textScale: 1.3,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('rollover updates ring', (t) async {
    const nextDay = '2026-11-29';
    final (_, _, todayNotifier) = await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 19 * 60),
      foodsByDate: {
        _todayDate: [
          _entry(id: '1', date: _todayDate, meal: Meal.breakfast, name: 'Yulaf', kcal: 520),
          _entry(id: '2', date: _todayDate, meal: Meal.lunch, name: 'Tavuk', kcal: 930),
        ],
        nextDay: [_entry(id: '3', date: nextDay, meal: Meal.breakfast, name: 'Omlet', kcal: 300)],
      },
    );

    expect(find.text('750'), findsOneWidget);
    expect(find.text('Akşam yemeği ekle'), findsOneWidget);
    expect(find.text('930'), findsOneWidget);

    todayNotifier.setToday(const Today(date: nextDay, minutes: 8 * 60));
    await t.pumpAndSettle();

    expect(find.text('1.900'), findsOneWidget);
    expect(find.text('Kahvaltı ekle'), findsOneWidget);
    expect(find.text('930'), findsNothing);
    expect(find.text('300'), findsNWidgets(2)); // Alınan ve Kahvaltı kutusu
  });

  testWidgets('reduce motion disables ring animation', (t) async {
    await _pump(
      t,
      disableAnimations: true,
      foods: [_entry(id: '1', meal: Meal.breakfast, name: 'Yulaf', kcal: 1100)],
    );

    expect(find.text('1.100'), findsNWidgets(3));
    expect(find.text('kcal kaldı'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('workout row shows error while retrying', (t) async {
    final semantics = t.ensureSemantics();

    await _pump(t, settle: false, weeklyStreamOverride: () => Stream.error(Exception('db error')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    expect(find.text('Antrenman verileri yüklenemedi.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('today-workout')),
        matching: find.text('Tekrar dene'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Antrenman verileri yükleniyor, Antrenman sekmesini aç'),
      findsNothing,
    );
    semantics.dispose();
  });

  testWidgets('tasks row shows error while retrying', (t) async {
    final semantics = t.ensureSemantics();

    await _pump(t, settle: false, tasksStreamOverride: () => Stream.error(Exception('db error')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    expect(find.text('Görevler yüklenemedi.'), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('today-tasks')), matching: find.text('Tekrar dene')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Görevler yükleniyor, Görevler sekmesini aç'), findsNothing);
    semantics.dispose();
  });
}
