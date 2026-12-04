import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/food_providers.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/workout_providers.dart';
import 'package:missionfit/domain/food.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/tasks/tasks_screen.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../training/min_font.dart';

class _FakeTaskQueries extends Fake implements TaskQueries {
  _FakeTaskQueries({
    List<TaskItem> tasks = const [],
    List<TaskCompletion> completions = const [],
    List<DefaultTaskOption> defaults = const [],
    this.pendingStreams = false,
    this.failStreams = false,
  }) : tasks = List.of(tasks),
       completions = List.of(completions),
       defaults = List.of(defaults);

  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;
  final List<DefaultTaskOption> defaults;
  final bool pendingStreams;
  bool failStreams;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() => _changes.close();

  @override
  Stream<List<TaskItem>> watchTasks(String userId) async* {
    if (pendingStreams) {
      await Completer<void>().future;
      return;
    }
    if (failStreams) {
      throw StateError('disk');
    }
    yield List.of(tasks);
    await for (final _ in _changes.stream) {
      if (failStreams) throw StateError('disk');
      yield List.of(tasks);
    }
  }

  @override
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) async* {
    if (pendingStreams) {
      await Completer<void>().future;
      return;
    }
    if (failStreams) {
      throw StateError('disk');
    }
    List<TaskCompletion> inRange() => [
      for (final c in completions)
        if (c.localDate.compareTo(window.start) >= 0 && c.localDate.compareTo(window.end) <= 0) c,
    ];
    yield inRange();
    await for (final _ in _changes.stream) {
      if (failStreams) throw StateError('disk');
      yield inRange();
    }
  }

  @override
  Future<List<DefaultTaskOption>> defaultTasks() async => List.of(defaults);
}

class _CreatedCall {
  const _CreatedCall({
    required this.title,
    this.note,
    this.time,
    required this.repeat,
    required this.startDate,
    this.defaultTaskId,
  });

  final String title;
  final String? note;
  final String? time;
  final RepeatRule repeat;
  final LocalDate startDate;
  final String? defaultTaskId;
}

class _FakeTaskRepository extends Fake implements TaskRepository {
  _FakeTaskRepository(this.queries);

  final _FakeTaskQueries queries;
  final List<_CreatedCall> created = [];
  final List<(String, LocalDate, bool)> completedCalls = [];
  final List<(String, bool)> activeCalls = [];
  int _idSeq = 0;

  @override
  Future<String> create({
    required String title,
    String? note,
    String? time,
    required RepeatRule repeat,
    required LocalDate startDate,
    String? defaultTaskId,
  }) async {
    created.add(
      _CreatedCall(
        title: title,
        note: note,
        time: time,
        repeat: repeat,
        startDate: startDate,
        defaultTaskId: defaultTaskId,
      ),
    );
    final id = 'created-${++_idSeq}';
    String? slug;
    for (final d in queries.defaults) {
      if (d.id == defaultTaskId) {
        slug = d.slug;
        break;
      }
    }
    queries.tasks.add(
      TaskItem(
        def: TaskDef(
          id: id,
          title: title,
          time: time,
          repeatRule: repeat,
          startDate: startDate,
          isActive: true,
        ),
        note: note,
        defaultSlug: slug,
      ),
    );
    queries.notify();
    return id;
  }

  @override
  Future<void> setCompleted(String taskId, LocalDate date, {required bool completed}) async {
    completedCalls.add((taskId, date, completed));
    queries.completions.removeWhere((c) => c.taskId == taskId && c.localDate == date);
    if (completed) {
      queries.completions.add(TaskCompletion(taskId, date));
    }
    queries.notify();
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    activeCalls.add((id, active));
    final idx = queries.tasks.indexWhere((t) => t.def.id == id);
    if (idx >= 0) {
      final old = queries.tasks[idx];
      queries.tasks[idx] = TaskItem(
        def: TaskDef(
          id: old.def.id,
          title: old.def.title,
          time: old.def.time,
          repeatRule: old.def.repeatRule,
          startDate: old.def.startDate,
          isActive: active,
        ),
        note: old.note,
        defaultSlug: old.defaultSlug,
      );
      queries.notify();
    }
  }
}

