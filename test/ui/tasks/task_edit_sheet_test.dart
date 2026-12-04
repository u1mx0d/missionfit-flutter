import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/task_reminders.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/domain/notification_settings.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/ui/tasks/task_edit_sheet.dart';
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
  }) : tasks = List.of(tasks),
       completions = List.of(completions),
       defaults = List.of(defaults);

  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;
  final List<DefaultTaskOption> defaults;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() => _changes.close();

  @override
  Stream<List<TaskItem>> watchTasks(String userId) async* {
    yield List.of(tasks);
    await for (final _ in _changes.stream) {
      yield List.of(tasks);
    }
  }

  @override
  Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window) async* {
    List<TaskCompletion> inRange() => [
      for (final c in completions)
        if (c.localDate.compareTo(window.start) >= 0 && c.localDate.compareTo(window.end) <= 0) c,
    ];
    yield inRange();
    await for (final _ in _changes.stream) {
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

class _UpdatedCall {
  const _UpdatedCall({
    required this.id,
    this.title,
    this.note,
    this.time,
    this.repeat,
    this.startDate,
  });

  final String id;
  final String? title;
  final String? note;
  final String? time;
  final RepeatRule? repeat;
  final LocalDate? startDate;
}

class _FakeTaskRepository extends Fake implements TaskRepository {
  _FakeTaskRepository(this.queries);

  static const _keep = Object();

  final _FakeTaskQueries queries;
  final List<_CreatedCall> created = [];
  final List<_UpdatedCall> updated = [];
  final List<(String, bool)> activeCalls = [];
  final List<String> deletedIds = [];
  final List<(TaskItem, List<TaskCompletion>)> restored = [];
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
  Future<void> update(
    TaskItem item, {
    String? title,
    Object? note = _keep,
    Object? time = _keep,
    RepeatRule? repeat,
    LocalDate? startDate,
    Object? defaultTaskId = _keep,
  }) async {
    final nextNote = note is String? ? note : item.note;
    final nextTime = time is String? ? time : item.def.time;
    updated.add(
      _UpdatedCall(
        id: item.def.id,
        title: title,
        note: nextNote,
        time: nextTime,
        repeat: repeat,
        startDate: startDate,
      ),
    );
    final idx = queries.tasks.indexWhere((t) => t.def.id == item.def.id);
    if (idx >= 0) {
      final old = queries.tasks[idx];
      queries.tasks[idx] = TaskItem(
        def: TaskDef(
          id: old.def.id,
          title: title ?? old.def.title,
          time: nextTime,
          repeatRule: repeat ?? old.def.repeatRule,
          startDate: startDate ?? old.def.startDate,
          isActive: old.def.isActive,
        ),
        note: nextNote,
        defaultSlug: old.defaultSlug,
      );
      queries.notify();
    }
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

  @override
  Future<void> delete(String id) async {
    deletedIds.add(id);
    queries.tasks.removeWhere((t) => t.def.id == id);
    queries.completions.removeWhere((c) => c.taskId == id);
    queries.notify();
  }

  @override
  Future<void> restore(TaskItem item, List<TaskCompletion> completions) async {
    restored.add((item, List.of(completions)));
    queries.tasks.removeWhere((t) => t.def.id == item.def.id);
    queries.tasks.add(item);
    for (final c in completions) {
      queries.completions.removeWhere((e) => e.taskId == c.taskId && e.localDate == c.localDate);
      queries.completions.add(c);
    }
    queries.notify();
  }
}

class _FakeNotifications extends Fake implements NotificationService {
  PermissionState currentPermission = PermissionState.unknown;
  PermissionState requestResult = PermissionState.granted;
  int requestPermissionCalls = 0;

  @override
  Future<PermissionState> permission() async => currentPermission;

  @override
  Future<PermissionState> requestPermission() async {
    requestPermissionCalls++;
    currentPermission = requestResult;
    return requestResult;
  }

  @override
  Future<void> cancelTasks() async {}

  @override
  Future<void> scheduleTask(
    PlannedNotification n, {
    String? title,
    required String body,
    required String payload,
    bool includeDoneAction = true,
  }) async {}
}

class _TestToday extends TodayNotifier {
  _TestToday(this._initial);
  final Today _initial;

  @override
  Today build() => _initial;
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

Profile _profile({int taskLeadMinutes = 10}) => Profile(
  userId: 'u1',
  timezone: 'Europe/Istanbul',
  notificationSettings: NotificationSettings(enabled: true, taskLeadMinutes: taskLeadMinutes),
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
);

const _defaultOptions = [
  DefaultTaskOption(
    id: 'dt-water',
    slug: 'water-2l',
    titleTr: '2 litre su',
    category: 'saglik',
    suggestedTime: null,
    repeatRule: Daily(),
  ),
  DefaultTaskOption(
    id: 'dt-vitamin',
    slug: 'vitamin',
    titleTr: 'Vitamin al',
    category: 'saglik',
    suggestedTime: '09:00',
    repeatRule: Daily(),
  ),
  DefaultTaskOption(
    id: 'dt-workout',
    slug: 'workout-3x',
    titleTr: 'Antrenman yap',
    category: 'hareket',
    suggestedTime: '18:30',
    repeatRule: Weekly([1, 3, 5]),
  ),
];

class _PumpResult {
  const _PumpResult({
    required this.container,
    required this.queries,
    required this.repo,
    required this.notifications,
    required this.prefs,
  });

  final ProviderContainer container;
  final _FakeTaskQueries queries;
  final _FakeTaskRepository repo;
  final _FakeNotifications notifications;
  final SharedPreferences prefs;
}

Future<_PumpResult> _pumpAndOpen(
  WidgetTester tester, {
  TaskItem? existing,
  List<TaskItem> tasks = const [],
  List<TaskCompletion> completions = const [],
  List<DefaultTaskOption> defaults = _defaultOptions,
  Profile? profile,
  bool permissionAskedBefore = false,
  ThemeFamily family = ThemeFamily.canli,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({if (permissionAskedBefore) taskPermissionAskedKey: true});
  final sp = await SharedPreferences.getInstance();

  final queries = _FakeTaskQueries(
    tasks: existing == null
        ? tasks
        : [existing, ...tasks.where((t) => t.def.id != existing.def.id)],
    completions: completions,
    defaults: defaults,
  );
  addTearDown(queries.dispose);
  final repo = _FakeTaskRepository(queries);
  final notifications = _FakeNotifications();

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      signedInUserIdProvider.overrideWithValue('u1'),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 4, 7, 0)),
      profileProvider.overrideWith((ref) => Stream.value(profile ?? _profile())),
      todayProvider.overrideWith(() => _TestToday(const Today(date: _todayDate, minutes: 10 * 60))),
      taskQueriesProvider.overrideWithValue(queries),
      taskRepositoryProvider.overrideWithValue(repo),
      notificationServiceProvider.overrideWithValue(notifications),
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
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                key: const Key('open-sheet'),
                onPressed: () => unawaited(showTaskEditSheet(ctx, existing: existing)),
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('open-sheet')));
  await tester.pumpAndSettle();

  return _PumpResult(
    container: container,
    queries: queries,
    repo: repo,
    notifications: notifications,
    prefs: sp,
  );
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('save disabled without title', (t) async {
    final res = await _pumpAndOpen(t);

    final saveBtn = find.byKey(const Key('task-save'));
    final innerSaveButton = find.descendant(of: saveBtn, matching: find.byType(FilledButton));
    expect(saveBtn, findsOneWidget);
    expect(t.widget<FilledButton>(innerSaveButton).onPressed, isNull);

    await t.tap(saveBtn);
    await t.pumpAndSettle();
    expect(res.repo.created, isEmpty);

    await t.enterText(find.byKey(const Key('task-title-field')), '   ');
    await t.pump();
    expect(t.widget<FilledButton>(innerSaveButton).onPressed, isNull);

    await t.enterText(find.byKey(const Key('task-title-field')), 'Su iç');
    await t.pump();
    expect(t.widget<FilledButton>(innerSaveButton).onPressed, isNotNull);
  });

  testWidgets('suggestion chip fills fields', (t) async {
    final res = await _pumpAndOpen(t);

    await t.ensureVisible(find.byKey(const Key('suggestion-chip-workout-3x')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('suggestion-chip-workout-3x')));
    await t.pumpAndSettle();

    final titleField = t.widget<TextField>(find.byKey(const Key('task-title-field')));
    expect(titleField.controller?.text, 'Antrenman yap');
    expect(find.text('18:30'), findsOneWidget);

    await t.tap(find.byKey(const Key('task-save')));
    await t.pumpAndSettle();

    expect(res.repo.created, hasLength(1));
    final c = res.repo.created.single;
    expect(c.title, 'Antrenman yap');
    expect(c.time, '18:30');
    expect(c.repeat, const Weekly([1, 3, 5]));
    expect(c.defaultTaskId, 'dt-workout');
  });

  testWidgets('weekly requires a day', (t) async {
    final res = await _pumpAndOpen(t);

    await t.enterText(find.byKey(const Key('task-title-field')), 'Koşu');
    await t.pump();

    await t.tap(find.text('Belirli günler'));
    await t.pumpAndSettle();

    final saveBtn = find.byKey(const Key('task-save'));
    final innerSaveButton = find.descendant(of: saveBtn, matching: find.byType(FilledButton));
    expect(t.widget<FilledButton>(innerSaveButton).onPressed, isNull);
    expect(find.text('En az 1 gün seç.'), findsOneWidget);

    await t.tap(find.byKey(const Key('weekday-1')));
    await t.pump();
    expect(t.widget<FilledButton>(innerSaveButton).onPressed, isNotNull);

    await t.tap(find.byKey(const Key('weekday-3')));
    await t.pump();
    await t.tap(saveBtn);
    await t.pumpAndSettle();

    expect(res.repo.created, hasLength(1));
    expect(res.repo.created.single.repeat, const Weekly([1, 3]));
  });

  testWidgets('save creates task with note and time', (t) async {
    final res = await _pumpAndOpen(t, profile: _profile(taskLeadMinutes: 15));

    expect(find.text('Bildirimde ve düzenlemede hatırlatılır.'), findsOneWidget);
    expect(find.text('15 dk önce hatırlatılır'), findsOneWidget);

    await t.enterText(find.byKey(const Key('task-title-field')), 'Vitamin al');
    await t.enterText(find.byKey(const Key('task-note-field')), 'Kışın enerjim düşmesin');
    await t.pump();

    await t.tap(find.byKey(const Key('task-time-picker')));
    await t.pumpAndSettle();
    await t.tap(find.text('Tamam'));
    await t.pumpAndSettle();

    expect(find.text('09:00'), findsOneWidget);

    await t.tap(find.byKey(const Key('task-save')));
    await t.pumpAndSettle();

    expect(res.repo.created, hasLength(1));
    final c = res.repo.created.single;
    expect(c.title, 'Vitamin al');
    expect(c.note, 'Kışın enerjim düşmesin');
    expect(c.time, '09:00');
    expect(c.repeat, const Daily());
    expect(c.startDate, _todayDate);
    expect(find.byKey(const Key('task-title-field')), findsNothing);
  });

  testWidgets('first timed task asks permission', (t) async {
    final res = await _pumpAndOpen(t);

    // Saatsiz görev izni tetiklemez.
    await t.enterText(find.byKey(const Key('task-title-field')), 'Su iç');
    await t.pump();
    await t.tap(find.byKey(const Key('task-save')));
    await t.pumpAndSettle();
    expect(res.notifications.requestPermissionCalls, 0);

    // İlk saatli görevde izin istenir.
    await t.tap(find.byKey(const Key('open-sheet')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('suggestion-chip-vitamin')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('task-save')));
    await t.pumpAndSettle();

    expect(res.notifications.requestPermissionCalls, 1);
    expect(res.prefs.getBool(taskPermissionAskedKey), isTrue);

    // İkinci saatli görevde tekrar istenmez.
    await t.tap(find.byKey(const Key('open-sheet')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('suggestion-chip-vitamin')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('task-save')));
    await t.pumpAndSettle();

    expect(res.notifications.requestPermissionCalls, 1);
  });

  testWidgets('edit pauses task', (t) async {
    final existing = _task('t1', 'Vitamin al', note: 'Enerji', time: '09:00');
    final res = await _pumpAndOpen(t, existing: existing);

    // Düzenlemede öneri çipleri görünmez.
    expect(find.byKey(const Key('suggestion-chip-vitamin')), findsNothing);
    expect(find.text('Durdur'), findsOneWidget);
    expect(find.text('Sil'), findsOneWidget);

    await t.tap(find.byKey(const Key('task-toggle-active')));
    await t.pumpAndSettle();

    expect(res.repo.activeCalls, [('t1', false)]);
    expect(find.byKey(const Key('task-title-field')), findsNothing);
  });

  testWidgets('delete then undo restores task and completions', (t) async {
    final existing = _task('t1', 'Vitamin al', time: '09:00', note: 'Kışın');
    const comp1 = TaskCompletion('t1', '2026-12-03');
    const comp2 = TaskCompletion('t1', '2026-12-04');
    final res = await _pumpAndOpen(t, existing: existing, completions: [comp1, comp2]);

    await t.scrollUntilVisible(
      find.byKey(const Key('task-delete')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(const Key('task-delete')));
    await t.pumpAndSettle();

    expect(res.repo.deletedIds, ['t1']);
    expect(res.queries.tasks, isEmpty);
    expect(res.queries.completions, isEmpty);
    expect(find.byKey(const Key('task-title-field')), findsNothing);

    expect(find.text('Görev silindi.'), findsOneWidget);
    expect(find.text('Geri al'), findsOneWidget);

    await t.tap(find.text('Geri al'));
    await t.pumpAndSettle();

    expect(res.repo.restored, hasLength(1));
    expect(res.repo.restored.single.$1.def.id, 't1');
    expect(res.repo.restored.single.$2.map((c) => c.localDate).toSet(), {
      '2026-12-03',
      '2026-12-04',
    });
    expect(res.queries.tasks, hasLength(1));
    expect(res.queries.completions, hasLength(2));
  });

  testWidgets('dismiss with changes asks confirmation', (t) async {
    final res = await _pumpAndOpen(t);

    await t.enterText(find.byKey(const Key('task-title-field')), 'Yeni alışkanlık');
    await t.pump();

    await t.tap(find.byKey(const Key('task-sheet-close')));
    await t.pumpAndSettle();

    expect(find.text('Değişiklikler kaydedilmesin mi?'), findsOneWidget);
    expect(find.text('Vazgeç'), findsOneWidget);
    expect(find.text('Kaydetme'), findsOneWidget);

    await t.tap(find.text('Vazgeç'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('task-title-field')), findsOneWidget);

    await t.tap(find.byKey(const Key('task-sheet-close')));
    await t.pumpAndSettle();
    await t.tap(find.text('Kaydetme'));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('task-title-field')), findsNothing);
    expect(res.repo.created, isEmpty);
  });

  testWidgets('no text below 12pt', (t) async {
    await _pumpAndOpen(t);
    expectNoTextBelow12(t);

    await _pumpAndOpen(
      t,
      existing: _task('t1', 'Vitamin al', repeat: const Weekly([1, 3, 5])),
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expectNoTextBelow12(t);
  });

  testWidgets('tap targets meet guideline', (t) async {
    await _pumpAndOpen(
      t,
      size: const Size(360, 740),
      existing: _task('t1', 'Vitamin al', repeat: const Weekly([1, 3, 5])),
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    await _pumpAndOpen(
      t,
      size: const Size(360, 740),
      textScale: 2.0,
      family: ThemeFamily.mono,
      brightness: Brightness.light,
    );
    expect(t.takeException(), isNull);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  });
}
