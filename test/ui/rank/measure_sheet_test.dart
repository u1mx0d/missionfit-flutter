import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/rank_providers.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/rank/measure_sheet.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const _uid = '00000000-0000-0000-0000-000000000001';
const _todayDate = '2026-12-06';

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

/// Bellek içi ölçüm deposu: drift akışları sahte zamanda yayın yapmadığı için gerçek
/// veritabanı yerine kullanılır (tartı penceresi testleriyle aynı yaklaşım).
class _FakeMeasurements implements MeasurementRepository {
  final rows = <BodyMeasurementEntry>[];
  final _changes = StreamController<List<BodyMeasurementEntry>>.broadcast();

  void _emit() => _changes.add(List.of(rows));

  @override
  Future<void> logTape(
    LocalDate date, {
    required double waistCm,
    required double neckCm,
    double? hipCm,
    required double bodyFatPct,
  }) async {
    rows.removeWhere((r) => r.date == date && r.source == 'tape');
    rows.add(
      BodyMeasurementEntry(
        date: date,
        source: 'tape',
        waistCm: waistCm,
        neckCm: neckCm,
        hipCm: hipCm,
        bodyFatPct: bodyFatPct,
      ),
    );
    _emit();
  }

  @override
  Future<BodyMeasurementEntry?> delete(LocalDate date, {String source = 'tape'}) async {
    final i = rows.indexWhere((r) => r.date == date && r.source == source);
    if (i < 0) return null;
    final removed = rows.removeAt(i);
    _emit();
    return removed;
  }

  @override
  Future<void> restore(BodyMeasurementEntry e) async {
    rows.add(e);
    _emit();
  }

  @override
  Stream<List<BodyMeasurementEntry>> watchAll() async* {
    yield List.of(rows);
    yield* _changes.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Profile _profile({
  Sex? sex = Sex.male,
  double? heightCm = 180.0,
  WeightUnit units = WeightUnit.kg,
}) => Profile(
  userId: _uid,
  displayName: 'Alperen',
  sex: sex,
  heightCm: heightCm,
  weightKg: 80.0,
  goal: Goal.lose,
  units: units,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

Future<_FakeMeasurements> _openSheet(
  WidgetTester tester, {
  Profile? profile,
  Today today = const Today(date: _todayDate, minutes: 10 * 60),
}) async {
  tester.view.physicalSize = const Size(480, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final repo = _FakeMeasurements();

  final theme = buildThemeData(
    MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
  );

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        measurementRepositoryProvider.overrideWithValue(repo),
        bodyMeasurementsProvider.overrideWith((ref) => repo.watchAll()),
        signedInUserIdProvider.overrideWithValue(_uid),
        profileProvider.overrideWith((ref) => Stream.value(profile ?? _profile())),
        todayProvider.overrideWith(() => _FixedToday(today)),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 6, 10, 0)),
      ],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showMeasureSheet(context),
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

  testWidgets('measure sheet saves tape measurement', (t) async {
    final repo = await _openSheet(t, profile: _profile(sex: Sex.male, heightCm: 180));

    await t.enterText(find.byKey(const Key('measure-waist')), '85');
    await t.pump();
    await t.enterText(find.byKey(const Key('measure-neck')), '38');
    await t.pump();

    await t.tap(find.byKey(const Key('measure-save')));
    await t.pumpAndSettle();

    final rows = repo.rows;
    expect(rows, hasLength(1));
    expect(rows.single.source, 'tape');
    expect(rows.single.date, _todayDate);
    expect(rows.single.waistCm, 85.0);
    expect(rows.single.neckCm, 38.0);
    expect(rows.single.hipCm, isNull);
    expect(rows.single.bodyFatPct, 16.1);
  });

  testWidgets('female needs hip', (t) async {
    final repo = await _openSheet(t, profile: _profile(sex: Sex.female, heightCm: 165));

    expect(find.byKey(const Key('measure-hip')), findsOneWidget);

    await t.enterText(find.byKey(const Key('measure-waist')), '75');
    await t.pump();
    await t.enterText(find.byKey(const Key('measure-neck')), '33');
    await t.pump();

    await t.tap(find.byKey(const Key('measure-save')));
    await t.pumpAndSettle();

    expect(find.text('Kalça ölçüsünü gir'), findsOneWidget);
    expect(repo.rows, isEmpty);
  });

  testWidgets('inch round trip', (t) async {
    final repo = await _openSheet(
      t,
      profile: _profile(sex: Sex.male, heightCm: 180, units: WeightUnit.lb),
    );

    await t.enterText(find.byKey(const Key('measure-waist')), '32');
    await t.pump();
    await t.enterText(find.byKey(const Key('measure-neck')), '15');
    await t.pump();

    await t.tap(find.byKey(const Key('measure-save')));
    await t.pumpAndSettle();

    final rows = repo.rows;
    expect(rows, hasLength(1));
    expect(rows.single.waistCm, closeTo(81.28, 0.01));

    // Pencereyi yeniden açınca bel alanında "32,0" görünmeli.
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();

    expect(
      find.descendant(of: find.byKey(const Key('measure-waist')), matching: find.text('32,0')),
      findsOneWidget,
    );
  });

  testWidgets('invalid measurements show check message', (t) async {
    final repo = await _openSheet(t, profile: _profile(sex: Sex.male, heightCm: 180));

    await t.enterText(find.byKey(const Key('measure-waist')), '38');
    await t.pump();
    await t.enterText(find.byKey(const Key('measure-neck')), '40');
    await t.pump();

    await t.tap(find.byKey(const Key('measure-save')));
    await t.pumpAndSettle();

    expect(find.text('Ölçüleri kontrol et'), findsOneWidget);
    expect(repo.rows, isEmpty);
  });

  testWidgets('sheet without height shows profile prompt', (t) async {
    await _openSheet(t, profile: _profile(sex: null, heightCm: null));

    expect(find.text('Önce boyunu ve cinsiyetini gir'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
          (w) => w is FilledButton || w is OutlinedButton || w is TextButton,
        ),
      ),
      findsAtLeastNWidgets(1),
    );
    expect(find.byKey(const Key('measure-waist')), findsNothing);
  });
}
