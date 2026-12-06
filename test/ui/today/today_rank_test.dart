import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/rank_providers.dart';
import 'package:missionfit/ui/rank/tier_badge.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/today/today_rank_badge.dart';
import 'package:missionfit/ui/today/today_rank_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<RankRegion, RegionRank> _regions({
  int defaultScore = 520,
  RankRegion? weakest,
  int weakestScore = 250,
}) => <RankRegion, RegionRank>{
  for (final r in RankRegion.values)
    r: RegionRank(
      score: TierScore.fromScore(r == weakest ? weakestScore : defaultScore),
      change7d: 10,
      daysSinceTrained: 2,
    ),
};

RankResult _buildResult({
  int generalScore = 762,
  RankRegion weakestRegion = RankRegion.legs,
  int weakestScore = 250,
}) {
  final general = TierScore.fromScore(generalScore);
  return RankResult(
    engineVersion: 1,
    general: general,
    body: 0.72,
    training: 0.75,
    diet: 0.70,
    trainingDays28: 9,
    dietLoggedDays28: 20,
    dietOnTargetDays28: 15,
    regions: _regions(weakest: weakestRegion, weakestScore: weakestScore),
    weakestRegion: weakestRegion,
    history: <({DateTime day, int score})>[(day: DateTime.utc(2026, 12, 5), score: generalScore)],
    latestBody: null,
    measurementStale: false,
    pointsToNextDivision: 100 - (general.score % 100),
    daysToNextDivision: 5,
  );
}

Future<(ProviderContainer, GoRouter)> _pumpTodayWidget(
  WidgetTester tester, {
  required Widget child,
  RankResult? result,
  bool throwError = false,
  Map<String, Object> initialPrefs = const <String, Object>{},
  bool disableAnimations = false,
  bool dataReady = true,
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
      rankDataReadyProvider.overrideWithValue(dataReady),
      rankResultProvider.overrideWith((ref) async {
        if (throwError) throw Exception('rank hata');
        return result ?? _buildResult();
      }),
    ],
  );
  addTearDown(container.dispose);

  final theme = buildThemeData(
    MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
  );

  final router = GoRouter(
    initialLocation: '/bugun',
    routes: [
      GoRoute(
        path: '/bugun',
        builder: (_, _) => Scaffold(
          body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
      GoRoute(
        path: '/rank',
        builder: (_, _) => const Scaffold(body: Text('Rank ekranı')),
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
        builder: (context, childWidget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
          child: childWidget!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, router);
}

void main() {
  testWidgets('badge shows label and opens rank', (t) async {
    await _pumpTodayWidget(
      t,
      child: const TodayRankBadge(),
      result: _buildResult(generalScore: 762),
    );

    expect(find.byType(TierBadge), findsOneWidget);
    expect(find.text('Altın II'), findsOneWidget);
    expect(find.bySemanticsLabel('Genel rank Altın 2, Rank ekranını aç'), findsOneWidget);

    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await t.tap(find.byType(TodayRankBadge));
    await t.pumpAndSettle();

    expect(find.text('Rank ekranı'), findsOneWidget);
  });

  testWidgets('badge hidden on error', (t) async {
    await _pumpTodayWidget(t, child: const TodayRankBadge(), throwError: true);

    expect(find.byType(TierBadge), findsNothing);
    expect(t.getSize(find.byType(TodayRankBadge)), Size.zero);
  });

  testWidgets('card shows weakest region', (t) async {
    await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762, weakestRegion: RankRegion.legs, weakestScore: 250),
    );

    expect(find.text('Rank'), findsOneWidget);
    expect(find.text('Altın II'), findsOneWidget);
    expect(find.byType(TierBadge), findsOneWidget);
    expect(find.text('En zayıf: Bacak · Bronz I'), findsOneWidget);

    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await t.tap(find.byType(TodayRankCard));
    await t.pumpAndSettle();

    expect(find.text('Rank ekranı'), findsOneWidget);
  });

  testWidgets('celebrates once on division up', (t) async {
    final hapticCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticCalls.add('${call.arguments}');
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final (container, _) = await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: <String, Object>{TodayRankCard.lastSeenKey('u1'): 6},
    );

    expect(find.text('Yeni basamak: Altın II'), findsOneWidget);
    expect(hapticCalls, ['HapticFeedbackType.heavyImpact']);
    expect(container.read(sharedPreferencesProvider).getInt(TodayRankCard.lastSeenKey('u1')), 7);

    // 4 sn sonra kutlama bandı kapanır.
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('Yeni basamak: Altın II'), findsNothing);

    // Aynı basamakla yeniden açıldığında bir daha kutlama gösterilmez.
    await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: <String, Object>{TodayRankCard.lastSeenKey('u1'): 7},
    );
    expect(find.text('Yeni basamak: Altın II'), findsNothing);
    expect(hapticCalls.length, 1);
  });

  testWidgets('first run stores without celebrating', (t) async {
    final (container, _) = await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: const <String, Object>{},
    );

    expect(find.textContaining('Yeni basamak'), findsNothing);
    expect(container.read(sharedPreferencesProvider).getInt(TodayRankCard.lastSeenKey('u1')), 7);
  });

  testWidgets('no celebration on drop', (t) async {
    final (container, _) = await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: <String, Object>{TodayRankCard.lastSeenKey('u1'): 8},
    );

    expect(find.textContaining('Yeni basamak'), findsNothing);
    expect(container.read(sharedPreferencesProvider).getInt(TodayRankCard.lastSeenKey('u1')), 7);
  });

  testWidgets('no seed or celebration before first sync', (t) async {
    final (fresh, _) = await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: const <String, Object>{},
      dataReady: false,
    );
    expect(fresh.read(sharedPreferencesProvider).getInt(TodayRankCard.lastSeenKey('u1')), isNull);

    final (stale, _) = await _pumpTodayWidget(
      t,
      child: const TodayRankCard(),
      result: _buildResult(generalScore: 762),
      initialPrefs: <String, Object>{TodayRankCard.lastSeenKey('u1'): 5},
      dataReady: false,
    );
    expect(find.textContaining('Yeni basamak'), findsNothing);
    expect(stale.read(sharedPreferencesProvider).getInt(TodayRankCard.lastSeenKey('u1')), 5);
  });
}
