import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/today/today_weight_card.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-12-05';

class _FakeWeightRepository extends Fake implements WeightRepository {
  final List<({LocalDate date, double kg})> logged = [];
  final List<LocalDate> deleted = [];
  WeightEntry? deleteResult;

  @override
  Future<void> log(LocalDate date, double kg, {Profile Function(Profile)? profileChange}) async {
    logged.add((date: date, kg: kg));
  }

  @override
  Future<WeightEntry?> delete(LocalDate date) async {
    deleted.add(date);
    return deleteResult;
  }
}

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

Profile _profile({
  WeightUnit units = WeightUnit.kg,
  double? weightKg = 78.4,
  Goal? goal = Goal.lose,
}) => Profile(
  userId: 'u1',
  displayName: 'Alperen',
  weightKg: weightKg,
  goal: goal,
  units: units,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<_FakeWeightRepository> _pumpCard(
  WidgetTester tester, {
  Profile? profile,
  List<WeightEntry> entries = const [],
  Today today = const Today(date: _todayDate, minutes: 10 * 60),
}) async {
  tester.view.physicalSize = const Size(480, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final repo = _FakeWeightRepository();
  final theme = buildThemeData(
    MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
  );

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        signedInUserIdProvider.overrideWithValue('u1'),
        profileProvider.overrideWith((ref) => Stream.value(profile ?? _profile())),
        weightEntriesProvider.overrideWith((ref) => Stream.value(entries)),
        weightRepositoryProvider.overrideWithValue(repo),
        todayProvider.overrideWith(() => _FixedToday(today)),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 10, 0)),
      ],
      child: MaterialApp(
        theme: theme,
        home: const Scaffold(
          body: SingleChildScrollView(padding: EdgeInsets.all(16), child: TodayWeightCard()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('card shows chart with 4+ weeks', (t) async {
    await _pumpCard(
      t,
      entries: const [
        WeightEntry(date: '2026-11-04', kg: 79.6),
        WeightEntry(date: '2026-11-11', kg: 79.2),
        WeightEntry(date: '2026-11-18', kg: 79.0),
        WeightEntry(date: '2026-11-25', kg: 78.8),
        WeightEntry(date: '2026-12-05', kg: 78.4),
      ],
    );

    expect(find.text('78,4'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('30 günde \u22121,2 kg · doğru yönde'), findsOneWidget);
    expect(find.byKey(const Key('weight-chart')), findsOneWidget);
    expect(find.bySemanticsLabel("12 haftada 79,6 kg'dan 78,4 kg'a"), findsOneWidget);
    expect(find.text('Grafik için en az 4 hafta tartı gerekiyor.'), findsNothing);
  });

  testWidgets('card shows hint with 2 weeks', (t) async {
    await _pumpCard(
      t,
      entries: const [
        WeightEntry(date: '2026-11-25', kg: 79.0),
        WeightEntry(date: '2026-12-05', kg: 78.5),
      ],
    );

    expect(find.text('78,5'), findsOneWidget);
    expect(find.text('30 günde \u22120,5 kg · doğru yönde'), findsOneWidget);
    expect(find.text('Grafik için en az 4 hafta tartı gerekiyor.'), findsOneWidget);
    expect(find.byKey(const Key('weight-chart')), findsNothing);
  });

  testWidgets('card empty state opens sheet', (t) async {
    await _pumpCard(t, profile: _profile(weightKg: 74.0), entries: const []);

    expect(find.text('Haftada bir tartıl, gidişatını burada gör.'), findsOneWidget);
    expect(find.byKey(const Key('weight-chart')), findsNothing);
    expect(find.text('74'), findsNothing);

    await t.tap(find.byKey(const Key('today-weigh-in-button')));
    await t.pumpAndSettle();

    expect(find.text('Tartıl'), findsWidgets);
    expect(find.text('74'), findsOneWidget);
  });

  testWidgets('trend in lb', (t) async {
    await _pumpCard(
      t,
      profile: _profile(units: WeightUnit.lb, goal: Goal.lose),
      entries: const [
        WeightEntry(date: '2026-11-04', kg: 79.6),
        WeightEntry(date: '2026-12-05', kg: 78.4),
      ],
    );

    expect(find.text('172,8'), findsOneWidget);
    expect(find.text('lb'), findsOneWidget);
    expect(find.text('30 günde \u22122,6 lb · doğru yönde'), findsOneWidget);
  });

  testWidgets('long press delete and undo', (t) async {
    final repo = await _pumpCard(
      t,
      entries: const [
        WeightEntry(date: '2026-12-01', kg: 79.0),
        WeightEntry(date: '2026-12-05', kg: 78.4),
      ],
    );
    repo.deleteResult = const WeightEntry(date: '2026-12-05', kg: 78.4);

    await t.longPress(find.text('78,4'));
    await t.pumpAndSettle();

    expect(find.text('Bugünkü kaydını sil'), findsOneWidget);
    await t.tap(find.text('Bugünkü kaydını sil'));
    await t.pumpAndSettle();

    expect(repo.deleted, [_todayDate]);
    expect(find.text('Tartı silindi'), findsOneWidget);
    expect(find.text('Geri al'), findsOneWidget);

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();

    expect(repo.logged, [(date: _todayDate, kg: 78.4)]);

    // Bugünden eski en yeni kayıtta "d MMMM kaydını sil" yazar.
    await _pumpCard(t, entries: const [WeightEntry(date: '2026-12-03', kg: 79.2)]);
    await t.longPress(find.text('79,2'));
    await t.pumpAndSettle();
    expect(find.text('3 Aralık kaydını sil'), findsOneWidget);
  });

  testWidgets('card deletes newest even if future dated', (t) async {
    const tomorrowDate = '2026-12-06';
    final repo = await _pumpCard(
      t,
      entries: const [
        WeightEntry(date: _todayDate, kg: 78.4),
        WeightEntry(date: tomorrowDate, kg: 77.9),
      ],
    );
    repo.deleteResult = const WeightEntry(date: tomorrowDate, kg: 77.9);

    await t.longPress(find.byKey(const Key('today-weight-latest')));
    await t.pumpAndSettle();

    expect(find.text('6 Aralık kaydını sil'), findsOneWidget);
    await t.tap(find.byKey(const Key('weigh-in-delete-confirm')));
    await t.pumpAndSettle();

    expect(repo.deleted, [tomorrowDate]);
  });
}
