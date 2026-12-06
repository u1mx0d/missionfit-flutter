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
import 'package:missionfit/ui/today/weigh_in_sheet.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _todayDate = '2026-12-05';

class _FakeWeightRepository extends Fake implements WeightRepository {
  final List<({LocalDate date, double kg})> logged = [];

  @override
  Future<void> log(LocalDate date, double kg, {Profile Function(Profile)? profileChange}) async {
    logged.add((date: date, kg: kg));
  }
}

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

Profile _profile({WeightUnit units = WeightUnit.kg, double? weightKg = 81.0}) => Profile(
  userId: 'u1',
  displayName: 'Alperen',
  weightKg: weightKg,
  goal: Goal.lose,
  units: units,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<_FakeWeightRepository> _openSheet(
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
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showWeighInSheet(context),
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Aç'));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('sheet prefills last weight', (t) async {
    await _openSheet(
      t,
      profile: _profile(weightKg: 81.0),
      entries: const [
        WeightEntry(date: '2026-12-01', kg: 80.0),
        WeightEntry(date: '2026-12-04', kg: 78.4),
      ],
    );
    expect(find.text('Tartıl'), findsOneWidget);
    expect(find.text('78,4'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);

    // Kayıt yoksa profil kilosuyla dolar.
    await _openSheet(t, profile: _profile(weightKg: 75.5), entries: const []);
    expect(find.text('75,5'), findsOneWidget);

    // İkisi de yoksa 70 kg ile dolar.
    await _openSheet(t, profile: _profile(weightKg: null), entries: const []);
    expect(find.text('70'), findsOneWidget);
  });

  testWidgets('sheet saves kg from lb', (t) async {
    final repo = await _openSheet(
      t,
      profile: _profile(units: WeightUnit.lb, weightKg: 80.0),
      entries: const [WeightEntry(date: '2026-12-04', kg: 80.0)],
    );

    expect(find.text('176,4'), findsOneWidget);
    expect(find.text('lb'), findsOneWidget);

    // lb adımı 0,2
    await t.tap(find.byKey(const Key('weigh-in-plus')));
    await t.pump();
    expect(find.text('176,6'), findsOneWidget);

    // Dün çipini seç ve kaydet → dünün tarihi ve kg karşılığı yazılır.
    await t.tap(find.byKey(const Key('weigh-in-date-yesterday')));
    await t.pump();
    await t.tap(find.byKey(const Key('weigh-in-save')));
    await t.pumpAndSettle();

    expect(repo.logged, hasLength(1));
    expect(repo.logged.single.date, '2026-12-04');
    expect(repo.logged.single.kg, closeTo(lbToKg(176.6), 1e-9));
    expect(find.text('Tartıl'), findsNothing);
  });

  testWidgets('lb value survives save round trip', (t) async {
    // 160,0 lb → 72,57 kg (depo 2 ondalık saklar) → yine 160,0 lb görünmeli.
    final repo = await _openSheet(
      t,
      profile: _profile(units: WeightUnit.lb, weightKg: lbToKg(160)),
      entries: const [],
    );
    expect(find.text('160'), findsOneWidget);
    await t.tap(find.byKey(const Key('weigh-in-save')));
    await t.pumpAndSettle();
    final storedKg = (repo.logged.single.kg * 100).round() / 100;
    expect(fromKg(storedKg, WeightUnit.lb), 160.0);
  });

  testWidgets('sheet blocks out of range', (t) async {
    final repo = await _openSheet(t, entries: const [WeightEntry(date: '2026-12-04', kg: 78.4)]);

    await t.tap(find.byKey(const Key('weigh-in-value-tap')));
    await t.pumpAndSettle();

    final input = find.byKey(const Key('weigh-in-input'));
    expect(input, findsOneWidget);

    await t.enterText(input, '25');
    await t.pump();
    var saveBtn = t.widget<FilledButton>(find.byKey(const Key('weigh-in-save')));
    expect(saveBtn.onPressed, isNull);
    expect(find.text('Kilo 30–300 kg arasında olmalı.'), findsOneWidget);

    await t.enterText(input, '301');
    await t.pump();
    saveBtn = t.widget<FilledButton>(find.byKey(const Key('weigh-in-save')));
    expect(saveBtn.onPressed, isNull);

    await t.enterText(input, '76,2');
    await t.pump();
    saveBtn = t.widget<FilledButton>(find.byKey(const Key('weigh-in-save')));
    expect(saveBtn.onPressed, isNotNull);
    expect(find.text('Kilo 30–300 kg arasında olmalı.'), findsNothing);

    await t.tap(find.byKey(const Key('weigh-in-save')));
    await t.pumpAndSettle();

    expect(repo.logged, [(date: _todayDate, kg: 76.2)]);
  });
}
