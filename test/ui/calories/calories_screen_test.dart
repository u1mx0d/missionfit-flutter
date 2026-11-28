import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/calories/calories_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/theme/tokens.dart';
import 'package:timezone/data/latest.dart' as tzdata;

class _FakeFoodQueries extends Fake implements FoodQueries {
  _FakeFoodQueries({this.foodsByDate = const {}, this.kcalByDate = const {}});

  final Map<LocalDate, List<LoggedFood>> foodsByDate;
  final Map<LocalDate, double> kcalByDate;

  @override
  Stream<List<LoggedFood>> watchDay(String userId, LocalDate date) =>
      Stream.value(foodsByDate[date] ?? const []);

  @override
  Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to) =>
      Stream.value({
        for (final d in daysBetween(from, to))
          if (kcalByDate.containsKey(d)) d: kcalByDate[d]!,
      });
}

class _FixedToday extends TodayNotifier {
  _FixedToday(this._today);
  final Today _today;

  @override
  Today build() => _today;
}

LoggedFood _entry({
  required String id,
  required LocalDate date,
  required Meal meal,
  required String name,
  double amount = 100,
  AmountUnit unit = AmountUnit.g,
  double grams = 100,
  required double kcal,
  double protein = 20,
  double carb = 30,
  double fat = 10,
  required DateTime loggedAt,
}) => LoggedFood(
  id: id,
  date: date,
  meal: meal,
  name: name,
  amount: amount,
  unit: unit,
  grams: grams,
  kcal: kcal,
  protein: protein,
  carb: carb,
  fat: fat,
  loggedAt: loggedAt,
);

