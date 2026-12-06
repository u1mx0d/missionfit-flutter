import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/rank_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/rank/rank_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:rank_engine/rank_engine.dart' show MeasurementSource;
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-12-06';

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

Profile _profile() => const Profile(
  userId: 'u1',
  displayName: 'Alperen',
  sex: Sex.male,
  heightCm: 180,
  weightKg: 78.4,
  goal: Goal.lose,
  units: WeightUnit.kg,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Map<RankRegion, RegionRank> _regions({
  RegionRank? arms,
  int defaultScore = 520,
  int defaultChange = 12,
  int? defaultDaysSince = 2,
}) => {
  for (final r in RankRegion.values)
    r: r == RankRegion.arms && arms != null
        ? arms
        : RegionRank(
            score: TierScore.fromScore(defaultScore),
            change7d: defaultChange,
            daysSinceTrained: defaultDaysSince,
          ),
};

RankResult _buildResult({
  int generalScore = 762,
  double? body = 0.72,
  double training = 0.75,
  double diet = 0.7,
  int trainingDays28 = 9,
  int dietLoggedDays28 = 20,
  int dietOnTargetDays28 = 15,
  Map<RankRegion, RegionRank>? regions,
  RankRegion weakestRegion = RankRegion.arms,
  List<({DateTime day, int score})>? history,
  BodyFacts? latestBody,
  bool measurementStale = false,
  int? pointsToNextDivision,
  int? daysToNextDivision = 5,
}) {
  final general = TierScore.fromScore(generalScore);
  return RankResult(
    engineVersion: 1,
    general: general,
    body: body,
    training: training,
    diet: diet,
    trainingDays28: trainingDays28,
    dietLoggedDays28: dietLoggedDays28,
    dietOnTargetDays28: dietOnTargetDays28,
    regions: regions ?? _regions(),
    weakestRegion: weakestRegion,
    history:
        history ??
        [
          (day: DateTime.utc(2026, 11, 29), score: 720),
          (day: DateTime.utc(2026, 12, 6), score: generalScore),
        ],
    latestBody: latestBody,
    measurementStale: measurementStale,
    pointsToNextDivision: pointsToNextDivision ?? (100 - general.score % 100),
    daysToNextDivision: daysToNextDivision,
  );
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required RankResult result,
  List<BodyMeasurementEntry> measurements = const [],
  Size size = const Size(480, 900),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final theme = buildThemeData(
    MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
  );

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        signedInUserIdProvider.overrideWithValue('u1'),
        profileProvider.overrideWith((ref) => Stream.value(_profile())),
        bodyMeasurementsProvider.overrideWith((ref) => Stream.value(measurements)),
        rankResultProvider.overrideWith((ref) async => result),
        todayProvider.overrideWith(() => _FixedToday(const Today(date: _todayDate, minutes: 600))),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 6, 10, 0)),
      ],
      child: MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const RankScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('shows general label and next division', (t) async {
    final result = _buildResult(
      generalScore: 762,
      pointsToNextDivision: 38,
      daysToNextDivision: 5,
      latestBody: BodyFacts(
        day: DateTime.utc(2026, 12, 4),
        bodyFatPct: 16.1,
        ffmi: 20.5,
        source: MeasurementSource.tape,
      ),
    );
    await _pumpScreen(
      t,
      result: result,
      measurements: const [
        BodyMeasurementEntry(
          date: '2026-12-04',
          source: 'tape',
          waistCm: 85.0,
          neckCm: 38.0,
          bodyFatPct: 16.1,
        ),
      ],
    );

    expect(find.text('Altın II'), findsWidgets);
    expect(find.text('Bir sonraki: Altın I · 38 puan'), findsOneWidget);
    expect(find.text('≈ 5 gün'), findsOneWidget);
    expect(find.byKey(const Key('rank-measure-button')), findsOneWidget);
  });

  testWidgets('no measurement shows cap line', (t) async {
    final result = _buildResult(
      generalScore: 420,
      body: null,
      latestBody: null,
      pointsToNextDivision: 80,
      daysToNextDivision: 10,
    );
    await _pumpScreen(t, result: result);

    expect(find.text("Ölçüm yok · rankın Gümüş I'de sınırlı"), findsOneWidget);
  });

  testWidgets('empty state shows measure and first workout', (t) async {
    final result = _buildResult(
      generalScore: 0,
      body: null,
      latestBody: null,
      training: 0,
      diet: 0,
      trainingDays28: 0,
      dietLoggedDays28: 0,
      dietOnTargetDays28: 0,
      regions: _regions(defaultScore: 0, defaultChange: 0, defaultDaysSince: null),
      weakestRegion: RankRegion.chest,
      history: [(day: DateTime.utc(2026, 12, 6), score: 0)],
      pointsToNextDivision: 100,
      daysToNextDivision: null,
    );
    await _pumpScreen(t, result: result);

    expect(find.text('Ölç'), findsWidgets);
    expect(find.byKey(const Key('rank-measure-button')), findsOneWidget);
    expect(find.text('İlk antrenmanını kaydet'), findsOneWidget);
  });

  testWidgets('region row shows stale days', (t) async {
    final result = _buildResult(
      regions: _regions(
        arms: RegionRank(score: TierScore.fromScore(320), change7d: -60, daysSinceTrained: 9),
      ),
    );
    await _pumpScreen(t, result: result);

    await t.scrollUntilVisible(find.text(rankRegionNames[RankRegion.arms]!), 200);
    await t.pumpAndSettle();

    expect(find.text('Kol'), findsOneWidget);
    expect(find.text('9 gün'), findsOneWidget);
    expect(find.text('▼ 60'), findsOneWidget);
  });

  testWidgets('semantics label Genel rank Altın 2, yüzde 62', (t) async {
    final result = _buildResult(generalScore: 762);
    await _pumpScreen(t, result: result);

    expect(find.bySemanticsLabel('Genel rank Altın 2, yüzde 62'), findsOneWidget);
  });

  testWidgets('no overflow at textScale 1.3 on 360 dp', (t) async {
    final result = _buildResult(
      generalScore: 762,
      pointsToNextDivision: 38,
      daysToNextDivision: 5,
      measurementStale: true,
      latestBody: BodyFacts(
        day: DateTime.utc(2026, 9, 15),
        bodyFatPct: 16.1,
        ffmi: 20.5,
        source: MeasurementSource.tape,
      ),
      regions: _regions(
        arms: RegionRank(score: TierScore.fromScore(320), change7d: -60, daysSinceTrained: 9),
      ),
    );
    await _pumpScreen(
      t,
      result: result,
      size: const Size(360, 720),
      textScale: 1.3,
      measurements: const [
        BodyMeasurementEntry(
          date: '2026-09-15',
          source: 'tape',
          waistCm: 85.0,
          neckCm: 38.0,
          bodyFatPct: 16.1,
        ),
      ],
    );

    expect(t.takeException(), isNull);

    // Alt kısımdaki öğeler de taşma olmadan çizilmeli.
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await t.drag(scrollables.first, const Offset(0, -600));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  });
}
