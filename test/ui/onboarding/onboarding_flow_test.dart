import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/theme_controller.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/ui/components/athlete_card.dart';
import 'package:missionfit/ui/onboarding/onboarding_flow.dart';
import 'package:missionfit/ui/profile/edit_profile_screen.dart' show identityUnexpectedMessage;
import 'package:missionfit/ui/profile/username_field.dart' show usernameCheckDelay;
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/data/auth/auth_repository.dart';
import 'package:missionfit/app/session_controller.dart' show signOutFlushProvider;
import 'package:missionfit/ui/components/unsynced_sign_out.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import '../../helpers/identity_fakes.dart';

class _FakeNotifications extends Fake implements NotificationService {
  int requests = 0;
  @override
  Future<PermissionState> requestPermission() async {
    requests++;
    return PermissionState.granted;
  }
}

class _FakeAuth extends Fake implements AuthRepository {
  int signOuts = 0;
  @override
  Future<void> signOut() async => signOuts++;
}

class _Harness {
  _Harness(
    this.db,
    this.container,
    this.router,
    this.notifications,
    this.auth,
    this.repo,
    this.picker,
  );
  final _FakeAuth auth;
  final FakeIdentityRepo repo;
  final FakePicker picker;
  final AppDatabase db;
  final ProviderContainer container;
  final GoRouter router;
  final _FakeNotifications notifications;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  bool seedProfile = true,
  String? deviceZone = 'Europe/Istanbul',
  GoogleProfile? google,
  Set<String> taken = const {},
  bool deferChecks = false,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  if (seedProfile) {
    await db
        .into(db.profiles)
        .insert(ProfilesCompanion.insert(userId: 'u1', createdAt: 'x', updatedAt: 'x'));
  }
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final notifications = _FakeNotifications();
  final auth = _FakeAuth();
  final repo = FakeIdentityRepo(db)
    ..taken.addAll(taken)
    ..deferChecks = deferChecks;
  final picker = FakePicker();
  final c = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      signOutFlushProvider.overrideWithValue(() async => flushLeft),
      sharedPreferencesProvider.overrideWithValue(sp),
      signedInUserIdProvider.overrideWithValue('u1'),
      notificationServiceProvider.overrideWithValue(notifications),
      authRepositoryProvider.overrideWithValue(auth),
      deviceTimezoneProvider.overrideWith((ref) async => deviceZone),
      profileIdentityRepositoryProvider.overrideWithValue(repo),
      avatarPickerProvider.overrideWithValue(picker),
      googleProfileProvider.overrideWithValue(google),
      currentUserEmailProvider.overrideWithValue(null),
    ],
  );
  addTearDown(c.dispose);
  final router = GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingFlow()),
      GoRoute(
        path: '/bugun',
        builder: (_, _) => const Scaffold(body: Text('BUGUN-EKRANI')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (context, ref, _) {
          final sel = ref.watch(themeControllerProvider);
          return MaterialApp.router(
            routerConfig: router,
            theme: buildThemeData(MfTheme.build(sel.family, Brightness.light, sel.accent)),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(db, c, router, notifications, auth, repo, picker);
}

Future<void> _tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> _enter(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

Future<void> _consent(WidgetTester t) async {
  await _tapKey(t, 'consent-kvkk');
  await _tapKey(t, 'consent-health');
  await _tapText(t, 'Devam');
}

Finder _usernameInput() =>
    find.descendant(of: find.byKey(const Key('username')), matching: find.byType(TextField));

String _usernameText(WidgetTester t) => t.widget<TextField>(_usernameInput()).controller!.text;

Future<void> _setUsername(WidgetTester t, String v) async {
  await t.ensureVisible(_usernameInput());
  await t.enterText(_usernameInput(), v);
  await t.pump(usernameCheckDelay);
  await t.pumpAndSettle();
}

/// "Profilin" adımı: ad yazılır (öneri kullanıcı adı kalır), Devam.
Future<void> _identity(WidgetTester t, {String name = 'Ali Kaya', String? username}) async {
  await _enter(t, 'display-name', name);
  if (username != null) await _setUsername(t, username);
  await _tapText(t, 'Devam');
}

const _styleTitle = 'Nasıl antrenman yapıyorsun?';
const _goalsTitle = 'Neye ulaşmak istiyorsun?';

/// "Tarzın" adımı: calisthenics (ana) + orta seviye, Devam.
Future<void> _style(WidgetTester t) async {
  await _tapKey(t, 'style-calisthenics');
  await _tapKey(t, 'level-intermediate');
  await _tapText(t, 'Devam');
}

/// "Hedeflerin" adımı: atlanır.
Future<void> _goals(WidgetTester t) async {
  await _tapText(t, 'Şimdilik atla');
}

Future<void> _birth(WidgetTester t, {String year = '1995'}) async {
  await _enter(t, 'birth-day', '15');
  await _enter(t, 'birth-month', '6');
  await _enter(t, 'birth-year', year);
  await _tapText(t, 'Devam');
}

Future<void> _body(WidgetTester t) async {
  await _tapKey(t, 'sex-male');
  await _enter(t, 'height', '180');
  await _enter(t, 'weight', '80,5');
  await _tapText(t, 'Devam');
}

Future<void> _goal(WidgetTester t) async {
  await _tapKey(t, 'activity-moderate');
  await _tapKey(t, 'goal-lose');
  await _tapText(t, 'Devam');
}

Future<void> _finishAll(WidgetTester t) async {
  await _consent(t);
  await _identity(t);
  await _style(t);
  await _goals(t);
  await _birth(t);
  await _body(t);
  await _goal(t);
  await _tapText(t, 'Devam');
  await _tapText(t, 'Şimdi değil');
  await _tapText(t, 'Bitir');
}

/// Çıkış öncesi gönderimden sonra kalan işlem sayısı (sahte).
var flushLeft = 0;

void main() {
  setUp(() => flushLeft = 0);
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('çıkışta gönderilemeyen değişiklik varsa uyarır, Vazgeç çıkmaz', (tester) async {
    flushLeft = 1;
    final h = await _pump(tester);
    await _tapText(tester, 'Çıkış yap');
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Çıkış yap')),
    );
    await tester.pumpAndSettle();
    expect(find.text(unsyncedTitle), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(h.auth.signOuts, 0);
  });

  testWidgets('M-1: ilk adımda Çıkış yap onaydan sonra oturumu kapatır', (tester) async {
    final h = await _pump(tester);
    await _tapText(tester, 'Çıkış yap');
    expect(find.text('Çıkış yapılsın mı?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(h.auth.signOuts, 0);
    await _tapText(tester, 'Çıkış yap');
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Çıkış yap')),
    );
    await tester.pumpAndSettle();
    expect(h.auth.signOuts, 1);
  });

  testWidgets('D-1: geçerli cihaz saat dilimi profile yazılır', (tester) async {
    final h = await _pump(tester, deviceZone: 'Europe/Berlin');
    await _finishAll(tester);
    final p = await h.db.select(h.db.profiles).getSingle();
    expect(p.onboardingCompleted, isTrue);
    expect(p.timezone, 'Europe/Berlin');
  });

  testWidgets('D-1: geçersiz cihaz saat diliminde Europe/Istanbul kalır', (tester) async {
    final h = await _pump(tester, deviceZone: 'Mars/Ussu');
    await _finishAll(tester);
    final p = await h.db.select(h.db.profiles).getSingle();
    expect(p.onboardingCompleted, isTrue);
    expect(p.timezone, 'Europe/Istanbul');
  });

  testWidgets('KVKK onaylanmadan ileri gidilemez', (tester) async {
    await _pump(tester);
    expect(find.text('Hoş geldin!'), findsOneWidget);
    await _tapText(tester, 'Devam');
    expect(find.text('Hoş geldin!'), findsOneWidget);
    expect(find.text('Devam etmek için iki onayı da işaretle.'), findsOneWidget);
    await _tapKey(tester, 'consent-kvkk');
    await _tapText(tester, 'Devam');
    expect(find.text('Hoş geldin!'), findsOneWidget);
    await _tapKey(tester, 'consent-health');
    await _tapText(tester, 'Devam');
    expect(find.text('Profilin'), findsOneWidget);
  });

  testWidgets('17 yaş reddedilir', (tester) async {
    await _pump(tester);
    await _consent(tester);
    await _identity(tester);
    await _style(tester);
    await _goals(tester);
    await _birth(tester, year: '${DateTime.now().year - 17}');
    expect(find.text('Doğum tarihin'), findsOneWidget);
    expect(find.text('MissionFit 18 yaş ve üzeri kullanıcılar içindir.'), findsOneWidget);
  });

  testWidgets('tema adımında Canlı seçili gelir', (tester) async {
    final h = await _pump(tester);
    // Önbellekte Mono kalmış olsa bile Canlı ile başlanır.
    await h.container.read(themeControllerProvider.notifier).setFamily(ThemeFamily.mono);
    await _consent(tester);
    await _identity(tester);
    await _style(tester);
    await _goals(tester);
    await _birth(tester);
    await _body(tester);
    await _goal(tester);
    await _tapText(tester, 'Devam');
    await _tapText(tester, 'Bildirimlere izin ver');
    expect(find.text('Görünüm'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('theme-canli')),
        matching: find.byIcon(Icons.radio_button_checked),
      ),
      findsOneWidget,
    );
    expect(h.container.read(themeControllerProvider).family, ThemeFamily.canli);
    // Mono'ya geçince anında önizlenir; profile henüz yazılmaz.
    await _tapKey(tester, 'theme-mono');
    expect(h.container.read(themeControllerProvider).family, ThemeFamily.mono);
    await _tapText(tester, 'Koyu');
    expect(h.container.read(themeControllerProvider).mode, ThemeModeChoice.dark);
    // Yalnızca testin kendi setFamily çağrısı kuyruğa yazdı; önizleme yazmaz.
    expect(await OutboxRepository(h.db).pending(), hasLength(1));
  });

  testWidgets('bitirince profil güncellenir ve /bugun açılır', (tester) async {
    final h = await _pump(tester);
    await _consent(tester);
    await _identity(tester);
    await _style(tester);
    await _goals(tester);
    await _birth(tester);
    await _body(tester);
    await _goal(tester);
    expect(find.text('Günlük kalori hedefi önizlemesi'), findsOneWidget);
    await _tapText(tester, 'Devam');
    await _tapText(tester, 'Bildirimlere izin ver');
    expect(h.notifications.requests, 1);
    await _tapKey(tester, 'theme-mono');
    await _tapText(tester, 'Bitir');

    final p = await h.db.select(h.db.profiles).getSingle();
    expect(p.birthYear, 1995);
    expect(p.sex, 'male');
    expect(p.heightCm, 180);
    expect(p.weightKg, 80.5);
    expect(p.units, 'kg');
    expect(p.activityLevel, 'moderate');
    expect(p.goal, 'lose');
    expect(p.calorieTarget, isNotNull);
    expect(p.calorieTargetIsManual, isFalse);
    expect(p.consentedAt, isNotNull);
    expect(DateTime.parse(p.consentedAt!).isUtc, isTrue);
    expect(p.onboardingCompleted, isTrue);
    expect(p.themeFamily, 'mono');
    expect(p.theme, 'system');
    expect(p.accentColor, 'kirmizi');
    expect(p.notificationSettings, contains('"enabled":true'));
    expect(p.displayName, 'Ali Kaya');
    expect(p.username, 'sporcu');
    expect(h.repo.calls, isNot(contains(startsWith('upload'))));
    expect(await OutboxRepository(h.db).pending(), hasLength(2));
    final log = await h.db.select(h.db.weightLogs).getSingle();
    expect(log.weightKg, 80.5);
    expect(log.id, WeightRepository.logId('u1', log.loggedOn));
    expect(h.container.read(sharedPreferencesProvider).getBool('onboarded.u1'), isTrue);
    expect(h.router.routerDelegate.currentConfiguration.uri.path, '/bugun');
    expect(find.text('BUGUN-EKRANI'), findsOneWidget);
  });

  testWidgets('profil yüklenmediyse mesaj ve tekrar dene; değerler korunur', (tester) async {
    final h = await _pump(tester, seedProfile: false);
    await _consent(tester);
    await _identity(tester);
    await _style(tester);
    await _goals(tester);
    await _birth(tester);
    await _body(tester);
    await _goal(tester);
    await _tapText(tester, 'Devam');
    await _tapText(tester, 'Şimdi değil');
    await _tapText(tester, 'Bitir');
    expect(
      find.text('Profil henüz yüklenmedi. İnternet bağlantını kontrol edip tekrar dene.'),
      findsOneWidget,
    );
    expect(h.router.routerDelegate.currentConfiguration.uri.path, '/onboarding');
    await h.db
        .into(h.db.profiles)
        .insert(
          ProfilesCompanion.insert(
            userId: 'u1',
            createdAt: 'x',
            updatedAt: 'x',
            theme: const Value('system'),
          ),
        );
    await _tapText(tester, 'Tekrar dene');
    final p = await h.db.select(h.db.profiles).getSingle();
    expect(p.birthYear, 1995);
    expect(p.onboardingCompleted, isTrue);
    expect(h.router.routerDelegate.currentConfiguration.uri.path, '/bugun');
  });

  testWidgets('geri tuşu bir önceki adıma döner, girilen değerler korunur', (tester) async {
    await _pump(tester);
    await _consent(tester);
    await _identity(tester);
    await _style(tester);
    await _goals(tester);
    await _birth(tester);
    await _tapKey(tester, 'sex-female');
    await _enter(tester, 'height', '170');
    await _tapKey(tester, 'back');
    expect(find.text('Doğum tarihin'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('birth-year'))).controller!.text, '1995');
    await _tapKey(tester, 'back');
    expect(find.text(_goalsTitle), findsOneWidget);
    await _tapKey(tester, 'back');
    expect(find.text(_styleTitle), findsOneWidget);
    await _tapKey(tester, 'back');
    expect(find.text('Profilin'), findsOneWidget);
    await _tapKey(tester, 'back');
    expect(find.text('Hoş geldin!'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byKey(const Key('consent-kvkk'))).value, isTrue);
    for (var i = 0; i < 5; i++) {
      await _tapText(tester, 'Devam');
    }
    expect(tester.widget<TextField>(find.byKey(const Key('height'))).controller!.text, '170');
  });

  group('Profilin adımı', () {
    testWidgets('beklenmeyen hata: mesaj görünür, adım kilitli kalmaz', (tester) async {
      final h = await _pump(tester);
      await _consent(tester);
      h.repo.usernameThrows = StateError('jwt expired');
      await _identity(tester);
      expect(find.text('Profilin'), findsOneWidget);
      expect(find.text(identityUnexpectedMessage), findsOneWidget);
      h.repo.usernameThrows = null;
      await _tapText(tester, 'Devam');
      expect(find.text(_styleTitle), findsOneWidget);
    });

    testWidgets('kullanıcı adı alınırken geri tuşu adımı değiştirmez', (tester) async {
      final h = await _pump(tester);
      await _consent(tester);
      final gate = h.repo.usernameGate = Completer<void>();
      await _enter(tester, 'display-name', 'Ali');
      await tester.tap(find.text('Devam'));
      await tester.pump();
      // Sistem geri hareketi (PopScope).
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Profilin'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(_styleTitle), findsOneWidget);
    });

    testWidgets('öneri adım açıldıktan sonra gelse de kontrol edilir', (tester) async {
      final h = await _pump(tester, deferChecks: true);
      await _consent(tester);
      expect(_usernameText(tester), isEmpty);
      // Yavaş ağ: öneri cevabı "Profilin" adımı açıldıktan sonra gelir.
      h.repo.pendingChecks.remove('sporcu')!.complete(true);
      await tester.pump();
      expect(_usernameText(tester), 'sporcu');
      await tester.pump(usernameCheckDelay);
      h.repo.pendingChecks.remove('sporcu')!.complete(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('username-available')), findsOneWidget);
    });

    testWidgets('ad ya da kullanıcı adı boşken ilerlemez', (tester) async {
      final h = await _pump(tester);
      await _consent(tester);
      expect(find.text('Profilin'), findsOneWidget);
      expect(_usernameText(tester), 'sporcu');
      await _tapText(tester, 'Devam');
      expect(find.text('Profilin'), findsOneWidget);
      expect(find.text('Adını yaz.'), findsOneWidget);
      await _enter(tester, 'display-name', 'Ali');
      await _setUsername(tester, '');
      await _tapText(tester, 'Devam');
      expect(find.text('Profilin'), findsOneWidget);
      expect(h.repo.calls, isNot(contains(startsWith('setUsername'))));
    });

    testWidgets('alınmış ve çevrimdışı: adımda kalınır; başarılıysa ilerler', (tester) async {
      final h = await _pump(tester);
      await _consent(tester);
      h.repo.usernameFailure = IdentityFailure.usernameTaken;
      await _identity(tester, username: 'ali_k');
      expect(find.text('Profilin'), findsOneWidget);
      expect(find.text('Bu kullanıcı adı alınmış.'), findsOneWidget);
      h.repo.usernameFailure = IdentityFailure.offline;
      await _tapText(tester, 'Devam');
      expect(find.text('Profilin'), findsOneWidget);
      expect(find.text('İnternet bağlantısı gerekiyor.'), findsOneWidget);
      h.repo.usernameFailure = null;
      await _tapText(tester, 'Devam');
      expect(find.text(_styleTitle), findsOneWidget);
      expect(h.repo.calls.where((c) => c == 'setUsername:ali_k'), hasLength(3));
    });

    testWidgets('geri dönüp aynı adla ilerleyince tekrar alınmaz', (tester) async {
      final h = await _pump(tester);
      await _consent(tester);
      await _identity(tester);
      await _tapKey(tester, 'back');
      expect(find.text('Profilin'), findsOneWidget);
      await _tapText(tester, 'Devam');
      expect(find.text(_styleTitle), findsOneWidget);
      expect(h.repo.calls.where((c) => c.startsWith('setUsername')), hasLength(1));
    });

    testWidgets('Google profili: ad, öneri ve fotoğraf dolu; bitişte yüklenir', (tester) async {
      final h = await _pump(
        tester,
        google: const GoogleProfile(name: 'Alperen Dağtekin', photoUrl: 'https://g/p=s96-c'),
        taken: {'alperendagtekin'},
      );
      await _consent(tester);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('display-name')),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'Alperen Dağtekin',
      );
      expect(_usernameText(tester), matches(RegExp(r'^alperendagtekin\d\d$')));
      expect(find.byKey(const Key('avatar-url')), findsOneWidget);
      await _tapText(tester, 'Devam');
      await _style(tester);
      await _goals(tester);
      await _birth(tester);
      await _body(tester);
      await _goal(tester);
      await _tapText(tester, 'Devam');
      await _tapText(tester, 'Şimdi değil');
      await _tapText(tester, 'Bitir');
      expect(h.repo.calls, contains('uploadUrl:https://g/p=s512-c'));
      final p = await h.db.select(h.db.profiles).getSingle();
      expect(p.displayName, 'Alperen Dağtekin');
      expect(p.avatarPath, 'u1/3.jpg');
    });

    testWidgets('Profilin adımında sporcu kartı: ad ve @kullanıcı adı canlı', (tester) async {
      await _pump(tester);
      await _consent(tester);
      expect(find.byType(AthleteCard), findsOneWidget);
      await _enter(tester, 'display-name', 'Ali Kaya');
      await tester.pumpAndSettle(); // kart metin geçişi bitsin
      expect(
        find.descendant(of: find.byType(AthleteCard), matching: find.text('Ali Kaya')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(AthleteCard), matching: find.text('@sporcu')),
        findsOneWidget,
      );
    });

    testWidgets('karttaki fotoğrafa dokunmak kaynak sayfasını açar', (tester) async {
      await _pump(tester);
      await _consent(tester);
      await _tapKey(tester, 'athlete-card-avatar');
      expect(find.text('Galeriden seç'), findsOneWidget);
    });

    testWidgets('galeriden fotoğraf seçilir ve bitişte yüklenir', (tester) async {
      final h = await _pump(tester);
      h.picker.result = testPng();
      await _consent(tester);
      await _tapText(tester, 'Fotoğraf ekle');
      await _tapText(tester, 'Galeriden seç');
      expect(find.byKey(const Key('avatar-bytes')), findsOneWidget);
      await _identity(tester);
      await _style(tester);
      await _goals(tester);
      await _birth(tester);
      await _body(tester);
      await _goal(tester);
      await _tapText(tester, 'Devam');
      await _tapText(tester, 'Şimdi değil');
      await _tapText(tester, 'Bitir');
      expect(h.repo.calls, contains('upload:${testPng().length}'));
      expect(find.text('BUGUN-EKRANI'), findsOneWidget);
      expect(find.text(photoLaterMessage), findsNothing);
    });

    testWidgets('fotoğraf yüklenemezse onboarding yine tamamlanır', (tester) async {
      final h = await _pump(tester);
      h.picker.result = testPng();
      h.repo.avatarFailure = IdentityFailure.uploadFailed;
      await _consent(tester);
      await _tapText(tester, 'Fotoğraf ekle');
      await _tapText(tester, 'Galeriden seç');
      await _identity(tester);
      await _style(tester);
      await _goals(tester);
      await _birth(tester);
      await _body(tester);
      await _goal(tester);
      await _tapText(tester, 'Devam');
      await _tapText(tester, 'Şimdi değil');
      await _tapText(tester, 'Bitir');
      final p = await h.db.select(h.db.profiles).getSingle();
      expect(p.onboardingCompleted, isTrue);
      expect(h.router.routerDelegate.currentConfiguration.uri.path, '/bugun');
      expect(find.text('Fotoğrafını profilden ekleyebilirsin.'), findsOneWidget);
    });
  });

  group('Tarzın ve Hedeflerin adımları', () {
    Future<void> toStyle(WidgetTester t) async {
      await _consent(t);
      await _identity(t);
    }

    Finder inCard(String key, Finder f) => find.descendant(of: find.byKey(Key(key)), matching: f);

    testWidgets('10 adım; Profilin\'den sonra Tarzın gelir', (tester) async {
      await _pump(tester);
      expect(find.text('1 / 10'), findsOneWidget);
      await toStyle(tester);
      expect(find.text('3 / 10'), findsOneWidget);
      expect(find.text(_styleTitle), findsOneWidget);
    });

    testWidgets('tarz ve seviye zorunlu', (tester) async {
      await _pump(tester);
      await toStyle(tester);
      await _tapText(tester, 'Devam');
      expect(find.text(_styleTitle), findsOneWidget);
      expect(find.text('Ana tarzını seç.'), findsOneWidget);
      await _tapKey(tester, 'style-calisthenics');
      await _tapText(tester, 'Devam');
      expect(find.text(_styleTitle), findsOneWidget);
      expect(find.text('Seviyeni seç.'), findsOneWidget);
      await _tapKey(tester, 'level-intermediate');
      await _tapText(tester, 'Devam');
      expect(find.text(_goalsTitle), findsOneWidget);
    });

    testWidgets('ilk dokunuş ana, uzun basma yan tarzı ana yapar', (tester) async {
      await _pump(tester);
      await toStyle(tester);
      await _tapKey(tester, 'style-calisthenics');
      await _tapKey(tester, 'style-functional');
      expect(inCard('style-calisthenics', find.text('ANA')), findsOneWidget);
      expect(inCard('style-functional', find.text('ANA')), findsNothing);
      expect(inCard('style-functional', find.byIcon(Icons.check_circle)), findsOneWidget);
      // Zaten ana olan karta uzun basmak bir şey değiştirmez.
      await tester.longPress(find.byKey(const Key('style-calisthenics')));
      await tester.pumpAndSettle();
      expect(inCard('style-calisthenics', find.text('ANA')), findsOneWidget);
      await tester.longPress(find.byKey(const Key('style-functional')));
      await tester.pumpAndSettle();
      expect(inCard('style-functional', find.text('ANA')), findsOneWidget);
      expect(inCard('style-calisthenics', find.text('ANA')), findsNothing);
      expect(inCard('style-calisthenics', find.byIcon(Icons.check_circle)), findsOneWidget);
    });

    testWidgets('seçimler kaydedilir; outbox\'ta tek kayıt', (tester) async {
      final h = await _pump(tester);
      await toStyle(tester);
      await _tapKey(tester, 'style-calisthenics');
      await _tapKey(tester, 'style-functional');
      await _tapKey(tester, 'level-intermediate');
      await _tapText(tester, 'Devam');
      expect(find.text(_goalsTitle), findsOneWidget);
      // Ana tarzın hedefleri önce, yan tarzın yeni olanları sonra.
      expect(find.byKey(const Key('goal-muscle_up')), findsOneWidget);
      expect(find.byKey(const Key('goal-rope_climb')), findsOneWidget);
      expect(find.byKey(const Key('goal-bench_up')), findsNothing);
      await _tapKey(tester, 'goal-muscle_up');
      await _tapKey(tester, 'area-push');
      expect(inCard('goal-muscle_up', find.byIcon(Icons.check)), findsOneWidget);
      await _tapText(tester, 'Devam');
      expect(find.text('Doğum tarihin'), findsOneWidget);
      await _birth(tester);
      await _body(tester);
      await _goal(tester);
      await _tapText(tester, 'Devam');
      await _tapText(tester, 'Şimdi değil');
      await _tapText(tester, 'Bitir');
      final p = await h.db.select(h.db.profiles).getSingle();
      expect(p.trainingStyle, 'calisthenics');
      expect(jsonDecode(p.sideStyles!), ['functional']);
      expect(p.trainingLevel, 'intermediate');
      expect(jsonDecode(p.goalMoves!), ['muscle_up']);
      expect(jsonDecode(p.focusAreas!), ['push']);
      final pending = await OutboxRepository(h.db).pending();
      expect(pending, hasLength(2));
      final profileOp = pending.firstWhere((op) => op.type == 'profiles.upsert');
      expect(profileOp.payload, containsPair('training_style', 'calisthenics'));
      expect(profileOp.payload, containsPair('side_styles', ['functional']));
      expect(profileOp.payload, containsPair('goal_moves', ['muscle_up']));
      expect(pending.where((op) => op.type == 'weight_logs.upsert'), hasLength(1));
    });

    testWidgets('Şimdilik atla: hedef ve alan boş kaydedilir', (tester) async {
      final h = await _pump(tester);
      await toStyle(tester);
      await _style(tester);
      await _tapKey(tester, 'goal-muscle_up');
      await _tapKey(tester, 'area-pull');
      await _tapText(tester, 'Şimdilik atla');
      expect(find.text('Doğum tarihin'), findsOneWidget);
      await _birth(tester);
      await _body(tester);
      await _goal(tester);
      await _tapText(tester, 'Devam');
      await _tapText(tester, 'Şimdi değil');
      await _tapText(tester, 'Bitir');
      final p = await h.db.select(h.db.profiles).getSingle();
      expect(p.trainingStyle, 'calisthenics');
      expect(jsonDecode(p.goalMoves!), isEmpty);
      expect(jsonDecode(p.focusAreas!), isEmpty);
    });

    testWidgets('geri dönüp gelince seçimler korunur; düşen hedef sonda kalır', (tester) async {
      await _pump(tester);
      await toStyle(tester);
      await _tapKey(tester, 'style-calisthenics');
      await _tapKey(tester, 'level-advanced');
      await _tapText(tester, 'Devam');
      await _tapKey(tester, 'goal-planche');
      await _tapKey(tester, 'area-core');
      await _tapText(tester, 'Devam');
      await _tapKey(tester, 'back');
      expect(find.text(_goalsTitle), findsOneWidget);
      expect(inCard('goal-planche', find.byIcon(Icons.check)), findsOneWidget);
      expect(inCard('area-core', find.byIcon(Icons.check)), findsOneWidget);
      await _tapKey(tester, 'back');
      expect(find.text(_styleTitle), findsOneWidget);
      expect(inCard('style-calisthenics', find.text('ANA')), findsOneWidget);
      expect(inCard('level-advanced', find.byIcon(Icons.check)), findsOneWidget);
      // Ana tarz değişince planche listeden düşer ama seçili kalıp sonda görünür.
      await _tapKey(tester, 'style-calisthenics');
      await _tapKey(tester, 'style-strength');
      await _tapText(tester, 'Devam');
      expect(inCard('goal-planche', find.byIcon(Icons.check)), findsOneWidget);
      final last = tester.getTopLeft(find.byKey(const Key('goal-planche')));
      final ohp = tester.getTopLeft(find.byKey(const Key('goal-ohp_up')));
      expect(last.dy > ohp.dy || (last.dy == ohp.dy && last.dx > ohp.dx), isTrue);
      expect(find.byKey(const Key('goal-muscle_up')), findsNothing);
    });
  });
}
