import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/profile/nutrition_goals_screen.dart';
import 'package:missionfit/ui/profile/profile_routes.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

class _FakeNotificationService extends Fake implements NotificationService {
  @override
  Future<PermissionState> permission() async => PermissionState.granted;
}

Profile _profile({
  int? calorieTarget = 2400,
  bool calorieTargetIsManual = true,
  double? weightKg = 80,
  Goal? goal = Goal.maintain,
  int? proteinTargetG,
  int? carbTargetG,
  int? fatTargetG,
}) => Profile(
  userId: 'u1',
  displayName: 'Alperen',
  weightKg: weightKg,
  goal: goal,
  calorieTarget: calorieTarget,
  calorieTargetIsManual: calorieTargetIsManual,
  proteinTargetG: proteinTargetG,
  carbTargetG: carbTargetG,
  fatTargetG: fatTargetG,
  weekStartsOn: WeekStartsOn.monday,
  timezone: 'UTC',
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

class _TestEnv {
  _TestEnv(this.initial) : current = initial;
  final Profile initial;
  Profile current;
  final List<Profile> saved = [];
  final StreamController<Profile?> _controller = StreamController<Profile?>.broadcast();

  Stream<Profile?> watch() async* {
    yield current;
    await for (final p in _controller.stream) {
      yield p;
    }
  }

  Future<void> update(Profile Function(Profile) change) async {
    current = change(current);
    saved.add(current);
    if (!_controller.isClosed) _controller.add(current);
  }

  void dispose() => _controller.close();
}

Future<_TestEnv> _pumpScreen(
  WidgetTester tester, {
  Profile? profile,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  Size size = const Size(400, 900),
  VoidCallback? onEditCalories,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final env = _TestEnv(profile ?? _profile());
  addTearDown(env.dispose);

  final container = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => env.watch()),
      profileUpdaterProvider.overrideWithValue(env.update),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 28, 12, 0)),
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
        home: NutritionGoalsScreen(onEditCalories: onEditCalories),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return env;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('yalnız protein girilir → karb/yağ null kalır ve ipucu otomatik değeri gösterir', (
    t,
  ) async {
    // 80 kg, 2400 kcal, korumada -> auto: protein 145, karb 310, yağ 65
    final env = await _pumpScreen(t);

    expect(find.text('otomatik · 145 g'), findsOneWidget);
    expect(find.text('otomatik · 310 g'), findsOneWidget);
    expect(find.text('otomatik · 65 g'), findsOneWidget);

    await t.enterText(find.byKey(const Key('protein-field')), '180');
    await t.pumpAndSettle();

    expect(
      find.descendant(of: find.byKey(const Key('protein-field')), matching: find.text('elle')),
      findsOneWidget,
    );
    expect(t.widget<TextField>(find.byKey(const Key('carb-field'))).controller?.text, isEmpty);
    expect(t.widget<TextField>(find.byKey(const Key('fat-field'))).controller?.text, isEmpty);
    expect(find.text('otomatik · 310 g'), findsOneWidget);
    expect(find.text('otomatik · 65 g'), findsOneWidget);

    final saveBtn = find.byKey(const Key('save-nutrition-goals'));
    await t.ensureVisible(saveBtn);
    await t.tap(saveBtn);
    await t.pumpAndSettle();

    expect(env.saved, hasLength(1));
    expect(env.saved.single.proteinTargetG, 180);
    expect(env.saved.single.carbTargetG, isNull);
    expect(env.saved.single.fatTargetG, isNull);
  });

  testWidgets('sapma uyarısı %10 üstünde görünür ve kaydetmeyi engellemez', (t) async {
    final env = await _pumpScreen(t);

    expect(find.byKey(const Key('macro-deviation-warning')), findsNothing);

    // 4*200 + 4*305 + 9*70 = 800 + 1220 + 630 = 2.650 kcal (hedef 2.400 -> > %10 sapma)
    await t.enterText(find.byKey(const Key('protein-field')), '200');
    await t.enterText(find.byKey(const Key('carb-field')), '305');
    await t.enterText(find.byKey(const Key('fat-field')), '70');
    await t.pumpAndSettle();

    expect(find.byKey(const Key('macro-deviation-warning')), findsOneWidget);
    expect(find.text('Makroların toplamı 2.650 kcal, hedefin 2.400 kcal.'), findsOneWidget);

    final saveBtn = find.byKey(const Key('save-nutrition-goals'));
    await t.ensureVisible(saveBtn);
    await t.tap(saveBtn);
    await t.pumpAndSettle();

    expect(env.saved, hasLength(1));
    expect(env.saved.single.proteinTargetG, 200);
    expect(env.saved.single.carbTargetG, 305);
    expect(env.saved.single.fatTargetG, 70);
  });

  testWidgets('tek alan temizle ve hepsini otomatiğe döndür üçünü null yapar', (t) async {
    final env = await _pumpScreen(
      t,
      profile: _profile(proteinTargetG: 180, carbTargetG: 250, fatTargetG: 70),
    );

    // Tek alan temizleme yalnız o alanı sıfırlar.
    await t.tap(find.byKey(const Key('clear-carb')));
    await t.pumpAndSettle();

    expect(t.widget<TextField>(find.byKey(const Key('protein-field'))).controller?.text, '180');
    expect(t.widget<TextField>(find.byKey(const Key('carb-field'))).controller?.text, isEmpty);
    expect(t.widget<TextField>(find.byKey(const Key('fat-field'))).controller?.text, '70');
    expect(find.text('otomatik · 310 g'), findsOneWidget);

    // Hepsini otomatiğe döndür tüm alanları temizler ve kaydedince üçü null olur.
    final resetBtn = find.byKey(const Key('reset-all-auto'));
    await t.ensureVisible(resetBtn);
    await t.tap(resetBtn);
    await t.pumpAndSettle();

    expect(t.widget<TextField>(find.byKey(const Key('protein-field'))).controller?.text, isEmpty);
    expect(t.widget<TextField>(find.byKey(const Key('carb-field'))).controller?.text, isEmpty);
    expect(t.widget<TextField>(find.byKey(const Key('fat-field'))).controller?.text, isEmpty);
    expect(find.text('otomatik · 145 g'), findsOneWidget);
    expect(find.text('otomatik · 310 g'), findsOneWidget);
    expect(find.text('otomatik · 65 g'), findsOneWidget);

    final saveBtn = find.byKey(const Key('save-nutrition-goals'));
    await t.ensureVisible(saveBtn);
    await t.tap(saveBtn);
    await t.pumpAndSettle();

    expect(env.saved, hasLength(1));
    expect(env.saved.single.proteinTargetG, isNull);
    expect(env.saved.single.carbTargetG, isNull);
    expect(env.saved.single.fatTargetG, isNull);
  });

  testWidgets('aralık dışı değer alan hatası gösterir ve kaydetmeyi engeller', (t) async {
    final env = await _pumpScreen(t);
    final filledFinder = find.descendant(
      of: find.byKey(const Key('save-nutrition-goals')),
      matching: find.byType(FilledButton),
    );

    // Protein > 500
    await t.enterText(find.byKey(const Key('protein-field')), '501');
    await t.pumpAndSettle();
    expect(find.text('Protein 0-500 g arasında olmalı.'), findsOneWidget);
    expect(t.widget<FilledButton>(filledFinder).onPressed, isNull);

    await t.tap(find.byKey(const Key('clear-protein')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(filledFinder).onPressed, isNotNull);

    // Karbonhidrat > 1000
    await t.enterText(find.byKey(const Key('carb-field')), '1001');
    await t.pumpAndSettle();
    expect(find.text('Karbonhidrat 0-1.000 g arasında olmalı.'), findsOneWidget);
    expect(t.widget<FilledButton>(filledFinder).onPressed, isNull);

    await t.tap(find.byKey(const Key('clear-carb')));
    await t.pumpAndSettle();

    // Yağ > 400
    await t.enterText(find.byKey(const Key('fat-field')), '401');
    await t.pumpAndSettle();
    expect(find.text('Yağ 0-400 g arasında olmalı.'), findsOneWidget);
    expect(t.widget<FilledButton>(filledFinder).onPressed, isNull);

    await t.ensureVisible(find.byKey(const Key('save-nutrition-goals')));
    await t.tap(find.byKey(const Key('save-nutrition-goals')));
    await t.pumpAndSettle();

    expect(env.saved, isEmpty);
  });

  testWidgets('kalori hedefi satırı otomatik/elle gösterir ve dokununca vücut/hedefe gider', (
    t,
  ) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final env = _TestEnv(_profile(calorieTarget: 2400, calorieTargetIsManual: false));
    addTearDown(env.dispose);

    final router = GoRouter(
      initialLocation: '/profil',
      routes: [
        GoRoute(
          path: '/profil',
          builder: (_, _) => const ProfileScreen(),
          routes: profileSubRoutes,
        ),
      ],
    );
    addTearDown(router.dispose);

    final container = ProviderContainer(
      overrides: [
        signedInUserIdProvider.overrideWithValue('u1'),
        profileProvider.overrideWith((ref) => env.watch()),
        profileUpdaterProvider.overrideWithValue(env.update),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 28, 12, 0)),
        sharedPreferencesProvider.overrideWithValue(prefs),
        notificationServiceProvider.overrideWithValue(_FakeNotificationService()),
        currentUserEmailProvider.overrideWithValue('alperen@example.com'),
        hasPasswordIdentityProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: buildThemeData(
            MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil),
          ),
          routerConfig: router,
        ),
      ),
    );
    await t.pumpAndSettle();

    final row = find.byKey(const Key('nutrition-goals-row'));
    expect(row, findsOneWidget);
    expect(find.text('Beslenme hedeflerim'), findsOneWidget);

    await t.ensureVisible(row);
    await t.tap(row);
    await t.pumpAndSettle();

    expect(find.text('2.400 kcal'), findsOneWidget);
    expect(find.text('otomatik'), findsOneWidget);

    await t.tap(find.byKey(const Key('calorie-target-row')));
    await t.pumpAndSettle();

    expect(find.text('Vücut ve hedef'), findsOneWidget);
  });

  testWidgets('dokunma alanları ≥ 48 dp ve büyük yazı / dar ekranda taşma yok', (t) async {
    await _pumpScreen(
      t,
      profile: _profile(proteinTargetG: 180),
      size: const Size(360, 740),
      textScale: 1.0,
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pumpScreen(
      t,
      profile: _profile(proteinTargetG: 200, carbTargetG: 305, fatTargetG: 70),
      size: const Size(360, 740),
      textScale: 2.0,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
  });
}
