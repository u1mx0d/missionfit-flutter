import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/active_workout_controller.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/screen_awake.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/progression.dart';
import 'package:missionfit/domain/records.dart';
import 'package:missionfit/domain/units.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/training/training_routes.dart';

import 'min_font.dart';

const _bench = PlannedExercise(
  exerciseId: 'bench',
  tracking: 'weight_reps',
  equipment: 'barbell',
  targetSets: 3,
  restSeconds: 90,
);
const _dips = PlannedExercise(
  exerciseId: 'dips',
  tracking: 'reps',
  equipment: 'bodyweight',
  targetSets: 3,
  restSeconds: 90,
);
const _plank = PlannedExercise(
  exerciseId: 'plank',
  tracking: 'duration',
  equipment: 'bodyweight',
  targetSets: 3,
  restSeconds: 60,
);
const _fly = PlannedExercise(
  exerciseId: 'fly',
  tracking: 'weight_reps',
  equipment: 'cable',
  targetSets: 3,
  restSeconds: 90,
);
const _dbCurl = PlannedExercise(
  exerciseId: 'db_curl',
  tracking: 'weight_reps',
  equipment: 'dumbbell',
  targetSets: 3,
  restSeconds: 90,
);

const _catalog = {
  'bench': ExerciseOption(
    id: 'bench',
    nameTr: 'Bench Press',
    tracking: 'weight_reps',
    equipment: 'barbell',
    region: BodyRegion.chest,
  ),
  'dips': ExerciseOption(
    id: 'dips',
    nameTr: 'Dips',
    tracking: 'reps',
    equipment: 'bodyweight',
    region: BodyRegion.arms,
  ),
  'plank': ExerciseOption(
    id: 'plank',
    nameTr: 'Plank',
    tracking: 'duration',
    equipment: 'bodyweight',
    region: BodyRegion.core,
  ),
  'fly': ExerciseOption(
    id: 'fly',
    nameTr: 'Fly',
    tracking: 'weight_reps',
    equipment: 'cable',
    region: BodyRegion.chest,
  ),
  'db_curl': ExerciseOption(
    id: 'db_curl',
    nameTr: 'Dambıl Curl',
    tracking: 'weight_reps',
    equipment: 'dumbbell',
    region: BodyRegion.arms,
  ),
};

final _t0 = DateTime.utc(2026, 11, 19, 10);

LoggedSet _set(String ex, int idx, {double? kg = 60, int? reps = 8, int order = 0}) => LoggedSet(
  id: 'old-$ex-$idx',
  exerciseId: ex,
  exerciseOrder: order,
  setIndex: idx,
  reps: reps,
  weightKg: kg,
  completedAt: _t0.subtract(const Duration(days: 3)),
);

final _benchLast = [_set('bench', 1), _set('bench', 2), _set('bench', 3, reps: 7)];

class _FakeRepo extends Fake implements WorkoutRepository {
  _FakeRepo(this.active);
  ActiveWorkout? active;
  int _ids = 0;
  final calls = <String>[];
  WorkoutFinish finishResult = const DiscardedEmpty();

  bool failNextComplete = false;
  bool failNextSelect = false;

  @override
  Future<ActiveWorkout?> loadActive(String userId) async {
    calls.add('load');
    return active;
  }

  @override
  Future<void> savePlan(ActiveWorkout w) async {
    if (failNextSelect) {
      failNextSelect = false;
      throw StateError('disk hatası');
    }
    calls.add('savePlan');
    active = w;
  }

  @override
  Future<LoggedSet> completeSet(ActiveWorkout w, String exerciseId, SetValues v) async {
    if (failNextComplete) {
      failNextComplete = false;
      throw StateError('UNIQUE constraint failed');
    }
    final s = LoggedSet(
      id: 'new-${++_ids}',
      exerciseId: exerciseId,
      exerciseOrder: w.orderFor(exerciseId),
      setIndex: w.nextSetIndex(exerciseId),
      reps: v.reps,
      durationSeconds: v.durationSeconds,
      weightKg: v.weightKg,
      completedAt: _t0,
    );
    active = w.logSet(s);
    calls.add('complete');
    return s;
  }

  @override
  Future<void> updateSet(LoggedSet s) async {
    active = active!.replaceSet(s);
    calls.add('update');
  }

  @override
  Future<void> deleteSet(LoggedSet s) async {
    active = active!.removeSet(s.id);
    calls.add('delete');
  }

  @override
  Future<DateTime?> restEndFor(String sessionId) async => null;

  @override
  Future<WorkoutFinish> finish(ActiveWorkout w, {required double? bodyWeightKg}) async {
    calls.add('finish');
    active = null;
    return finishResult;
  }
}

class _FakeQueries extends Fake implements WorkoutQueries {
  _FakeQueries(
    this.benchLast, [
    this.histories = const {},
    this.historyLoader,
    this.exerciseSetsMap = const {},
    this.failExerciseSets = false,
    this.recentExercisesList = const [],
    this.searchCall,
  ]);
  final List<LoggedSet> benchLast;
  final Map<String, ExerciseHistory> histories;
  final Future<ExerciseHistory> Function(String exerciseId)? historyLoader;
  final Map<String, List<LoggedSet>> exerciseSetsMap;
  final bool failExerciseSets;
  final List<ExerciseOption> recentExercisesList;
  final Future<List<ExerciseOption>> Function(String query)? searchCall;

  @override
  Future<Map<String, ExerciseOption>> exercisesByIds(Iterable<String> ids) async => {
    for (final id in ids)
      if (_catalog[id] != null) id: _catalog[id]!,
  };

