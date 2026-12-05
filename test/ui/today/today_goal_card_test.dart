import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/goal_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/today/today_goal_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-12-05';

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

Profile _profile({List<String> goalMoves = const [], WeightUnit units = WeightUnit.kg}) => Profile(
  userId: 'u1',
  displayName: 'Alperen',
  units: units,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  goalMoves: goalMoves,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

const _defaultCatalogNames = <String, String>{
  'handstand-hold': 'Handstand (duvarsız tutuş)',
  'wall-handstand': 'Duvarda handstand',
  'pull-up': 'Barfiks',
  'negative-pull-up': 'Negatif barfiks',
  'bench-press': 'Bench Press',
};

Future<(ProviderContainer, GoRouter?)> _pumpCard(
  WidgetTester tester, {
  Profile? profile,
  Map<String, GoalProgress?> progressByGoal = const {},
  Map<String, String> exerciseNames = _defaultCatalogNames,
  Map<String, Object> initialPrefs = const {},
  bool withRouter = false,
  double textScale = 1.0,
  Size size = const Size(480, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(initialPrefs);
  final sp = await SharedPreferences.getInstance();

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      sharedPreferencesProvider.overrideWithValue(sp),
      profileProvider.overrideWith((ref) => Stream.value(profile ?? _profile())),
      todayProvider.overrideWith(
        () => _FixedToday(const Today(date: _todayDate, minutes: 10 * 60)),
      ),
      goalExerciseNamesProvider.overrideWith((ref) => Stream.value(exerciseNames)),
      goalProgressProvider.overrideWith((ref, key) => progressByGoal[key]),
    ],
  );
  addTearDown(container.dispose);

  final theme = buildThemeData(
    MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
  );

  GoRouter? router;
  if (withRouter) {
    router = GoRouter(
      initialLocation: '/bugun',
      routes: [
        GoRoute(
          path: '/bugun',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(padding: EdgeInsets.all(16), child: TodayGoalCard()),
          ),
        ),
        GoRoute(
          path: '/profil/tarz',
          builder: (_, _) => const Scaffold(body: Text('Antrenman tarzım')),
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
          home: const Scaffold(
            body: SingleChildScrollView(padding: EdgeInsets.all(16), child: TodayGoalCard()),
          ),
        ),
      ),
    );
  }
  await tester.pumpAndSettle();
  return (container, router);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('chips switch goal', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand', 'first_pullup']),
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [12, null, 18, 22, 24, null, 28, 31],
          best: 31,
          change8w: 19,
          nextStep: GoalStep('handstand-hold', 45, '45 sn duvarsız'),
        ),
        'first_pullup': GoalProgress(
          trackedSlug: 'pull-up',
          metric: GoalMetric.maxReps,
          weekly: [null, null, null, null, 4, 5, 6, 8],
          best: 8,
          change8w: 4,
          nextStep: GoalStep('pull-up', 10, '10 barfiks'),
        ),
      },
    );

    expect(find.text('Handstand (duvarsız tutuş) · en uzun tutuş'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    expect(find.text('sn'), findsOneWidget);
    expect(find.text('8 haftada +19 sn'), findsOneWidget);
    expect(find.text('Bir sonraki basamak: 45 sn duvarsız.'), findsOneWidget);

    await t.tap(find.byKey(const Key('goal-chip-first_pullup')));
    await t.pumpAndSettle();

    expect(find.text('Barfiks · en çok tekrar'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('tekrar'), findsOneWidget);
    expect(find.text('8 haftada +4 tekrar'), findsOneWidget);
    expect(find.text('Bir sonraki basamak: 10 barfiks.'), findsOneWidget);
  });

  testWidgets('selection remembered', (t) async {
    final (c1, _) = await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand', 'first_pullup']),
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [null, null, null, null, null, null, null, 31],
          best: 31,
          change8w: null,
          nextStep: GoalStep('handstand-hold', 45, '45 sn duvarsız'),
        ),
        'first_pullup': GoalProgress(
          trackedSlug: 'pull-up',
          metric: GoalMetric.maxReps,
          weekly: [null, null, null, null, null, null, null, 8],
          best: 8,
          change8w: null,
          nextStep: GoalStep('pull-up', 10, '10 barfiks'),
        ),
      },
    );

    await t.tap(find.byKey(const Key('goal-chip-first_pullup')));
    await t.pumpAndSettle();
    final savedPrefs = c1.read(sharedPreferencesProvider).getString('today.selectedGoal.u1');
    expect(savedPrefs, 'first_pullup');

    // Yeni açılışta kayıtlı seçim hatırlanır.
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand', 'first_pullup']),
      initialPrefs: {'today.selectedGoal.u1': 'first_pullup'},
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [null, null, null, null, null, null, null, 31],
          best: 31,
          change8w: null,
          nextStep: null,
        ),
        'first_pullup': GoalProgress(
          trackedSlug: 'pull-up',
          metric: GoalMetric.maxReps,
          weekly: [null, null, null, null, null, null, null, 8],
          best: 8,
          change8w: null,
          nextStep: null,
        ),
      },
    );
    expect(find.text('Barfiks · en çok tekrar'), findsOneWidget);

    // Kayıtlı seçim artık profil hedeflerinde yoksa ilk hedefe döner.
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand']),
      initialPrefs: {'today.selectedGoal.u1': 'first_pullup'},
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [null, null, null, null, null, null, null, 31],
          best: 31,
          change8w: null,
          nextStep: null,
        ),
      },
    );
    expect(find.text('Handstand (duvarsız tutuş) · en uzun tutuş'), findsOneWidget);
  });

  testWidgets('no goals empty state', (t) async {
    await _pumpCard(
      t,
      withRouter: true,
      profile: _profile(goalMoves: const []),
    );

    expect(find.text('Hedef hareket seçersen ilerlemeni burada görürsün.'), findsOneWidget);
    expect(find.text('Hedef seç'), findsOneWidget);
    expect(find.byKey(const Key('goal-bars-chart')), findsNothing);

    await t.tap(find.byKey(const Key('goal-choose-button')));
    await t.pumpAndSettle();

    expect(find.text('Antrenman tarzım'), findsOneWidget);
  });

  testWidgets('no records empty state', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand']),
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [null, null, null, null, null, null, null, null],
          best: null,
          change8w: null,
          nextStep: GoalStep('wall-handstand', 30, 'Duvarda 30 sn'),
        ),
      },
    );

    expect(find.text('Henüz Handstand (duvarsız tutuş) kaydın yok.'), findsOneWidget);
    expect(find.textContaining('Duvarda 30 sn'), findsOneWidget);
    expect(find.byKey(const Key('goal-bars-chart')), findsNothing);
  });

  testWidgets('missing exercise slug shows empty state', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand']),
      exerciseNames: const {},
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [null, null, null, null, null, null, null, null],
          best: null,
          change8w: null,
          nextStep: GoalStep('wall-handstand', 30, 'Duvarda 30 sn'),
        ),
      },
    );

    expect(find.byKey(const Key('goal-missing-exercise')), findsOneWidget);
    expect(find.text('Henüz Handstand kaydın yok.'), findsNothing);
    expect(find.byKey(const Key('goal-bars-chart')), findsNothing);
  });

  testWidgets('bars semantics summary', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand']),
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [10, null, 20, null, 25, 31, 28, 30],
          best: 31,
          change8w: 20,
          nextStep: GoalStep('handstand-hold', 45, '45 sn duvarsız'),
        ),
      },
    );

    expect(find.byKey(const Key('goal-bars-chart')), findsOneWidget);
    expect(find.bySemanticsLabel('Son 8 hafta: en iyi 31 sn, bu hafta 30 sn'), findsOneWidget);

    // Bu hafta kayıt yoksa "kayıt yok" yazar ve eksi değişim U+2212 kullanır.
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand']),
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [25, null, null, null, null, 20, null, null],
          best: 25,
          change8w: -5,
          nextStep: null,
        ),
      },
    );

    expect(find.bySemanticsLabel('Son 8 hafta: en iyi 25 sn, bu hafta kayıt yok'), findsOneWidget);
    expect(find.text('8 haftada \u22125 sn'), findsOneWidget);
  });

  testWidgets('aggregate goal without records uses goalMoveLabels', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['bigger_arms']),
      exerciseNames: const {},
      progressByGoal: const {
        'bigger_arms': GoalProgress(
          trackedSlug: null,
          metric: GoalMetric.weeklySets,
          weekly: [null, null, null, null, null, null, null, null],
          best: null,
          change8w: null,
          nextStep: null,
        ),
      },
    );

    expect(find.text('Henüz Daha güçlü kollar kaydın yok.'), findsOneWidget);
    expect(find.byKey(const Key('goal-missing-exercise')), findsNothing);
  });

  testWidgets('no overflow and tap targets at textScale 1.3 on 360 dp', (t) async {
    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand', 'first_pullup', 'bench_up']),
      size: const Size(360, 740),
      textScale: 1.0,
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [10, null, 20, null, 25, 31, 28, 30],
          best: 31,
          change8w: 20,
          nextStep: GoalStep('handstand-hold', 45, '45 sn duvarsız'),
        ),
      },
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pumpCard(
      t,
      profile: _profile(goalMoves: const ['handstand', 'first_pullup', 'bench_up']),
      size: const Size(360, 740),
      textScale: 1.3,
      progressByGoal: const {
        'handstand': GoalProgress(
          trackedSlug: 'handstand-hold',
          metric: GoalMetric.maxHoldSeconds,
          weekly: [10, null, 20, null, 25, 31, 28, 30],
          best: 31,
          change8w: 20,
          nextStep: GoalStep('handstand-hold', 45, '45 sn duvarsız'),
        ),
      },
    );
    expect(t.takeException(), isNull);
  });
}
