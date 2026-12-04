import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/training/start_workout_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

ExerciseOption _ex(String id, String name, {DateTime? last, String tracking = 'weight_reps'}) =>
    ExerciseOption(
      id: id,
      nameTr: name,
      tracking: tracking,
      equipment: tracking == 'reps' ? 'bodyweight' : 'barbell',
      lastDoneAt: last,
    );

final _catalog = {
  'bench': _ex('bench', 'Bench Press', last: DateTime.utc(2026, 11, 18)),
  'barfiks': _ex('barfiks', 'Barfiks', last: DateTime.utc(2026, 11, 15), tracking: 'reps'),
  'fly': _ex('fly', 'Fly'),
  'pecdeck': _ex('pecdeck', 'Pec Deck'),
  'squat': _ex('squat', 'Squat', last: DateTime.utc(2026, 11, 20, 8)),
};

class _StartCall {
  _StartCall(this.plan, this.templateId, this.name);
  final List<PlannedExercise> plan;
  final String? templateId;
  final String name;
}

class _FakeRepo extends Fake implements WorkoutRepository {
  _FakeRepo(this.active);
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
      sessionId: 'new',
      startedAt: DateTime.utc(2026, 11, 20, 10),
      plan: plan,
      sets: const [],
      currentExerciseId: plan.isEmpty ? null : plan.first.exerciseId,
    );
  }
}

class _FakeQueries extends Fake implements WorkoutQueries {
  List<ExerciseOption> recents = const [];
  Future<List<ExerciseOption>> Function(String query)? searchCall;
  final searches = <String>[];

  @override
  Future<List<ExerciseOption>> recentExercises(String userId, {int limit = 15}) async =>
      recents.take(limit).toList();

  @override
  Future<List<ExerciseOption>> exercisesForRegion(String userId, BodyRegion region) async =>
      switch (region) {
        BodyRegion.chest => [_catalog['bench']!, _catalog['fly']!, _catalog['pecdeck']!],
        BodyRegion.legs => [_catalog['squat']!],
        BodyRegion.back => [_catalog['barfiks']!],
        _ => const [],
      };

  @override
  Future<List<ExerciseOption>> searchExercises(String query) async {
    searches.add(query);
    if (searchCall != null) return searchCall!(query);
    return [
      for (final e in _catalog.values)
        if (e.nameTr.toLowerCase().contains(query.trim().toLowerCase())) e,
    ];
  }

  @override
  Future<Map<String, ExerciseOption>> exercisesByIds(Iterable<String> ids) async => {
    for (final id in ids)
      if (_catalog[id] != null) id: _catalog[id]!,
  };

  @override
  Future<List<LoggedSet>> lastSessionSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async => const [];
}

class _FixedToday extends TodayNotifier {
  @override
  Today build() => const Today(date: '2026-11-20', minutes: 600);
}

class _Ctx {
  _Ctx(this.repo, this.queries, this.router);
  final _FakeRepo repo;
  final _FakeQueries queries;
  final GoRouter router;
  String get location => router.routerDelegate.currentConfiguration.last.matchedLocation;
}