  @override
  Future<List<LoggedSet>> lastSessionSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async => exerciseId == 'bench' ? benchLast : const [];

  @override
  Future<ExerciseHistory> exerciseHistory(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async {
    if (historyLoader != null) return historyLoader!(exerciseId);
    if (histories.containsKey(exerciseId)) return histories[exerciseId]!;
    if (exerciseId == 'bench' && benchLast.isNotEmpty) {
      return ExerciseHistory(last: benchLast, lastAt: _t0.subtract(const Duration(days: 3)));
    }
    return ExerciseHistory.empty;
  }

  @override
  Future<List<LoggedSet>> exerciseSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async {
    if (failExerciseSets) throw StateError('okuma hatası');
    return exerciseSetsMap[exerciseId] ?? const [];
  }

  @override
  Future<List<ExerciseOption>> recentExercises(String userId, {int limit = 15}) async =>
      recentExercisesList.take(limit).toList();

  @override
  Future<List<ExerciseOption>> searchExercises(String query) async {
    if (searchCall != null) return searchCall!(query);
    return [
      for (final e in _catalog.values)
        if (e.nameTr.toLowerCase().contains(query.trim().toLowerCase())) e,
    ];
  }
}

class _FakeAwake implements ScreenAwake {
  final log = <String>[];
  @override
  Future<void> enable() async => log.add('on');
  @override
  Future<void> disable() async => log.add('off');
}

class _Ctx {
  _Ctx(
    this.container,
    this.repo,
    this.awake,
    this.completed,
    this.haptics,
    this.router,
    this.clock,
  );
  final ProviderContainer container;
  final _FakeRepo repo;
  final _FakeAwake awake;
  final List<String> completed;
  final List<String> haptics;
  final GoRouter router;
  final List<DateTime> clock;
}

Future<_Ctx> _pump(
  WidgetTester tester, {
  List<PlannedExercise> plan = const [_bench, _dips, _plank],
  List<LoggedSet> sets = const [],
  ThemeFamily family = ThemeFamily.mono,
  Brightness brightness = Brightness.dark,
  Size size = const Size(400, 900),
  WeightUnit units = WeightUnit.kg,
  List<LoggedSet>? benchLast,
  Map<String, ExerciseHistory> histories = const {},
  Future<ExerciseHistory> Function(String exerciseId)? historyLoader,
  Map<String, List<LoggedSet>> exerciseSets = const {},
  bool failExerciseSets = false,
  List<ExerciseOption> recentExercises = const [],
  Future<List<ExerciseOption>> Function(String query)? searchCall,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = _FakeRepo(
    ActiveWorkout(
      sessionId: 's1',
      startedAt: _t0,
      plan: plan,
      sets: sets,
      currentExerciseId: plan.first.exerciseId,
    ),
  );
  final awake = _FakeAwake();
  final completed = <String>[];
  final haptics = <String>[];
  final clock = [_t0.add(const Duration(minutes: 24, seconds: 18))];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
    call,
  ) async {
    if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments as String);
    return null;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  final router = GoRouter(
    initialLocation: '/antrenman/odak',
    routes: [
      GoRoute(
        path: '/antrenman',
        builder: (_, _) => const Scaffold(body: Text('ANTRENMAN')),
      ),
      ...trainingRoutes,
    ],
  );
  addTearDown(router.dispose);
  final c = ProviderContainer(
    overrides: [
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith(
        (ref) => Stream.value(Profile(userId: 'u1', createdAt: 'x', updatedAt: 'x', units: units)),
      ),
      workoutRepositoryProvider.overrideWithValue(repo),
      workoutQueriesProvider.overrideWithValue(
        _FakeQueries(
          benchLast ?? _benchLast,
          histories,
          historyLoader,
          exerciseSets,
          failExerciseSets,
          recentExercises,
          searchCall,
        ),
      ),
      screenAwakeProvider.overrideWithValue(awake),
      onSetCompletedProvider.overrideWithValue(completed.add),
      clockProvider.overrideWithValue(() => clock.first),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildThemeData(
          MfTheme.build(
            family,
            brightness,
            family == ThemeFamily.mono ? AccentColor.kirmizi : AccentColor.yesil,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Ctx(c, repo, awake, completed, haptics, router, clock);
}

String _value(WidgetTester t, String field) =>
    t.widget<Text>(find.byKey(Key('value-$field'))).data!;

Finder _btn(String label) => find.bySemanticsLabel(label);

Finder get _complete => find.widgetWithText(FilledButton, 'Seti tamamla');

bool _enabled(WidgetTester t) => t.widget<FilledButton>(_complete).onPressed != null;

void main() {
  testWidgets('no training text below 12pt: focus (mono)', (t) async {
    await _pump(t, family: ThemeFamily.mono);
    expectNoTextBelow12(t);
  });

  group('Açılış', () {
    testWidgets('ilk hareket, değerler öneriden', (t) async {
      await _pump(t);
      expect(find.text('BENCH PRESS'), findsOneWidget);
      expect(find.textContaining('HAREKET 1/3'), findsOneWidget);
      expect(_value(t, 'weight'), '62,5');
      expect(_value(t, 'reps'), '8');
      expect(find.text('Geçen sefer 60 × 8 · bugün 62,5 × 8 dene'), findsOneWidget);
      expect(_enabled(t), isTrue);
    });

    testWidgets('Canlı temada başlık olduğu gibi', (t) async {
      await _pump(t, family: ThemeFamily.canli);
      expect(t.widget<Text>(find.byKey(const Key('exercise-title'))).data, 'Bench Press');
      expect(find.textContaining('Hareket 1/3 · Göğüs'), findsOneWidget);
    });

    testWidgets('ilk kez yapılan harekette alanlar boş, Seti tamamla pasif', (t) async {
      await _pump(t, plan: const [_fly]);
      expect(_value(t, 'weight'), '–');
      expect(_value(t, 'reps'), '–');
      expect(_enabled(t), isFalse);
      await t.tap(_btn('ağırlığı artır'));
      await t.tap(_btn('tekrarı artır'));
      await t.pump();
      expect(_value(t, 'weight'), '5'); // kablo adımı
      expect(_value(t, 'reps'), '1');
      expect(_enabled(t), isTrue);
    });
  });

  group('–/+', () {
    testWidgets('+ ekipman adımıyla artırır; basılı tutunca tekrarlar', (t) async {
      await _pump(t);
      await t.tap(_btn('ağırlığı artır'));
      await t.pump();
      expect(_value(t, 'weight'), '65');

      final g = await t.startGesture(t.getCenter(_btn('ağırlığı artır')));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await g.up();
      await t.pump();
      final v = double.parse(_value(t, 'weight').replaceAll(',', '.'));
      expect(v, greaterThanOrEqualTo(70)); // birden çok adım
      final after = _value(t, 'weight');
      await t.pump(const Duration(seconds: 1));
      expect(_value(t, 'weight'), after); // bırakınca durur
    });

    testWidgets('tekrar 1in altına inmez', (t) async {
      await _pump(t);
      for (var i = 0; i < 10; i++) {
        await t.tap(_btn('tekrarı azalt'));
      }
      await t.pump();
      expect(_value(t, 'reps'), '1');
    });
  });

  group('Değere dokunarak giriş', () {
    Future<void> openEntry(WidgetTester t, String field) async {
      await t.tap(find.byKey(Key('value-$field')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('value-entry-field')), findsOneWidget);
    }

    TextField field(WidgetTester t) =>
        t.widget<TextField>(find.byKey(const Key('value-entry-field')));

    testWidgets('ağırlık: dolu ve tümü seçili; "102,5" yazılır, + ızgaradan sürer, kg yazılır', (
      t,
    ) async {
      final ctx = await _pump(t);
      await openEntry(t, 'weight');
      final c = field(t).controller!;
      expect(c.text, '62,5');
      expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
      expect(field(t).keyboardType, const TextInputType.numberWithOptions(decimal: true));
      expect(find.text('Ağırlık (kg)'), findsOneWidget);
      await t.enterText(find.byKey(const Key('value-entry-field')), '102,5');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('value-entry-field')), findsNothing);
      expect(_value(t, 'weight'), '102,5');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.weightKg, 102.5);
      await t.tap(_btn('ağırlığı artır'));
      await t.pump();
      expect(_value(t, 'weight'), '105');
    });

    testWidgets('ızgara dışı değer korunur, 0,1e yuvarlanır', (t) async {
      final ctx = await _pump(t);
      await openEntry(t, 'weight');
      await t.enterText(find.byKey(const Key('value-entry-field')), '61.23');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(_value(t, 'weight'), '61,2');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.weightKg, 61.2);
    });

    testWidgets('lb: yazılan lb korunur, kg olarak (0,1) yazılır', (t) async {
      final ctx = await _pump(t, units: WeightUnit.lb);
      await openEntry(t, 'weight');
      expect(find.text('Ağırlık (lb)'), findsOneWidget);
      await t.enterText(find.byKey(const Key('value-entry-field')), '137,3');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(_value(t, 'weight'), '137,3');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.weightKg, toKg(137.3, WeightUnit.lb));
      expect(ctx.repo.active!.sets.single.weightKg, 62.3);
      expect(_value(t, 'weight'), '137,3');
    });

    testWidgets('geçersiz değerde satır içi hata, kapanmaz', (t) async {
      await _pump(t);
      await openEntry(t, 'weight');
      // Harfler alana girmez; boş kalan alan hata verir.
      await t.enterText(find.byKey(const Key('value-entry-field')), 'abc');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(find.text('Bir sayı gir (ör. 62,5).'), findsOneWidget);
      await t.enterText(find.byKey(const Key('value-entry-field')), '2000');
      await t.pump();
      expect(find.text('Bir sayı gir (ör. 62,5).'), findsNothing); // yazınca hata kalkar
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(find.text('En fazla 1000 kg.'), findsOneWidget);
      expect(find.byKey(const Key('value-entry-field')), findsOneWidget);
      expect(_value(t, 'weight'), '62,5');
    });

    testWidgets('çift Tamam ve klavyeden Bitti sayfayı bir kez kapatır', (t) async {
      await _pump(t);
      await openEntry(t, 'weight');
      await t.enterText(find.byKey(const Key('value-entry-field')), '70');
      // Aynı karede iki "Tamam" (çift dokunuş) ve ardından klavyenin Bitti'si.
      final ok = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Tamam')).onPressed!;
      ok();
      ok();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('value-entry-field')), findsNothing);
      // Odak ekranı hâlâ açık.
      expect(find.text('BENCH PRESS'), findsOneWidget);
      expect(find.text('ANTRENMAN'), findsNothing);
      expect(_value(t, 'weight'), '70');
    });

