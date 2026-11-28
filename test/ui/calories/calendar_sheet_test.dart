import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/calories/calendar_sheet.dart';
import 'package:missionfit/ui/calories/calories_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/theme/tokens.dart';
import 'package:timezone/data/latest.dart' as tzdata;

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries({this.kcalByDate = const {}});

  final Map<LocalDate, double> kcalByDate;

  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) => Stream.value(const []);

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) =>
      Stream.value({
        for (final d in daysBetween(from, to))
          if (kcalByDate.containsKey(d)) d: kcalByDate[d]!,
      });

  @override
  Future<Map<LocalDate, double>> kcalByDay(String userId, LocalDate from, LocalDate to) async => {
    for (final d in daysBetween(from, to))
      if (kcalByDate.containsKey(d)) d: kcalByDate[d]!,
  };
}

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

Profile _profile({WeekStartsOn weekStartsOn = WeekStartsOn.monday}) => Profile(
  userId: 'u1',
  calorieTarget: 2400,
  calorieTargetIsManual: true,
  weightKg: 80,
  goal: Goal.lose,
  weekStartsOn: weekStartsOn,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

const _todayDate = '2026-11-28'; // Cumartesi

Future<ProviderContainer> _pumpAndOpenCalendar(
  WidgetTester tester, {
  Map<LocalDate, double> kcalByDate = const {},
  WeekStartsOn weekStartsOn = WeekStartsOn.monday,
  Today today = const Today(date: _todayDate, minutes: 17 * 60),
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final queries = _FakeFoodQueries(kcalByDate: kcalByDate);
  final p = _profile(weekStartsOn: weekStartsOn);

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(p)),
      todayProvider.overrideWith(() => _FixedToday(today)),
      foodQueriesProvider.overrideWithValue(queries),
      burnedKcalProvider.overrideWith((ref, _) => 0.0),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildThemeData(
          MfTheme.build(
            family,
            brightness,
            family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const CaloriesScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('calendar-button')));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('gelecek gün pasiftir ve dokunulunca tarih değişmez', (t) async {
    final container = await _pumpAndOpenCalendar(t);

    expect(find.byType(CalendarSheet), findsOneWidget);
    expect(find.text('Kasım 2026'), findsOneWidget);
    expect(container.read(selectedFoodDateProvider), _todayDate);

    final futureFinder = find.byKey(const Key('calendar-day-2026-11-29'));
    expect(futureFinder, findsOneWidget);
    expect(t.widget<InkWell>(futureFinder).onTap, isNull);

    await t.tap(futureFinder);
    await t.pumpAndSettle();

    expect(container.read(selectedFoodDateProvider), _todayDate);
    expect(find.byType(CalendarSheet), findsOneWidget);
  });

  testWidgets('geçmiş gün seçimi tarihi değiştirir, pencereyi kapatır ve şeridi kaydırır', (
    t,
  ) async {
    final container = await _pumpAndOpenCalendar(t);

    await t.tap(find.byKey(const Key('calendar-day-2026-11-18')));
    await t.pumpAndSettle();

    expect(container.read(selectedFoodDateProvider), '2026-11-18');
    expect(find.byType(CalendarSheet), findsNothing);
    // Şerit 16–22 Kasım haftasına gider.
    expect(find.byKey(const Key('date-cell-2026-11-18')), findsOneWidget);
  });

  testWidgets('kayıtlı günlerin altında nokta görünür, boş ve gelecek günlerde görünmez', (
    t,
  ) async {
    await _pumpAndOpenCalendar(
      t,
      kcalByDate: {
        '2026-11-10': 1850,
        _todayDate: 1200,
        '2026-11-29': 500, // gelecek gün nokta göstermemeli
      },
    );

    expect(find.byKey(const Key('calendar-dot-2026-11-10')), findsOneWidget);
    expect(find.byKey(const Key('calendar-dot-2026-11-28')), findsOneWidget);
    expect(find.byKey(const Key('calendar-dot-2026-11-11')), findsNothing);
    expect(find.byKey(const Key('calendar-dot-2026-11-29')), findsNothing);
  });

  testWidgets('sonraki ay oku bu ayda pasif, önceki ayda etkindir', (t) async {
    await _pumpAndOpenCalendar(t, kcalByDate: {'2026-10-25': 2100});

    final nextBtnFinder = find.byKey(const Key('calendar-next-month'));
    expect(t.widget<IconButton>(nextBtnFinder).onPressed, isNull);

    await t.tap(nextBtnFinder);
    await t.pumpAndSettle();
    expect(find.text('Kasım 2026'), findsOneWidget);

    await t.tap(find.byKey(const Key('calendar-prev-month')));
    await t.pumpAndSettle();
    expect(find.text('Ekim 2026'), findsOneWidget);
    expect(find.byKey(const Key('calendar-dot-2026-10-25')), findsOneWidget);
    expect(t.widget<IconButton>(nextBtnFinder).onPressed, isNotNull);

    await t.tap(nextBtnFinder);
    await t.pumpAndSettle();
    expect(find.text('Kasım 2026'), findsOneWidget);
    expect(t.widget<IconButton>(nextBtnFinder).onPressed, isNull);
  });

  testWidgets('pazar başlangıçlı haftada sütunlar Pz..Ct olur ve 1 Kasım ilk sütuna gelir', (
    t,
  ) async {
    // 2026-11-01 Pazar.
    await _pumpAndOpenCalendar(t, weekStartsOn: WeekStartsOn.sunday);

    final firstHeader = t.widget<Text>(find.byKey(const Key('calendar-weekday-0')));
    final lastHeader = t.widget<Text>(find.byKey(const Key('calendar-weekday-6')));
    expect(firstHeader.data, 'Pz');
    expect(lastHeader.data, 'Ct');

    final headerX = t.getCenter(find.byKey(const Key('calendar-weekday-0'))).dx;
    final nov1X = t.getCenter(find.byKey(const Key('calendar-day-2026-11-01'))).dx;
    expect((nov1X - headerX).abs(), lessThan(1.0));
  });

  testWidgets('bugün çerçeveli, seçili gün vurgu dolgulu ve Mono rakamları Doto fontudur', (
    t,
  ) async {
    await _pumpAndOpenCalendar(t, family: ThemeFamily.mono);

    final theme = MfTheme.build(ThemeFamily.mono, Brightness.dark, AccentColor.kirmizi);

    // İlk açılışta bugün seçili -> vurgu dolgulu.
    final todayCircle = t.widget<Container>(find.byKey(const Key('calendar-circle-2026-11-28')));
    final todayDec = todayCircle.decoration! as BoxDecoration;
    expect(todayDec.color, theme.accent);

    // Geçmiş bir günü seçip takvimi tekrar açınca bugün çerçeveli, seçili gün dolgulu olur.
    await t.tap(find.byKey(const Key('calendar-day-2026-11-18')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('calendar-button')));
    await t.pumpAndSettle();

    final borderedToday = t.widget<Container>(find.byKey(const Key('calendar-circle-2026-11-28')));
    final borderedDec = borderedToday.decoration! as BoxDecoration;
    expect(borderedDec.color, isNull);
    expect(borderedDec.border, isNotNull);

    final selectedCircle = t.widget<Container>(find.byKey(const Key('calendar-circle-2026-11-18')));
    final selectedDec = selectedCircle.decoration! as BoxDecoration;
    expect(selectedDec.color, theme.accent);

    final dayText = t.widget<Text>(
      find.descendant(of: find.byType(CalendarSheet), matching: find.text('18')),
    );
    expect(dayText.style?.fontFamily, fontDoto);
  });

  testWidgets('dokunma alanları >= 48 dp ve büyük yazıda dar ekranda taşma yok', (t) async {
    await _pumpAndOpenCalendar(t, size: const Size(360, 740), textScale: 1.0);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pumpAndOpenCalendar(
      t,
      size: const Size(360, 740),
      textScale: 2.0,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
  });
}
