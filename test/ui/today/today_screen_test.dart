import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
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
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-11-28';

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries({this.foodsByDate = const {}});

  final Map<LocalDate, List<LoggedFood>> foodsByDate;

  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) =>
      Stream.value(foodsByDate[date] ?? const []);

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) =>
      Stream.value({
        for (final d in daysBetween(from, to))
          if ((foodsByDate[d] ?? const []).isNotEmpty)
            d: foodsByDate[d]!.fold<double>(0, (s, e) => s + e.kcal),
      });
}

class _FakeTaskQueries extends Fake implements TaskQueries {
  _FakeTaskQueries({this.tasks = const [], this.completions = const []});

  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;

  @override
  Stream<List<TaskItem>> watchTasks(String userId) => Stream.value(tasks);

  @override
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) => Stream.value([
    for (final c in completions)
      if (c.localDate.compareTo(window.start) >= 0 && c.localDate.compareTo(window.end) <= 0) c,
  ]);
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

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

LoggedFood _entry({
  required String id,
  required Meal meal,
  required String name,
  required double kcal,
  double protein = 20,
  double carb = 30,
  double fat = 10,
}) => LoggedFood(
  id: id,
  date: _todayDate,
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
  int? calorieTarget = 2400,
  bool calorieTargetIsManual = true,
  double? weightKg = 80,
  Goal? goal = Goal.lose,
}) => Profile(
  userId: 'u1',
  calorieTarget: calorieTarget,
  calorieTargetIsManual: calorieTargetIsManual,
  weightKg: weightKg,
  goal: goal,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<(ProviderContainer, GoRouter?)> _pump(
  WidgetTester tester, {
  List<LoggedFood> foods = const [],
  List<TaskItem> tasks = const [],
  List<TaskCompletion> completions = const [],
  double burned = 0.0,
  Profile? profile,
  Today today = const Today(date: _todayDate, minutes: 10 * 60),
  bool withRouter = false,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final queries = _FakeFoodQueries(foodsByDate: {_todayDate: foods});
  final taskQueries = _FakeTaskQueries(tasks: tasks, completions: completions);
  final p = profile ?? _profile();

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(p)),
      todayProvider.overrideWith(() => _FixedToday(today)),
      foodQueriesProvider.overrideWithValue(queries),
      taskQueriesProvider.overrideWithValue(taskQueries),
      burnedKcalProvider.overrideWith((ref, date) => date == _todayDate ? burned : 0.0),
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
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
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
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const TodayScreen(),
        ),
      ),
    );
  }
  await tester.pumpAndSettle();
  return (container, router);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('kalori kartı konuşan cümle ve üç sütunu gösterir, makro satırı göstermez', (
    t,
  ) async {
    await _pump(
      t,
      foods: [
        _entry(id: '1', meal: Meal.breakfast, name: 'Yulaf', kcal: 520, protein: 40),
        _entry(id: '2', meal: Meal.lunch, name: 'Tavuk', kcal: 1130, protein: 88),
      ],
      burned: 420,
    );

    expect(find.text('Bugün 1.650 kcal aldın, 420 kcal yaktın, hedefe 750 kaldı.'), findsOneWidget);
    expect(find.text('ALINAN'), findsOneWidget);
    expect(find.text('KALAN'), findsOneWidget);
    expect(find.text('HEDEF'), findsOneWidget);
    expect(find.text('1.650'), findsOneWidget);
    expect(find.text('750'), findsOneWidget);
    expect(find.text('2.400'), findsOneWidget);

    expect(find.textContaining('Protein '), findsNothing);
    expect(find.textContaining('Karb '), findsNothing);
    expect(find.textContaining('Yağ '), findsNothing);
  });

  testWidgets('boş günde ve hedef aşımında doğru cümle ve sütunlar gösterilir', (t) async {
    await _pump(t);
    expect(find.text('Bugün henüz bir şey girmedin.'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('2.400'), findsNWidgets(2));

    await _pump(
      t,
      foods: [_entry(id: '1', meal: Meal.dinner, name: 'Kebap', kcal: 2520, protein: 140)],
    );
    expect(find.text('Hedefi 120 kcal aştın.'), findsOneWidget);
    expect(find.text('AŞIM'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
  });

  testWidgets('karta dokununca selectedFoodDateProvider bugüne ayarlanır ve /kalori açılır', (
    t,
  ) async {
    final (container, router) = await _pump(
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

  testWidgets('dokunma alanları >= 48 dp ve büyük yazı / dar ekranda taşma yok', (t) async {
    await _pump(
      t,
      profile: _profile(calorieTarget: null, calorieTargetIsManual: false, weightKg: null),
      foods: [_entry(id: '1', meal: Meal.breakfast, name: 'Yumurta', kcal: 300)],
      size: const Size(360, 740),
      textScale: 1.0,
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pump(
      t,
      foods: [_entry(id: '1', meal: Meal.breakfast, name: 'Yumurta', kcal: 300)],
      burned: 200,
      size: const Size(360, 740),
      textScale: 2.0,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('today shows task progress and opens tab', (t) async {
    // 2026-11-28 Cumartesi (ISO 6): t1, t2, t3 bugün planlı; t4 Pazar, t5 durdurulmuş.
    final (_, router) = await _pump(
      t,
      withRouter: true,
      // Test yazı tipi (Ahem) geniş: aktif "Görevler" hapı 400 dp'de sığmaz.
      size: const Size(480, 900),
      tasks: [
        _task('t1', 'Su iç'),
        _task('t2', 'Vitamin al'),
        _task('t3', 'Cumartesi koşusu', repeat: const Weekly([6])),
        _task('t4', 'Pazar dinlenmesi', repeat: const Weekly([7])),
        _task('t5', 'Eski görev', isActive: false),
      ],
      completions: const [
        TaskCompletion('t1', _todayDate),
        TaskCompletion('t3', _todayDate),
        TaskCompletion('t2', '2026-11-27'),
      ],
    );

    expect(find.byKey(const Key('today-tasks')), findsOneWidget);
    expect(find.text('Görevler 2/3'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-tasks')));
    await t.pumpAndSettle();

    expect(router!.routerDelegate.currentConfiguration.uri.path, '/gorevler');
  });

  testWidgets('today without tasks offers add', (t) async {
    final (_, router) = await _pump(t, withRouter: true, size: const Size(480, 900));

    expect(find.byKey(const Key('today-tasks')), findsOneWidget);
    expect(find.text('Görev ekle'), findsOneWidget);

    await t.tap(find.byKey(const Key('today-tasks')));
    await t.pumpAndSettle();

    expect(router!.routerDelegate.currentConfiguration.uri.path, '/gorevler');
  });
}