    testWidgets('İptal değeri değiştirmez', (t) async {
      await _pump(t);
      await openEntry(t, 'weight');
      await t.enterText(find.byKey(const Key('value-entry-field')), '90');
      await t.tap(find.text('İptal'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('value-entry-field')), findsNothing);
      expect(_value(t, 'weight'), '62,5');
    });

    testWidgets('tekrar yazılır; 501 hata', (t) async {
      final ctx = await _pump(t);
      await openEntry(t, 'reps');
      expect(field(t).controller!.text, '8');
      await t.enterText(find.byKey(const Key('value-entry-field')), '501');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(find.text('1 ile 500 arasında olmalı.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('value-entry-field')), '12');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(_value(t, 'reps'), '12');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.reps, 12);
    });

    testWidgets('süre dk:sn yazılır', (t) async {
      final ctx = await _pump(t, plan: const [_plank]);
      await openEntry(t, 'duration');
      expect(find.text('Süre (dk:sn)'), findsOneWidget);
      await t.enterText(find.byKey(const Key('value-entry-field')), '1:30');
      await t.tap(find.text('Tamam'));
      await t.pumpAndSettle();
      expect(_value(t, 'duration'), '1:30');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.durationSeconds, 90);
    });

    testWidgets('değer düğme rolünde, ipucu ve ≥ 48 dp', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t);
      final node = find.semantics.byLabel('62,5 kg');
      expect(
        t.getSemantics(find.bySemanticsLabel('62,5 kg')),
        matchesSemantics(
          label: '62,5 kg',
          hint: 'Değer girmek için dokun',
          isButton: true,
          hasTapAction: true,
        ),
      );
      expect(node, findsOne);
      final size = t.getSize(
        find.ancestor(of: find.byKey(const Key('value-weight')), matching: find.byType(InkWell)),
      );
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('basılı tutma ~1,5 sn sonra 5 kat hızlanır', (t) async {
      await _pump(t, plan: const [_fly], benchLast: const []);
      final g = await t.startGesture(t.getCenter(_btn('tekrarı artır')));
      // Uzun basma (~0,5 sn) + yavaş tikler; 1,4 sn'de henüz hızlanmamış.
      for (var i = 0; i < 14; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final slow = int.parse(_value(t, 'reps'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      final fast = int.parse(_value(t, 'reps'));
      await g.up();
      await t.pump();
      expect(slow, lessThan(15));
      // 10 tik × 5 adım.
      expect(fast - slow, greaterThanOrEqualTo(40));
    });
  });

  group('Seti tamamla', () {
    testWidgets('set yazılır, titreşim, kanca; Geri al seti siler', (t) async {
      final ctx = await _pump(t);
      await t.tap(_btn('ağırlığı artır'));
      await t.pump();
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.weightKg, 65);
      expect(ctx.repo.active!.sets.single.reps, 8);
      expect(ctx.haptics, ['HapticFeedbackType.lightImpact']);
      expect(ctx.completed, ['bench']);
      expect(find.textContaining('SET 2/3'), findsOneWidget);

      expect(find.text('Geri al'), findsOneWidget);
      await t.tap(find.text('Geri al'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets, isEmpty);
      expect(find.textContaining('SET 1/3'), findsOneWidget);
    });

    testWidgets('Geri al 5 sn sonra kaybolur', (t) async {
      await _pump(t);
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(find.text('Geri al'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('Geri al'), findsNothing);
    });
  });

  group('Set noktası', () {
    testWidgets('dokununca düzenlenir; Kaydet günceller, Seti sil onaylı siler', (t) async {
      final ctx = await _pump(t, sets: [_set('bench', 1, reps: 8)]);
      await t.tap(_btn('Set 1, tamamlandı, düzenle'));
      await t.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      await t.tap(find.descendant(of: sheet, matching: _btn('tekrarı artır')));
      await t.pump();
      await t.tap(find.descendant(of: sheet, matching: find.text('Kaydet')));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.reps, 9);
      expect(ctx.repo.calls, contains('update'));

      await t.tap(_btn('Set 1, tamamlandı, düzenle'));
      await t.pumpAndSettle();
      await t.tap(find.text('Seti sil'));
      await t.pumpAndSettle();
      expect(find.text('Set silinsin mi?'), findsOneWidget);
      await t.tap(find.widgetWithText(TextButton, 'Sil'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets, isEmpty);
    });
  });

  group('Şerit', () {
    testWidgets('harekete geçilir; tamamlanmamış değişiklik geri dönünce korunur', (t) async {
      await _pump(t);
      await t.tap(_btn('ağırlığı artır'));
      await t.tap(_btn('ağırlığı artır'));
      await t.pump();
      expect(_value(t, 'weight'), '67,5');

      await t.ensureVisible(find.byKey(const Key('rail-dips')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('rail-dips')));
      await t.pumpAndSettle();
      expect(find.text('DİPS'), findsOneWidget);
      expect(find.byKey(const Key('value-weight')), findsNothing);

      await t.ensureVisible(find.byKey(const Key('rail-bench')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('rail-bench')));
      await t.pumpAndSettle();
      expect(_value(t, 'weight'), '67,5');
    });

    testWidgets('+ Ekle aramadan hareket ekler; sonda ve seçili', (t) async {
      final ctx = await _pump(t);
      await t.tap(find.byKey(const Key('rail-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'fly');
      await t.pump(const Duration(milliseconds: 150));
      await t.pumpAndSettle();
      await t.tap(find.text('Fly'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.last.exerciseId, 'fly');
      expect(ctx.repo.active!.currentExerciseId, 'fly');
      expect(find.text('FLY'), findsOneWidget);
      double x(String k) => t.getTopLeft(find.byKey(Key(k))).dx;
      expect(x('rail-plank'), lessThan(x('rail-fly')));
      expect(x('rail-fly'), lessThan(x('rail-add')));
    });

    testWidgets('in-workout add page lists recent exercises not in plan', (t) async {
      final flyLoad = Completer<List<ExerciseOption>>();
      final ctx = await _pump(
        t,
        family: ThemeFamily.canli,
        recentExercises: [_catalog['bench']!, _catalog['fly']!, _catalog['db_curl']!],
        searchCall: (q) => switch (q) {
          'd' => Future.value([_catalog['dips']!, _catalog['db_curl']!]),
          'da' => flyLoad.future,
          _ => Future.value(const []),
        },
      );
      await t.tap(find.byKey(const Key('rail-add')));
      await t.pumpAndSettle();

      expect(find.text('Son yaptıkların'), findsOneWidget);
      expect(find.text('Fly'), findsOneWidget);
      expect(find.text('Dambıl Curl'), findsOneWidget);
      // Plandaki Bench Press varsayılan listede gösterilmez.
      expect(find.text('Bench Press'), findsNothing);

      // Arama sırasında önceki sonuçlar yüklenirken korunur.
      await t.enterText(find.byType(TextField), 'd');
      await t.pump(const Duration(milliseconds: 150));
      await t.pumpAndSettle();
      expect(find.text('Dips'), findsOneWidget);
      expect(find.text('Dambıl Curl'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'da');
      await t.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('exercise-search-progress')), findsOneWidget);
      expect(find.text('Dips'), findsOneWidget);
      expect(find.text('Dambıl Curl'), findsOneWidget);

      flyLoad.complete([_catalog['db_curl']!]);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('exercise-search-progress')), findsNothing);
      expect(find.text('Dambıl Curl'), findsOneWidget);
      expect(find.text('Dips'), findsNothing);

      await t.tap(find.text('Dambıl Curl'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.last.exerciseId, 'db_curl');
    });
  });

  group('Set sayısı –/+', () {
    testWidgets('+ her an görünür, hedefi artırır', (t) async {
      final ctx = await _pump(t);
      expect(find.text('+ Set'), findsNothing); // sondaki "+ Set" kaldırıldı
      expect(find.textContaining('SET 1/3'), findsOneWidget);
      await t.tap(_btn('set sayısını artır'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.first.targetSets, 4);
      expect(find.textContaining('SET 1/4'), findsOneWidget);
    });

    testWidgets('hedef dolunca + ile bir set daha yapılır', (t) async {
      final ctx = await _pump(t, sets: [_set('bench', 1), _set('bench', 2), _set('bench', 3)]);
      await t.tap(_btn('set sayısını artır'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.first.targetSets, 4);
      expect(find.textContaining('SET 4/4'), findsOneWidget);
      expect(_enabled(t), isTrue);
    });

    testWidgets('2 set yapılmışken – hareketi bitirir; sıradaki harekete geçilir', (t) async {
      final ctx = await _pump(t, sets: [_set('bench', 1), _set('bench', 2)]);
      expect(_enabled(t), isTrue);
      await t.tap(_btn('set sayısını azalt'));
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.first.targetSets, 2);
      expect(find.textContaining('SET 2/2'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sıradaki hareket'), findsOneWidget);
      // Yapılan set sayısının altına inmez: – pasif.
      expect(
        t.getSemantics(_btn('set sayısını azalt')),
        matchesSemantics(label: 'set sayısını azalt', isButton: true, hasEnabledState: true),
      );
    });

    testWidgets('–/+ dokunma alanı ≥ 48 dp', (t) async {
      await _pump(t);
      for (final l in ['set sayısını azalt', 'set sayısını artır']) {
        final s = t.getSize(_btn(l));
        expect(s.width, greaterThanOrEqualTo(48));
        expect(s.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('50 sette + pasif', (t) async {
      final ctx = await _pump(t, sets: [for (var i = 1; i <= 50; i++) _set('bench', i)]);
      await t.tap(_btn('set sayısını artır'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.first.targetSets, 3);
    });
  });

  group('Takip tipine göre', () {
    testWidgets('vücut ağırlığında ağırlık alanı yok', (t) async {
      await _pump(t, plan: const [_dips]);
      expect(_btn('ağırlığı artır'), findsNothing);
      expect(_btn('tekrarı artır'), findsOneWidget);
    });

    testWidgets('dambıl hareketinde tek dambıl etiketi görünür; semantikte yer alır', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, plan: const [_dbCurl]);
      expect(find.text('tek dambıl'), findsOneWidget);
      expect(
        t.getSemantics(find.bySemanticsLabel('boş kg, tek dambıl')),
        matchesSemantics(
          label: 'boş kg, tek dambıl',
          hint: 'Değer girmek için dokun',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('barbell hareketinde tek dambıl etiketi yok', (t) async {
      await _pump(t, plan: const [_bench]);
      expect(find.text('tek dambıl'), findsNothing);
    });

    testWidgets('süre –/+ 5 sn; Başlat sayar, Durdur alana yazar', (t) async {
      final ctx = await _pump(t, plan: const [_plank]);
      expect(_btn('tekrarı artır'), findsNothing);
      await t.tap(_btn('süreyi artır'));
      await t.pump();
      expect(_value(t, 'duration'), '0:05');
      await t.tap(_btn('süreyi artır'));
      await t.tap(_btn('süreyi azalt'));
      await t.pump();
      expect(_value(t, 'duration'), '0:05');

      await t.tap(find.text('Başlat'));
      await t.pump();
      ctx.clock[0] = ctx.clock[0].add(const Duration(seconds: 42));
      await t.pump(const Duration(seconds: 1));
      expect(_value(t, 'duration'), '0:42');
      await t.tap(find.text('Durdur'));
      await t.pump();
      ctx.clock[0] = ctx.clock[0].add(const Duration(seconds: 10));
      await t.pump(const Duration(seconds: 1));
      expect(_value(t, 'duration'), '0:42');
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.durationSeconds, 42);
      expect(ctx.repo.active!.sets.single.reps, isNull);
    });
  });

  group('Geri tuşu', () {
    testWidgets('Antrenmanı bitir / devam sorar', (t) async {
      final ctx = await _pump(t);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Antrenmanı bitir?'), findsOneWidget);
      await t.tap(find.text('Devam et'));
      await t.pumpAndSettle();
      expect(find.text('BENCH PRESS'), findsOneWidget);
      expect(ctx.repo.calls, isNot(contains('finish')));
    });

    testWidgets('Bitir: set yoksa kaydedilmedi mesajı, antrenman sekmesine döner', (t) async {
      final ctx = await _pump(t);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Bitir'));
      await t.pumpAndSettle();
      expect(ctx.repo.calls, contains('finish'));
      expect(find.text('ANTRENMAN'), findsOneWidget);
      expect(find.text('Hiç set yok, antrenman kaydedilmedi.'), findsOneWidget);
    });

    testWidgets('Bitir: setliyse özet ekranına (oturum kimliğiyle) gider', (t) async {
      final ctx = await _pump(t, sets: [_set('bench', 1)]);
      ctx.repo.finishResult = const Saved(250);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Bitir'));
      await t.pumpAndSettle();
      expect(ctx.repo.calls, contains('finish'));
      expect(
        ctx.router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/antrenman/ozet/s1',
      );
      expect(find.text('Hiç set yok, antrenman kaydedilmedi.'), findsNothing);
    });
  });

  testWidgets('ekran açık kalır; çıkınca kapanır', (t) async {
    final ctx = await _pump(t);
    expect(ctx.awake.log, ['on']);
    ctx.router.go('/antrenman');
    await t.pumpAndSettle();
    expect(ctx.awake.log, ['on', 'off']);
  });

  testWidgets('–/+ semantik adları ve boyutları ≥ 60 dp', (t) async {
    await _pump(t);
    for (final label in ['ağırlığı azalt', 'ağırlığı artır', 'tekrarı azalt', 'tekrarı artır']) {
      final size = t.getSize(_btn(label));
      expect(size.width, greaterThanOrEqualTo(60), reason: label);
      expect(size.height, greaterThanOrEqualTo(60), reason: label);
    }
    expect(t.getSize(_complete).height, greaterThanOrEqualTo(60));
    expect(find.text('00:24:18'), findsOneWidget);
  });

  testWidgets('büyük yazıda taşma yok, rakamlar küçülmez', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(t);
    expect(t.takeException(), isNull);
    final style = t.widget<Text>(find.byKey(const Key('value-weight'))).style!;
    expect(style.fontSize, 44);
    expect(style.fontFamily, 'Doto');
  });

  for (final size in const [Size(360, 640), Size(800, 400), Size(1024, 1366)]) {
    for (final family in ThemeFamily.values) {
      for (final b in Brightness.values) {
        testWidgets('$size ${family.name} ${b.name}: taşma yok', (t) async {
          await _pump(t, size: size, family: family, brightness: b);
          expect(t.takeException(), isNull);
          expect(_complete, findsOneWidget);
        });
      }
    }
  }

  group('Fix 1: lb', () {
    testWidgets('boştan + ile 5, 10, 15, 20 (kayma yok)', (t) async {
      await _pump(t, plan: const [_fly], units: WeightUnit.lb);
      final seen = <String>[];
      for (var i = 0; i < 4; i++) {
        await t.tap(_btn('ağırlığı artır'));
        await t.pump();
        seen.add(_value(t, 'weight'));
      }
      // kablo lb adımı 10; barbell'i aşağıda deneriz
      expect(seen, ['10', '20', '30', '40']);
    });

    testWidgets('135 lb ön dolum (61,2 kg) 140 önerir; + 145; tamamlanınca kg yazılır', (t) async {
      final ctx = await _pump(
        t,
        units: WeightUnit.lb,
        benchLast: [_set('bench', 1, kg: 61.2), _set('bench', 2, kg: 61.2)],
      );
      expect(_value(t, 'weight'), '140');
      expect(find.text('LB'), findsOneWidget);
      expect(find.text('Geçen sefer 135 × 8 · bugün 140 × 8 dene'), findsOneWidget);
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.single.weightKg, 63.5);
      await t.tap(_btn('ağırlığı artır'));
      await t.pump();
      expect(_value(t, 'weight'), '145');
      for (var i = 0; i < 4; i++) {
        await t.tap(_btn('ağırlığı artır'));
      }
      await t.pump();
      expect(_value(t, 'weight'), '165');
    });

    testWidgets('barbell lb: boştan 5, 10, 15, 20', (t) async {
      await _pump(t, units: WeightUnit.lb, benchLast: const []);
      final seen = <String>[];
      for (var i = 0; i < 4; i++) {
        await t.tap(_btn('ağırlığı artır'));
        await t.pump();
        seen.add(_value(t, 'weight'));
      }
      expect(seen, ['5', '10', '15', '20']);
    });
  });

  testWidgets('Fix 2: tamamlanan set noktasından silinip Geri al basılırsa önceki set kalır', (
    t,
  ) async {
    final ctx = await _pump(t, sets: [_set('bench', 1)]);
    await t.tap(_complete);
    await t.pumpAndSettle();
    expect(ctx.repo.active!.sets, hasLength(2));
    await t.tap(_btn('Set 2, tamamlandı, düzenle'));
    await t.pumpAndSettle();
    await t.tap(find.text('Seti sil'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Sil'));
    await t.pumpAndSettle();
    expect(ctx.repo.active!.sets.map((s) => s.id), ['old-bench-1']);
    expect(find.text('Geri al'), findsOneWidget);
    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();
    expect(ctx.repo.active!.sets.map((s) => s.id), ['old-bench-1']);
  });

  group('Fix 3: hata kurtarma', () {
    testWidgets('completeSet bir kez hata verir: mesaj, durum yenilenir, ikinci dokunuş yazar', (
      t,
    ) async {
      final ctx = await _pump(t);
      // Bellekteki durum eskidi: diskte zaten bir set var.
      ctx.repo.active = ctx.repo.active!.logSet(_set('bench', 1));
      ctx.repo.failNextComplete = true;
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(find.text('Set kaydedilemedi. Tekrar dene.'), findsOneWidget);
      expect(ctx.repo.calls.where((c) => c == 'load'), hasLength(2));
      expect(find.textContaining('SET 2/3'), findsOneWidget);
      await t.tap(_complete);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.sets.map((s) => s.setIndex), [1, 2]);
      expect(t.takeException(), isNull);
    });

    testWidgets('şeritte geçiş hatası yakalanır ve gösterilir', (t) async {
      final ctx = await _pump(t);
      ctx.repo.failNextSelect = true;
      await t.ensureVisible(find.byKey(const Key('rail-dips')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('rail-dips')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('İşlem yapılamadı. Tekrar dene.'), findsOneWidget);
    });
  });

  group('Öneri ve neden satırı', () {
    ExerciseHistory dipsHistory({
      List<int> last = const [8, 8],
      List<int> previous = const [8, 8],
      Duration age = const Duration(days: 3),
    }) => ExerciseHistory(
      last: [for (var i = 0; i < last.length; i++) _set('dips', i + 1, kg: null, reps: last[i])],
      previous: [
        for (var i = 0; i < previous.length; i++) _set('dips', i + 1, kg: null, reps: previous[i]),
      ],
      lastAt: _t0.subtract(age),
    );

    testWidgets('öneri kutuya dolu gelir', (t) async {
      await _pump(t, plan: const [_dips], histories: {'dips': dipsHistory()});
      expect(_value(t, 'reps'), '9');
      expect(find.text('Geçen sefer 8 · bugün 9 dene'), findsOneWidget);
    });

    testWidgets('temkin satırı', (t) async {
      await _pump(
        t,
        plan: const [_dips],
        histories: {'dips': dipsHistory(age: const Duration(days: 30))},
      );
      expect(_value(t, 'reps'), '8');
      expect(find.text('Bir süredir yapmadın · geçen seferki gibi'), findsOneWidget);
    });

    testWidgets('aynı kalınca geçen sefer metni görünür', (t) async {
      await _pump(
        t,
        plan: const [_dips],
        histories: {
          'dips': dipsHistory(last: const [8, 7], previous: const [8, 8]),
        },
      );
      expect(_value(t, 'reps'), '8');
      expect(find.text('Geçen sefer: 8 · 7'), findsOneWidget);
    });

    testWidgets('ilk kez yapılan harekette ilk kez metni korunur', (t) async {
      await _pump(t, plan: const [_fly]);
      expect(find.text('İlk kez: değerleri –/+ ile gir.'), findsOneWidget);
    });

    testWidgets('taslak öneriyi ezer', (t) async {
      final ctx = await _pump(t, plan: const [_dips], histories: {'dips': dipsHistory()});
      expect(_value(t, 'reps'), '9');
      await t.tap(_btn('tekrarı artır'));
      await t.pump();
      expect(_value(t, 'reps'), '10');

      ctx.container.invalidate(exerciseHistoryProvider('dips'));
      await t.pumpAndSettle();
      expect(_value(t, 'reps'), '10');
      expect(find.text('Geçen sefer 8 · bugün 9 dene'), findsOneWidget);
    });

    testWidgets('sağlayıcı sonradan yüklense de taslak korunur', (t) async {
      final completer = Completer<ExerciseHistory>();
      await _pump(t, plan: const [_dips], historyLoader: (_) => completer.future);
      expect(_value(t, 'reps'), '–');
      await t.tap(_btn('tekrarı artır'));
      await t.pump();
      expect(_value(t, 'reps'), '1');

      completer.complete(dipsHistory());
      await t.pumpAndSettle();
      expect(_value(t, 'reps'), '1');
      expect(find.text('Geçen sefer 8 · bugün 9 dene'), findsOneWidget);
    });
  });

  group('Rekor kutlaması', () {
    ExerciseHistory dips11History() => ExerciseHistory(
      last: [_set('dips', 1, kg: null, reps: 11)],
      previous: [_set('dips', 1, kg: null, reps: 11)],
      lastAt: _t0.subtract(const Duration(days: 3)),
    );

    testWidgets('geçmiş en iyi 11, kutuda 12: banner dolar ve 120 ms arayla iki heavyImpact', (
      t,
    ) async {
      final ctx = await _pump(
        t,
        plan: const [_dips],
        histories: {'dips': dips11History()},
        exerciseSets: {
          'dips': [_set('dips', 1, kg: null, reps: 11)],
        },
      );
      expect(_value(t, 'reps'), '12');

      await t.tap(_complete);
      await t.pump();
      await t.pump();

      final banner = ctx.container.read(recordBannerProvider);
      expect(banner, isNotNull);
      expect(banner!.exerciseId, 'dips');
      expect(banner.metric, RecordMetric.reps);
      expect(banner.value, 12);
      expect(banner.previous, 11);
      expect(ctx.haptics, ['HapticFeedbackType.heavyImpact']);

      await t.pump(const Duration(milliseconds: 120));
      expect(ctx.haptics, ['HapticFeedbackType.heavyImpact', 'HapticFeedbackType.heavyImpact']);
      await t.pumpAndSettle();
    });

    testWidgets('eşitlik rekor değildir: banner null, lightImpact', (t) async {
      final ctx = await _pump(
        t,
        plan: const [_dips],
        histories: {'dips': dips11History()},
        exerciseSets: {
          'dips': [_set('dips', 1, kg: null, reps: 11)],
        },
      );
      await t.tap(_btn('tekrarı azalt'));
      await t.pump();
      expect(_value(t, 'reps'), '11');

      await t.tap(_complete);
      await t.pumpAndSettle();

      expect(ctx.container.read(recordBannerProvider), isNull);
      expect(ctx.haptics, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('sağlayıcı hata verirse sessizce clear, set yine yazılır', (t) async {
      final ctx = await _pump(t, plan: const [_dips], failExerciseSets: true);
      ctx.container
          .read(recordBannerProvider.notifier)
          .show(
            const RecordBreak(
              exerciseId: 'dips',
              setId: 'old',
              metric: RecordMetric.reps,
              value: 10,
              previous: 9,
            ),
          );
      await t.tap(_btn('tekrarı artır'));
      await t.pump();

      await t.tap(_complete);
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(ctx.repo.active!.sets, hasLength(1));
      expect(ctx.container.read(recordBannerProvider), isNull);
      expect(ctx.haptics, ['HapticFeedbackType.lightImpact']);
    });
  });

  group('Hareket listesi', () {
    Future<void> openList(WidgetTester t) async {
      await t.tap(find.byTooltip('Tüm liste'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    }

    testWidgets('removing every exercise shows the empty plan state', (t) async {
      final ctx = await _pump(t);
      await openList(t);
      for (final id in const ['bench', 'dips', 'plank']) {
        await t.tap(find.byKey(Key('remove-$id')));
        await t.pumpAndSettle();
      }
      expect(ctx.repo.active!.plan, isEmpty);
      expect(ctx.repo.active!.currentExerciseId, isNull);
      if (find.byType(BottomSheet).evaluate().isNotEmpty) {
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();
      }
      expect(find.text('Başlamak için aşağıdan hareket ekle.'), findsOneWidget);
    });

    testWidgets('list sheet removes exercise without sets', (t) async {
      final ctx = await _pump(t);
      await openList(t);

      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.text('Bench Press')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Dips')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Plank')), findsOneWidget);

      await t.tap(find.byKey(const Key('remove-bench')));
      await t.pumpAndSettle();

      expect(ctx.repo.active!.plan.map((p) => p.exerciseId).toList(), ['dips', 'plank']);
      expect(ctx.repo.active!.currentExerciseId, 'dips');
      expect(ctx.repo.calls, contains('savePlan'));
      expect(find.descendant(of: sheet, matching: find.text('Bench Press')), findsNothing);
      expect(find.descendant(of: sheet, matching: find.text('Dips')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Plank')), findsOneWidget);
      expect(find.text('DİPS'), findsOneWidget);
    });

    testWidgets('no remove button for exercise with sets', (t) async {
      await _pump(t, sets: [_set('bench', 1), _set('bench', 2)]);
      await openList(t);

      final sheet = find.byType(BottomSheet);
      expect(find.byKey(const Key('remove-bench')), findsNothing);
      expect(find.descendant(of: sheet, matching: find.text('2/3')), findsOneWidget);
      expect(find.byKey(const Key('remove-dips')), findsOneWidget);
      expect(find.byKey(const Key('remove-plank')), findsOneWidget);
    });

    testWidgets('move down reorders plan', (t) async {
      final ctx = await _pump(t);
      await openList(t);

      final sheet = find.byType(BottomSheet);
      expect(t.widget<IconButton>(find.byKey(const Key('move-up-bench'))).onPressed, isNull);
      expect(t.widget<IconButton>(find.byKey(const Key('move-down-plank'))).onPressed, isNull);
      expect(
        t.getTopLeft(find.descendant(of: sheet, matching: find.text('Bench Press'))).dy,
        lessThan(t.getTopLeft(find.descendant(of: sheet, matching: find.text('Dips'))).dy),
      );

      await t.tap(find.byKey(const Key('move-down-bench')));
      await t.pumpAndSettle();

      expect(ctx.repo.active!.plan.map((p) => p.exerciseId).toList(), ['dips', 'bench', 'plank']);
      expect(ctx.repo.calls, contains('savePlan'));
      expect(
        t.getTopLeft(find.descendant(of: sheet, matching: find.text('Dips'))).dy,
        lessThan(t.getTopLeft(find.descendant(of: sheet, matching: find.text('Bench Press'))).dy),
      );
      expect(t.widget<IconButton>(find.byKey(const Key('move-up-dips'))).onPressed, isNull);
      expect(t.widget<IconButton>(find.byKey(const Key('move-up-bench'))).onPressed, isNotNull);

      // Sürükle-bırak (onReorderItem: düzeltilmiş indeks) ve 48 dp dokunma alanları.
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
      for (final key in const [Key('remove-dips'), Key('move-up-bench'), Key('move-down-bench')]) {
        final s = t.getSize(find.byKey(key));
        expect(s.width, greaterThanOrEqualTo(48));
        expect(s.height, greaterThanOrEqualTo(48));
      }
      t.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 1);
      await t.pumpAndSettle();
      expect(ctx.repo.active!.plan.map((p) => p.exerciseId).toList(), ['bench', 'dips', 'plank']);
    });

    testWidgets('tapping row selects exercise and closes sheet', (t) async {
      final ctx = await _pump(t);
      await openList(t);

      await t.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Plank')));
      await t.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(ctx.repo.active!.currentExerciseId, 'plank');
      expect(find.text('PLANK'), findsOneWidget);
    });
  });
}