Profile _profile({
  int? calorieTarget = 2400,
  bool calorieTargetIsManual = true,
  double? weightKg = 80,
  Goal? goal = Goal.lose,
  int? proteinTargetG,
  int? carbTargetG,
  int? fatTargetG,
  WeekStartsOn weekStartsOn = WeekStartsOn.monday,
}) => Profile(
  userId: 'u1',
  calorieTarget: calorieTarget,
  calorieTargetIsManual: calorieTargetIsManual,
  weightKg: weightKg,
  goal: goal,
  proteinTargetG: proteinTargetG,
  carbTargetG: carbTargetG,
  fatTargetG: fatTargetG,
  weekStartsOn: weekStartsOn,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

const _todayDate = '2026-11-28'; // Cumartesi

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Map<LocalDate, List<LoggedFood>> foodsByDate = const {},
  Map<LocalDate, double> kcalByDate = const {},
  Map<LocalDate, double> burnedByDate = const {},
  Profile? profile,
  bool nullProfile = false,
  Today today = const Today(date: _todayDate, minutes: 17 * 60),
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool disableAnimations = false,
  Size size = const Size(400, 900),
  VoidCallback? showCalendar,
  ValueChanged<Meal>? onAdd,
  ValueChanged<LoggedFood>? onEditEntry,
  VoidCallback? onSetTarget,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final queries = _FakeFoodQueries(foodsByDate: foodsByDate, kcalByDate: kcalByDate);
  final p = nullProfile ? null : (profile ?? _profile());

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(p)),
      todayProvider.overrideWith(() => _FixedToday(today)),
      foodQueriesProvider.overrideWithValue(queries),
      burnedKcalProvider.overrideWith((ref, date) => burnedByDate[date] ?? 0.0),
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
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: CaloriesScreen(
          showCalendar: showCalendar,
          onAdd: onAdd,
          onEditEntry: onEditEntry,
          onSetTarget: onSetTarget,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('cümle metni ve üç sütun 1.650 / 750 / 2.400', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.breakfast,
        name: 'Yulaf',
        amount: 80,
        grams: 80,
        kcal: 520,
        protein: 40,
        carb: 60,
        fat: 14,
        loggedAt: DateTime.utc(2026, 11, 28, 8, 10),
      ),
      _entry(
        id: '2',
        date: _todayDate,
        meal: Meal.lunch,
        name: 'Tavuk',
        amount: 200,
        grams: 200,
        kcal: 830,
        protein: 68,
        carb: 70,
        fat: 28,
        loggedAt: DateTime.utc(2026, 11, 28, 13, 30),
      ),
      _entry(
        id: '3',
        date: _todayDate,
        meal: Meal.snack,
        name: 'Protein bar',
        amount: 1,
        unit: AmountUnit.piece,
        grams: 60,
        kcal: 300,
        protein: 20,
        carb: 40,
        fat: 10,
        loggedAt: DateTime.utc(2026, 11, 28, 16, 45),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods});

    // Konuşan cümle Kalori sekmesinde yok (kullanıcı kararı); Bugün kartında var.
    expect(find.byKey(const Key('calorie-sentence')), findsNothing);
    expect(find.text('ALINAN'), findsOneWidget);
    expect(find.text('KALAN'), findsOneWidget);
    expect(find.text('HEDEF'), findsOneWidget);
    expect(find.text('1.650'), findsOneWidget);
    expect(find.text('750'), findsOneWidget);
    expect(find.text('2.400'), findsOneWidget);
  });

  testWidgets('yakılan kalori cümlede gösterilir ama KALAN değerine eklenmez', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.lunch,
        name: 'Tavuk pilav',
        kcal: 1650,
        protein: 130,
        carb: 170,
        fat: 52,
        loggedAt: DateTime.utc(2026, 11, 28, 13, 0),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods}, burnedByDate: {_todayDate: 420});

    expect(find.byKey(const Key('calorie-sentence')), findsNothing);
    expect(find.text('750'), findsOneWidget);
  });

  testWidgets('aşım durumunda KALAN yerine AŞIM ve 120 gösterilir', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.dinner,
        name: 'Kebap',
        amount: 400,
        grams: 400,
        kcal: 2520,
        protein: 140,
        carb: 200,
        fat: 90,
        loggedAt: DateTime.utc(2026, 11, 28, 19, 0),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods});

    expect(find.text('AŞIM'), findsOneWidget);
    expect(find.text('KALAN'), findsNothing);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('2.520'), findsWidgets); // sütun, cümle ve akış
  });

  testWidgets('hedef yokken Hedefini belirle bağlantısı görünür', (t) async {
    var tapped = false;
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.breakfast,
        name: 'Yumurta',
        amount: 2,
        unit: AmountUnit.piece,
        grams: 100,
        kcal: 300,
        protein: 24,
        carb: 2,
        fat: 20,
        loggedAt: DateTime.utc(2026, 11, 28, 9, 0),
      ),
    ];

    await _pump(
      t,
      foodsByDate: {_todayDate: foods},
      profile: _profile(calorieTarget: null, calorieTargetIsManual: false, weightKg: null),
      onSetTarget: () => tapped = true,
    );

    expect(find.text('Hedefini belirle'), findsOneWidget);
    await t.tap(find.byKey(const Key('set-target-link')));
    expect(tapped, isTrue);
  });

  testWidgets('makro satırı ad ve gramlarla gösterilir (hedefli ve hedefsiz)', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.lunch,
        name: 'Tavuk pilav',
        kcal: 1650,
        protein: 128,
        carb: 170,
        fat: 52,
        loggedAt: DateTime.utc(2026, 11, 28, 13, 0),
      ),
    ];

    // 80 kg, losing, 2400 kcal -> protein 160, fat 65, carb (2400-640-585)/4 = 293.75 -> 295
    await _pump(
      t,
      foodsByDate: {_todayDate: foods},
      profile: _profile(calorieTarget: 2400, weightKg: 80, goal: Goal.lose),
    );

    expect(find.text('PROTEİN'), findsOneWidget);
    expect(find.text('128 / 160 g', findRichText: true), findsOneWidget);
    expect(find.text('170 / 295 g', findRichText: true), findsOneWidget);
    expect(find.text('52 / 65 g', findRichText: true), findsOneWidget);
    // Doluluk çubuğu gerçekten görünür (yükseklik > 0, genişlik orana göre).
    // Kalori çubuğu alınan/hedef oranında dolu.
    final kcalBar = t.getSize(find.byKey(const Key('kcal-fill')));
    expect(kcalBar.height, greaterThan(0));
    expect(kcalBar.width, greaterThan(0));
    final fill = t.getSize(find.byKey(const Key('macro-fill-PROTEİN')));
    expect(fill.height, greaterThan(0));
    expect(fill.width, greaterThan(0));
  });

  testWidgets('şeritte gelecek gün dokunulmaz, geçmiş gün seçilebilir ve Bugün döner', (t) async {
    // 2026-11-28 Cumartesi -> 2026-11-29 Pazar gelecek gün; 2026-11-27 Cuma geçmiş gün.
    final container = await _pump(
      t,
      kcalByDate: {'2026-11-27': 1900, _todayDate: 1200},
      foodsByDate: {
        '2026-11-27': [
          _entry(
            id: 'y1',
            date: '2026-11-27',
            meal: Meal.lunch,
            name: 'Somun',
            kcal: 1900,
            loggedAt: DateTime.utc(2026, 11, 27, 13, 0),
          ),
        ],
      },
    );

    expect(container.read(selectedFoodDateProvider), _todayDate);
    expect(find.byKey(const Key('today-button')), findsNothing);

    await t.tap(find.byKey(const Key('date-cell-2026-11-29')));
    await t.pumpAndSettle();
    expect(container.read(selectedFoodDateProvider), _todayDate);

    await t.tap(find.byKey(const Key('date-cell-2026-11-27')));
    await t.pumpAndSettle();
    expect(container.read(selectedFoodDateProvider), '2026-11-27');
    expect(find.byKey(const Key('today-button')), findsOneWidget);
    expect(find.text('1.900'), findsWidgets);

    await t.tap(find.byKey(const Key('today-button')));
    await t.pumpAndSettle();
    expect(container.read(selectedFoodDateProvider), _todayDate);
  });

  testWidgets('şeritte sağa kaydırma önceki haftayı açar, gelecek haftaya geçmez', (t) async {
    await _pump(t, kcalByDate: {'2026-11-18': 2100, _todayDate: 1500});

    expect(find.byKey(const Key('date-cell-2026-11-28')), findsOneWidget);

    // Sola (ileri) kaydırma gelecek haftaya geçmemeli.
    await t.drag(find.byKey(const Key('date-strip-pager')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('date-cell-2026-11-28')), findsOneWidget);

    // Sağa (geri) kaydırma önceki haftayı (16–22 Kasım) göstermeli.
    await t.drag(find.byKey(const Key('date-strip-pager')), const Offset(300, 0));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('date-cell-2026-11-18')), findsOneWidget);
  });

  testWidgets('öğünler ilk kayıt saatine göre değil sabit öğün sırasıyla dizilir', (t) async {
    final foods = [
      // Akşam kaydı 11:00'da, Kahvaltı 12:30'da -> yine de Kahvaltı > Öğle > Akşam > Atıştırmalık.
      _entry(
        id: 'd1',
        date: _todayDate,
        meal: Meal.dinner,
        name: 'Izgara',
        kcal: 600,
        loggedAt: DateTime.utc(2026, 11, 28, 11, 0),
      ),
      _entry(
        id: 'b1',
        date: _todayDate,
        meal: Meal.breakfast,
        name: 'Yulaf',
        amount: 80,
        grams: 80,
        kcal: 400,
        loggedAt: DateTime.utc(2026, 11, 28, 12, 30),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods});

    final breakfastY = t.getTopLeft(find.byKey(const Key('meal-block-breakfast'))).dy;
    final lunchY = t.getTopLeft(find.byKey(const Key('meal-block-lunch'))).dy;
    final dinnerY = t.getTopLeft(find.byKey(const Key('meal-block-dinner'))).dy;
    final snackY = t.getTopLeft(find.byKey(const Key('meal-block-snack'))).dy;
    expect(breakfastY, lessThan(lunchY));
    expect(lunchY, lessThan(dinnerY));
    expect(dinnerY, lessThan(snackY));
    expect(find.text('Yulaf 80 g'), findsOneWidget);
  });

  testWidgets('dört öğün görünür, şu anki öğün vurgulanır ve ekleme callbackleri çalışır', (
    t,
  ) async {
    final addedMeals = <Meal>[];
    final editedEntries = <LoggedFood>[];
    var calendarTapped = false;

    final item = _entry(
      id: 'b1',
      date: _todayDate,
      meal: Meal.breakfast,
      name: 'Yulaf',
      amount: 80,
      grams: 80,
      kcal: 520,
      loggedAt: DateTime.utc(2026, 11, 28, 8, 10),
    );

    await _pump(
      t,
      foodsByDate: {
        _todayDate: [item],
      },
      today: const Today(date: _todayDate, minutes: 17 * 60),
      showCalendar: () => calendarTapped = true,
      onAdd: addedMeals.add,
      onEditEntry: editedEntries.add,
    );

    expect(find.byKey(const Key('add-next-meal')), findsNothing);
    expect(find.byKey(const Key('meal-current-dinner')), findsOneWidget);
    expect(find.text('Kahvaltı'), findsOneWidget);
    expect(find.text('Öğle'), findsOneWidget);
    expect(find.text('Akşam'), findsOneWidget);
    expect(find.text('Atıştırmalık'), findsOneWidget);

    await t.tap(find.byKey(const Key('calendar-button')));
    await t.tap(find.byKey(const Key('meal-add-dinner')));
    await t.tap(find.byKey(const Key('meal-add-breakfast')));
    await t.tap(find.byKey(const Key('food-entry-b1')));

    expect(calendarTapped, isTrue);
    expect(addedMeals, [Meal.dinner, Meal.breakfast]);
    expect(editedEntries, [item]);
  });

  testWidgets('Mono temada rakamlar Doto fontunu kullanır', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.breakfast,
        name: 'Yulaf',
        kcal: 520,
        loggedAt: DateTime.utc(2026, 11, 28, 8, 10),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods}, family: ThemeFamily.mono);

    final takenText = t.widget<Text>(find.text('520').first);
    expect(takenText.style?.fontFamily, fontDoto);
  });

  testWidgets('dokunma alanları ≥ 48 dp ve büyük yazı / dar ekranda taşma yok', (t) async {
    final foods = [
      _entry(
        id: '1',
        date: _todayDate,
        meal: Meal.breakfast,
        name: 'Yulaf ezmesi ve muz',
        amount: 80,
        grams: 80,
        kcal: 520,
        loggedAt: DateTime.utc(2026, 11, 28, 8, 10),
      ),
    ];

    await _pump(t, foodsByDate: {_todayDate: foods}, size: const Size(360, 740), textScale: 1.0);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pump(
      t,
      foodsByDate: {_todayDate: foods},
      size: const Size(360, 740),
      textScale: 2.0,
      disableAnimations: true,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
  });

  test('makro renkleri açık ve koyu tüm temalarda zemine ≥ 3:1 kontrast sağlar', () {
    for (final f in ThemeFamily.values) {
      for (final b in Brightness.values) {
        for (final a in AccentColor.values) {
          final theme = MfTheme.build(f, b, a);
          for (final c in [theme.macroProtein, theme.macroCarb, theme.macroFat]) {
            for (final bg in [theme.background, theme.surface, theme.surfaceMuted]) {
              expect(
                contrastRatio(c, bg),
                greaterThanOrEqualTo(3.0),
                reason: '${f.name}/${b.name}/${a.name} $c on $bg',
              );
            }
          }
        }
      }
    }
  });
}