Future<_Ctx> _pump(
  WidgetTester tester, {
  List<ExerciseOption> recents = const [],
  Future<List<ExerciseOption>> Function(String query)? searchCall,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  Size size = const Size(412, 915),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const {});
  final sp = await SharedPreferences.getInstance();
  final repo = _FakeRepo(null);
  final queries = _FakeQueries()
    ..recents = recents
    ..searchCall = searchCall;
  final router = GoRouter(
    initialLocation: '/antrenman/basla',
    routes: [
      GoRoute(path: '/antrenman/basla', builder: (_, _) => const StartWorkoutScreen()),
      GoRoute(
        path: '/antrenman/odak',
        builder: (_, _) => const Scaffold(body: Text('ODAK')),
      ),
    ],
  );
  addTearDown(router.dispose);
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith(
        (ref) => Stream.value(Profile(userId: 'u1', createdAt: 'x', updatedAt: 'x')),
      ),
      todayProvider.overrideWith(_FixedToday.new),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 12)),
      workoutRepositoryProvider.overrideWithValue(repo),
      workoutQueriesProvider.overrideWithValue(queries),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        theme: buildThemeData(
          MfTheme.build(
            family,
            brightness,
            family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Ctx(repo, queries, router);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('default view lists recent exercises', (t) async {
    await _pump(t, recents: [_catalog['squat']!, _catalog['bench']!]);
    expect(find.text('Son yaptıkların'), findsOneWidget);
    expect(find.text('Squat'), findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('Son: bugün'), findsOneWidget);
    expect(find.text('Son: 2 gün önce'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Squat')).dy,
      lessThan(t.getTopLeft(find.text('Bench Press')).dy),
    );

    // Bölge çipi açılır, aynı çipe tekrar dokununca varsayılana döner.
    await t.tap(find.widgetWithText(ChoiceChip, 'Göğüs'));
    await t.pumpAndSettle();
    expect(find.text('Fly'), findsOneWidget);
    expect(find.text('Son yaptıkların'), findsNothing);

    await t.tap(find.widgetWithText(ChoiceChip, 'Göğüs'));
    await t.pumpAndSettle();
    expect(find.text('Son yaptıkların'), findsOneWidget);
    expect(find.text('Fly'), findsNothing);
  });

  testWidgets('no history shows hint', (t) async {
    await _pump(t, recents: const []);
    expect(find.text('Son yaptıkların'), findsNothing);
    expect(find.text('Bir bölge seç ya da hareket ara.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Göğüs'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Bacak'), findsOneWidget);
  });

  testWidgets('selected strip shows order and removes on tap', (t) async {
    await _pump(t, recents: [_catalog['bench']!, _catalog['barfiks']!, _catalog['squat']!]);
    expect(find.byKey(const Key('selected-strip')), findsNothing);

    await t.tap(find.text('Bench Press'));
    await t.tap(find.text('Barfiks'));
    await t.tap(find.text('Squat'));
    await t.pumpAndSettle();

    final strip = find.byKey(const Key('selected-strip'));
    expect(strip, findsOneWidget);
    expect(find.text('1 Bench Press'), findsOneWidget);
    expect(find.text('2 Barfiks'), findsOneWidget);
    expect(find.text('3 Squat', skipOffstage: false), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('selected-barfiks')),
        matching: find.byIcon(Icons.close),
      ),
      findsOneWidget,
    );
    expect(
      t.getTopLeft(strip).dy,
      lessThan(t.getTopLeft(find.byKey(const Key('start-selected'))).dy),
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await t.tap(find.byKey(const Key('selected-barfiks')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('selected-barfiks')), findsNothing);
    expect(find.text('1 Bench Press'), findsOneWidget);
    expect(find.text('2 Squat'), findsOneWidget);
    expect(find.text('2 hareketle başla'), findsOneWidget);
  });

  testWidgets('selection survives region change and renumbers', (t) async {
    await _pump(t);
    await t.tap(find.widgetWithText(ChoiceChip, 'Göğüs'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fly'));
    await t.tap(find.text('Bench Press'));
    await t.pumpAndSettle();

    await t.tap(find.widgetWithText(ChoiceChip, 'Bacak'));
    await t.pumpAndSettle();
    await t.tap(find.text('Squat'));
    await t.pumpAndSettle();
    expect(find.text('1 Fly'), findsOneWidget);
    expect(find.text('2 Bench Press'), findsOneWidget);
    expect(find.text('3 Squat'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Göğüs'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('selected-bench')));
    await t.pumpAndSettle();
    expect(find.text('1 Fly'), findsOneWidget);
    expect(find.text('2 Squat'), findsOneWidget);
    expect(find.text('2 hareketle başla'), findsOneWidget);
  });

  testWidgets('start uses selection order', (t) async {
    final c = await _pump(
      t,
      recents: [_catalog['bench']!, _catalog['barfiks']!, _catalog['squat']!],
    );
    await t.tap(find.text('Squat'));
    await t.tap(find.text('Bench Press'));
    await t.tap(find.text('Barfiks'));
    await t.pumpAndSettle();

    await t.tap(find.text('3 hareketle başla'));
    await t.pumpAndSettle();
    expect(c.repo.starts, hasLength(1));
    expect(c.repo.starts.single.plan.map((p) => p.exerciseId), ['squat', 'bench', 'barfiks']);
    expect(c.location, '/antrenman/odak');
  });

  testWidgets('exercise search keeps previous results while loading', (t) async {
    final cBe = Completer<List<ExerciseOption>>();
    final cLate = Completer<List<ExerciseOption>>();
    final cFinal = Completer<List<ExerciseOption>>();
    final c = await _pump(
      t,
      searchCall: (q) => switch (q) {
        'b' => Future.value([_catalog['bench']!, _catalog['barfiks']!]),
        'be' => cBe.future,
        'a' => cLate.future,
        'f' => cFinal.future,
        _ => Future.value(const []),
      },
    );

    await t.enterText(find.byType(TextField), 'b');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('Barfiks'), findsOneWidget);
    expect(find.byKey(const Key('exercise-search-progress')), findsNothing);

    // Yeni sorgu yüklenirken önceki sonuçlar kalır, ilerleme çubuğu görünür.
    await t.enterText(find.byType(TextField), 'be');
    await t.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('exercise-search-progress')), findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('Barfiks'), findsOneWidget);

    cBe.complete([_catalog['bench']!]);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('exercise-search-progress')), findsNothing);
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('Barfiks'), findsNothing);

    // Eski sorgunun geç yanıtı son sorguyu ezmez.
    await t.enterText(find.byType(TextField), 'a');
    await t.pump(const Duration(milliseconds: 150));
    await t.enterText(find.byType(TextField), 'f');
    await t.pump(const Duration(milliseconds: 150));
    expect(c.queries.searches, ['b', 'be', 'a', 'f']);

    cFinal.complete([_catalog['fly']!]);
    await t.pumpAndSettle();
    expect(find.text('Fly'), findsOneWidget);

    cLate.complete([_catalog['squat']!]);
    await t.pumpAndSettle();
    expect(find.text('Fly'), findsOneWidget);
    expect(find.text('Squat'), findsNothing);
  });

  testWidgets('exercise search no result shows hint and region chips', (t) async {
    await _pump(t);
    await t.enterText(find.byType(TextField), 'olmayan');
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();

    expect(
      find.text('"olmayan" bulunamadı. Farklı bir ad dene ya da bölgeye göz at.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, 'Göğüs'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Bacak'), findsOneWidget);

    // Bölge çipine dokununca arama temizlenir ve bölge listesi açılır.
    await t.tap(find.widgetWithText(ChoiceChip, 'Göğüs'));
    await t.pumpAndSettle();
    expect(find.text('Fly'), findsOneWidget);
    expect(find.textContaining('bulunamadı'), findsNothing);
  });

  testWidgets('büyük yazıda seçilenler şeridi taşmaz', (t) async {
    await _pump(
      t,
      recents: [_catalog['bench']!, _catalog['barfiks']!],
      textScale: 2,
      family: ThemeFamily.mono,
    );
    await t.tap(find.text('Bench Press'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('selected-strip')), findsOneWidget);
  });
}