class _TestToday extends TodayNotifier {
  _TestToday(this._initial);
  final Today _initial;

  @override
  Today build() => _initial;

  void setToday(Today next) {
    state = next;
  }
}

const _todayDate = '2026-12-04'; // Cuma

TaskItem _task(
  String id,
  String title, {
  String? time = '09:00',
  RepeatRule repeat = const Daily(),
  LocalDate startDate = '2026-11-01',
  bool isActive = true,
  String? note,
  String? defaultSlug,
}) => TaskItem(
  def: TaskDef(
    id: id,
    title: title,
    time: time,
    repeatRule: repeat,
    startDate: startDate,
    isActive: isActive,
  ),
  note: note,
  defaultSlug: defaultSlug,
);

Profile _profile({int? proteinTargetG = 140, WeekStartsOn weekStartsOn = WeekStartsOn.monday}) =>
    Profile(
      userId: 'u1',
      proteinTargetG: proteinTargetG,
      weekStartsOn: weekStartsOn,
      timezone: 'Europe/Istanbul',
      createdAt: '2026-01-01',
      updatedAt: '2026-01-01',
    );

const _defaultOptions = [
  DefaultTaskOption(
    id: 'dt-workout',
    slug: 'workout-3x',
    titleTr: 'Antrenman yap',
    category: 'hareket',
    suggestedTime: '18:30',
    repeatRule: Weekly([1, 3, 5]),
  ),
  DefaultTaskOption(
    id: 'dt-walk',
    slug: 'walk-30',
    titleTr: '30 dk yürüyüş',
    category: 'hareket',
    suggestedTime: '17:30',
    repeatRule: Daily(),
  ),
  DefaultTaskOption(
    id: 'dt-protein',
    slug: 'protein-goal',
    titleTr: 'Protein hedefi',
    category: 'beslenme',
    suggestedTime: null,
    repeatRule: Daily(),
  ),
  DefaultTaskOption(
    id: 'dt-water',
    slug: 'water-2l',
    titleTr: '2 litre su',
    category: 'saglik',
    suggestedTime: null,
    repeatRule: Daily(),
  ),
  DefaultTaskOption(
    id: 'dt-book',
    slug: 'read-10',
    titleTr: '10 sayfa kitap',
    category: 'zihin',
    suggestedTime: '22:00',
    repeatRule: Daily(),
  ),
];

class _PumpResult {
  const _PumpResult({
    required this.container,
    required this.queries,
    required this.repo,
    required this.prefs,
  });

  final ProviderContainer container;
  final _FakeTaskQueries queries;
  final _FakeTaskRepository repo;
  final SharedPreferences prefs;
}

Future<_PumpResult> _pump(
  WidgetTester tester, {
  List<TaskItem> tasks = const [],
  List<TaskCompletion> completions = const [],
  List<DefaultTaskOption> defaults = _defaultOptions,
  _FakeTaskQueries? queries,
  _FakeTaskRepository? repo,
  Today today = const Today(date: _todayDate, minutes: 10 * 60),
  int completedWorkouts = 0,
  List<LoggedFood> todayFoods = const [],
  Profile? profile,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool disableAnimations = false,
  bool settle = true,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();

  final resolvedQueries =
      queries ?? _FakeTaskQueries(tasks: tasks, completions: completions, defaults: defaults);
  addTearDown(resolvedQueries.dispose);
  final resolvedRepo = repo ?? _FakeTaskRepository(resolvedQueries);

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      signedInUserIdProvider.overrideWithValue('u1'),
      profileProvider.overrideWith((ref) => Stream.value(profile ?? _profile())),
      todayProvider.overrideWith(() => _TestToday(today)),
      taskQueriesProvider.overrideWithValue(resolvedQueries),
      taskRepositoryProvider.overrideWithValue(resolvedRepo),
      completedSessionCountProvider.overrideWith((ref, date) => Stream.value(completedWorkouts)),
      dayFoodsProvider.overrideWith(
        (ref, date) => Stream.value(date == today.date ? todayFoods : const []),
      ),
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
        home: const TasksScreen(),
      ),
    ),
  );

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }

  return _PumpResult(container: container, queries: resolvedQueries, repo: resolvedRepo, prefs: sp);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('empty state chips add task in one tap', (t) async {
    final res = await _pump(t, tasks: const []);

    expect(find.byKey(const Key('tasks-empty')), findsOneWidget);
    expect(find.text('Küçük görevler, büyük alışkanlık.'), findsOneWidget);
    expect(find.text('Hareket'), findsOneWidget);
    expect(find.text('Beslenme'), findsOneWidget);
    expect(find.text('Zihin ve uyku'), findsOneWidget);
    expect(find.text('Sağlık'), findsOneWidget);
    expect(find.text('OTO'), findsNWidgets(2));
    expect(find.text('Kendi görevini ekle'), findsOneWidget);

    await t.tap(find.byKey(const Key('default-task-workout-3x')));
    await t.pumpAndSettle();

    expect(res.repo.created, hasLength(1));
    final c = res.repo.created.single;
    expect(c.title, 'Antrenman yap');
    expect(c.time, '18:30');
    expect(c.repeat, const Weekly([1, 3, 5]));
    expect(c.startDate, _todayDate);
    expect(c.defaultTaskId, 'dt-workout');

    expect(find.byKey(const Key('tasks-empty')), findsNothing);
    expect(find.text('Antrenman yap'), findsWidgets);
  });

  testWidgets('loading shows skeleton', (t) async {
    await _pump(t, queries: _FakeTaskQueries(pendingStreams: true), settle: false);
    await t.pump();
    expect(find.byKey(const Key('tasks-skeleton')), findsOneWidget);
  });

  testWidgets('load error offers retry', (t) async {
    final q = _FakeTaskQueries(
      tasks: [_task('t1', 'Vitamin al', time: '09:00')],
      failStreams: true,
    );
    await _pump(t, queries: q);
    expect(find.text('Görevler yüklenemedi.'), findsOneWidget);
    q.failStreams = false;
    await t.tap(find.text('Tekrar dene'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('task-t1')), findsOneWidget);
  });

  testWidgets('tapping row completes and undoes', (t) async {
    final res = await _pump(
      t,
      tasks: [_task('t1', 'Vitamin al', time: '09:00')],
      completions: const [],
    );

    final row = find.byKey(const Key('task-t1'));
    expect(row, findsOneWidget);
    expect(t.getSemantics(row).flagsCollection.isChecked, CheckedState.isFalse);
    expect(
      t.getSemantics(row).label,
      'Vitamin al, 09:00 · her gün · gecikti, son 7 günde 0, tamamlanmadı',
    );

    await t.tap(row);
    await t.pumpAndSettle();

    expect(res.repo.completedCalls, [('t1', _todayDate, true)]);
    expect(t.getSemantics(row).flagsCollection.isChecked, CheckedState.isTrue);
    expect(t.getSemantics(row).label, 'Vitamin al, 09:00 · her gün, son 7 günde 1, tamamlandı');

    await t.tap(row);
    await t.pumpAndSettle();

    expect(res.repo.completedCalls, [('t1', _todayDate, true), ('t1', _todayDate, false)]);
    expect(t.getSemantics(row).flagsCollection.isChecked, CheckedState.isFalse);
  });

  testWidgets('auto row tap explains and does not complete', (t) async {
    final res = await _pump(
      t,
      tasks: [
        _task('t-auto', 'Antrenman yap', time: '18:30', defaultSlug: 'workout-3x'),
        _task('t-pro', 'Protein hedefi', time: null, defaultSlug: 'protein-goal'),
      ],
      todayFoods: [
        LoggedFood(
          id: 'f1',
          date: _todayDate,
          meal: Meal.lunch,
          name: 'Tavuk',
          amount: 200,
          unit: AmountUnit.g,
          grams: 200,
          kcal: 400,
          protein: 92,
          carb: 0,
          fat: 10,
          loggedAt: DateTime.utc(2026, 12, 4, 12, 0),
        ),
      ],
    );

    expect(find.text('92 / 140 g'), findsOneWidget);

    await t.tap(find.byKey(const Key('task-t-auto')));
    await t.pumpAndSettle();

    expect(res.repo.completedCalls, isEmpty);
    expect(find.text('Bugün bir antrenman bitirince kendiliğinden tamamlanır.'), findsOneWidget);
  });

  testWidgets('auto task manual completion and undo updates prefs key', (t) async {
    final res = await _pump(
      t,
      tasks: [_task('t-auto', 'Antrenman yap', time: '18:30', defaultSlug: 'workout-3x')],
    );

    await t.longPress(find.byKey(const Key('task-t-auto')));
    await t.pumpAndSettle();

    expect(find.text('Bugün elle tamamla'), findsOneWidget);
    await t.tap(find.text('Bugün elle tamamla'));
    await t.pumpAndSettle();

    expect(res.prefs.getBool(autoTaskManualKey('t-auto', _todayDate)), isTrue);
    expect(res.repo.completedCalls, [('t-auto', _todayDate, true)]);

    await t.longPress(find.byKey(const Key('task-t-auto')));
    await t.pumpAndSettle();

    await t.tap(find.text('Bugünkü işareti kaldır'));
    await t.pumpAndSettle();

    expect(res.prefs.getBool(autoTaskManualKey('t-auto', _todayDate)), isNull);
    expect(res.repo.completedCalls.last, ('t-auto', _todayDate, false));
  });

  testWidgets('summary shows needed for streak', (t) async {
    await _pump(
      t,
      tasks: [for (var i = 1; i <= 6; i++) _task('t$i', 'Görev $i', time: null)],
      completions: const [
        TaskCompletion('t1', _todayDate),
        TaskCompletion('t2', _todayDate),
        TaskCompletion('t3', _todayDate),
      ],
    );

    final summary = find.byKey(const Key('task-summary'));
    expect(summary, findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('3/6')), findsOneWidget);
    expect(
      find.descendant(of: summary, matching: find.text('Seri için bugün 2 görev daha.')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);

    await t.tap(find.byKey(const Key('task-t4')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('task-t5')));
    await t.pumpAndSettle();

    expect(find.descendant(of: summary, matching: find.text('5/6')), findsOneWidget);
    expect(
      find.descendant(of: summary, matching: find.text('Bugün seriye sayıldı.')),
      findsOneWidget,
    );
  });

  testWidgets('next up shows nearest timed task', (t) async {
    await _pump(
      t,
      today: const Today(date: _todayDate, minutes: 16 * 60 + 20), // 16:20
      tasks: [
        _task('t-past', 'Sabah suyu', time: '08:00'),
        _task('t-done', 'Öğle yürüyüşü', time: '17:00'),
        _task('t-next', 'Antrenman yap', time: '18:30', defaultSlug: 'workout-3x'),
        _task('t-later', 'Kitap oku', time: '22:00'),
        _task('t-untimed', 'Su iç', time: null),
      ],
      completions: const [TaskCompletion('t-done', _todayDate)],
    );

    final nextUpCard = find.byKey(const Key('next-up'));
    expect(nextUpCard, findsOneWidget);
    expect(
      find.descendant(of: nextUpCard, matching: find.text('18:30 · Antrenman yap')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nextUpCard, matching: find.text('Sıradaki · 2 sa 10 dk sonra')),
      findsOneWidget,
    );
    expect(find.descendant(of: nextUpCard, matching: find.text('Otomatik')), findsOneWidget);
  });

  testWidgets('day done banner once', (t) async {
    final haptics = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments.toString());
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await _pump(
      t,
      tasks: [
        _task('t1', 'Vitamin al', time: '09:00'),
        _task('t2', 'Kitap oku', time: '22:00'),
      ],
      completions: const [
        TaskCompletion('t1', _todayDate),
        TaskCompletion('t2', '2026-12-01'),
        TaskCompletion('t1', '2026-12-01'),
        TaskCompletion('t1', '2026-12-02'),
        TaskCompletion('t1', '2026-12-03'),
      ],
    );

    expect(find.text('Bugün tamam.'), findsNothing);

    await t.tap(find.byKey(const Key('task-t2')));
    await t.pumpAndSettle();

    expect(find.text('Bugün tamam.'), findsOneWidget);
    expect(find.textContaining('Bu hafta en çok "Kitap oku" görevini aksattın.'), findsOneWidget);
    expect(haptics.where((h) => h == 'HapticFeedbackType.mediumImpact'), hasLength(1));

    // Geri alıp tekrar tamamlayınca orta titreşim ikinci kez tetiklenmez.
    await t.tap(find.byKey(const Key('task-t2')));
    await t.pumpAndSettle();
    expect(find.text('Bugün tamam.'), findsNothing);

    await t.tap(find.byKey(const Key('task-t2')));
    await t.pumpAndSettle();
    expect(find.text('Bugün tamam.'), findsOneWidget);
    expect(haptics.where((h) => h == 'HapticFeedbackType.mediumImpact'), hasLength(1));
  });

  testWidgets('groups by time of day', (t) async {
    await _pump(
      t,
      tasks: [
        _task('t-none', 'Su iç', time: null),
        _task('t-eve', 'Kitap oku', time: '21:00'),
        _task('t-aft', 'Yürüyüş', time: '14:00'),
        _task('t-mor', 'Vitamin', time: '08:30'),
      ],
    );

    final morY = t.getTopLeft(find.text('Sabah')).dy;
    final aftY = t.getTopLeft(find.text('Öğleden sonra')).dy;
    final eveY = t.getTopLeft(find.text('Akşam')).dy;
    final noneY = t.getTopLeft(find.text('Saatsiz')).dy;

    expect(morY, lessThan(aftY));
    expect(aftY, lessThan(eveY));
    expect(eveY, lessThan(noneY));

    // Mono temada başlıklar Türkçe büyük harf.
    await _pump(
      t,
      family: ThemeFamily.mono,
      tasks: [
        _task('t-none', 'Su iç', time: null),
        _task('t-eve', 'Kitap oku', time: '21:00'),
        _task('t-aft', 'Yürüyüş', time: '14:00'),
        _task('t-mor', 'Vitamin', time: '08:30'),
      ],
    );

    expect(find.text('SABAH'), findsOneWidget);
    expect(find.text('ÖĞLEDEN SONRA'), findsOneWidget);
    expect(find.text('AKŞAM'), findsOneWidget);
    expect(find.text('SAATSİZ'), findsOneWidget);
  });

  testWidgets('paused section collapsed', (t) async {
    await _pump(
      t,
      tasks: [
        _task('t1', 'Vitamin', time: '09:00', isActive: true),
        _task('t2', 'Eski alışkanlık', time: null, isActive: false),
      ],
    );

    expect(find.text('Durdurulanlar (1)'), findsOneWidget);
    expect(find.text('Eski alışkanlık'), findsNothing);

    await t.tap(find.byKey(const Key('paused-toggle')));
    await t.pumpAndSettle();

    expect(find.text('Eski alışkanlık'), findsOneWidget);
  });

  testWidgets('day rollover refreshes list', (t) async {
    final res = await _pump(
      t,
      today: const Today(date: '2026-12-04', minutes: 23 * 60 + 50), // Cuma
      tasks: [
        _task('t-daily', 'Vitamin al', time: '09:00', repeat: const Daily()),
        _task('t-sat', 'Hafta sonu koşusu', time: '10:00', repeat: const Weekly([6])), // Cumartesi
        _task('t-fri', 'Cuma işi', time: '23:55', repeat: const Once(), startDate: '2026-12-04'),
      ],
      completions: const [TaskCompletion('t-daily', '2026-12-04')],
    );

    expect(find.text('Vitamin al'), findsOneWidget);
    expect(find.text('Cuma işi'), findsOneWidget);
    expect(find.text('Hafta sonu koşusu'), findsNothing);
    expect(find.byKey(const Key('next-up')), findsOneWidget);
    expect(find.text('23:55 · Cuma işi'), findsOneWidget);
    expect(
      t.getSemantics(find.byKey(const Key('task-t-daily'))).flagsCollection.isChecked,
      CheckedState.isTrue,
    );

    // Gece yarısı Cumartesi 00:05 olur.
    (res.container.read(todayProvider.notifier) as _TestToday).setToday(
      const Today(date: '2026-12-05', minutes: 5),
    );
    await t.pumpAndSettle();

    expect(find.text('Cumartesi, 5 Aralık'), findsOneWidget);
    expect(find.text('Cuma işi'), findsNothing);
    expect(find.text('Hafta sonu koşusu'), findsOneWidget);
    expect(find.text('09:00 · Vitamin al'), findsOneWidget);
    expect(
      t.getSemantics(find.byKey(const Key('task-t-daily'))).flagsCollection.isChecked,
      CheckedState.isFalse,
    );
  });

  testWidgets('weekly sheet lists most missed neutrally', (t) async {
    const themeFamily = ThemeFamily.canli;
    const brightness = Brightness.dark;
    final theme = MfTheme.build(themeFamily, brightness, AccentColor.yesil);

    await _pump(
      t,
      family: themeFamily,
      brightness: brightness,
      tasks: [
        _task('t1', 'Vitamin al', time: '09:00'),
        _task('t2', '10 sayfa kitap oku', time: '22:00'),
      ],
      completions: const [
        // 30 Kas (Pzt) .. 4 Ara (Cum) = 5 gün
        TaskCompletion('t1', '2026-11-30'),
        TaskCompletion('t1', '2026-12-01'),
        TaskCompletion('t1', '2026-12-02'),
        TaskCompletion('t1', '2026-12-03'),
        TaskCompletion('t1', '2026-12-04'),
        TaskCompletion('t2', '2026-11-30'),
        TaskCompletion('t2', '2026-12-02'),
      ],
    );

    final row = find.byKey(const Key('weekly-summary-row'));
    await t.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(row);
    await t.pumpAndSettle();

    expect(find.text('Haftalık bakış'), findsOneWidget);
    expect(find.text('5/5'), findsOneWidget);
    final missedFinder = find.text('2/5 · en çok aksayan');
    expect(missedFinder, findsOneWidget);

    final missedText = t.widget<Text>(missedFinder);
    expect(missedText.style?.color, isNot(theme.danger));
    expect(missedText.style?.color, theme.textMuted);
  });

  testWidgets('no task text below 12pt', (t) async {
    await _pump(
      t,
      tasks: [
        _task('t1', 'Vitamin al', time: '09:00'),
        _task('t2', 'Protein hedefi', time: '13:00', defaultSlug: 'protein-goal'),
        _task('t3', 'Durdurulmuş', time: null, isActive: false),
      ],
      todayFoods: [
        LoggedFood(
          id: 'f1',
          date: _todayDate,
          meal: Meal.lunch,
          name: 'Tavuk',
          amount: 100,
          unit: AmountUnit.g,
          grams: 100,
          kcal: 200,
          protein: 50,
          carb: 0,
          fat: 5,
          loggedAt: DateTime.utc(2026, 12, 4, 12, 0),
        ),
      ],
    );
    expectNoTextBelow12(t);

    // Boş durumdaki çip ve etiketler de ≥ 12 pt olmalı.
    await _pump(t, tasks: const [], family: ThemeFamily.mono, brightness: Brightness.light);
    expectNoTextBelow12(t);
  });

  testWidgets('tap targets meet guideline', (t) async {
    await _pump(
      t,
      size: const Size(360, 740),
      tasks: [
        _task('t1', 'Vitamin al', time: '09:00'),
        _task('t2', 'Protein hedefi', time: '14:00', defaultSlug: 'protein-goal'),
        _task('t3', 'Eski', time: null, isActive: false),
      ],
    );

    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    // Boş durum ve büyük yazı ölçeğinde taşma olmamalı.
    await _pump(
      t,
      size: const Size(360, 740),
      textScale: 2.0,
      disableAnimations: true,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
      tasks: const [],
    );
    expect(t.takeException(), isNull);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  });
}
