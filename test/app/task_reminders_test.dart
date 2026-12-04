import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/task_reminders.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/notifications/task_actions.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/notification_settings.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

const _uid = 'u1';
const _ts = '2026-12-01T00:00:00Z';

class _ScheduledCall {
  const _ScheduledCall({
    required this.n,
    required this.title,
    required this.body,
    required this.payload,
    required this.includeDoneAction,
  });

  final PlannedNotification n;
  final String? title;
  final String body;
  final String payload;
  final bool includeDoneAction;
}

class _FakeNotifications extends Fake implements NotificationService {
  int cancelTasksCalls = 0;
  final cancelledTasks = <(String, LocalDate)>[];
  final scheduled = <_ScheduledCall>[];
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
  Future<void> cancelTasks() async {
    cancelTasksCalls++;
    scheduled.clear();
  }

  @override
  Future<void> cancelTask(String taskId, LocalDate localDate) async {
    cancelledTasks.add((taskId, localDate));
    scheduled.removeWhere((s) => s.n.taskId == taskId && s.n.localDate == localDate);
  }

  @override
  Future<void> scheduleTask(
    PlannedNotification n, {
    String? title,
    required String body,
    required String payload,
    bool includeDoneAction = true,
  }) async {
    scheduled.add(
      _ScheduledCall(
        n: n,
        title: title,
        body: body,
        payload: payload,
        includeDoneAction: includeDoneAction,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);

  late AppDatabase db;
  late SharedPreferences sp;
  late _FakeNotifications notifications;
  late DateTime now;
  late ProviderContainer c;

  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  Future<void> seedProfile({
    NotificationSettings settings = defaultNotificationSettings,
    String timezone = 'Europe/Istanbul',
  }) => db
      .into(db.profiles)
      .insertOnConflictUpdate(
        ProfilesCompanion.insert(
          userId: _uid,
          timezone: Value(timezone),
          notificationSettings: Value(jsonEncode(settings.toJson())),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedDefaultTask(String id, String slug, String title) => db
      .into(db.defaultTasks)
      .insert(
        DefaultTasksCompanion.insert(
          id: id,
          slug: slug,
          titleTr: title,
          category: 'hareket',
          createdAt: _ts,
        ),
      );

  Future<void> seedTask(
    String id,
    String title, {
    String? note,
    String? time,
    String repeatRule = '{"type":"daily"}',
    String startDate = '2026-12-01',
    String? defaultTaskId,
    bool isActive = true,
  }) => db
      .into(db.tasks)
      .insertOnConflictUpdate(
        TasksCompanion.insert(
          id: id,
          userId: _uid,
          title: title,
          note: Value(note),
          time: Value(time),
          repeatRule: Value(repeatRule),
          startDate: startDate,
          defaultTaskId: Value(defaultTaskId),
          isActive: Value(isActive),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedCompletion(String id, String taskId, LocalDate date) => db
      .into(db.taskCompletions)
      .insert(
        TaskCompletionsCompanion.insert(
          id: id,
          userId: _uid,
          taskId: taskId,
          localDate: date,
          completedAt: _ts,
          updatedAt: _ts,
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    // İstanbul 08:00 (05:00 UTC)
    now = DateTime.utc(2026, 12, 4, 5, 0);
    SharedPreferences.setMockInitialValues({});
    sp = await SharedPreferences.getInstance();
    notifications = _FakeNotifications();
    await seedProfile();
    await seedDefaultTask('dt-workout', 'workout-3x', 'Antrenman yap');

    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(sp),
        signedInUserIdProvider.overrideWithValue(_uid),
        clockProvider.overrideWithValue(() => now),
        notificationServiceProvider.overrideWithValue(notifications),
      ],
    );
    // Akış sağlayıcılarını ve otomatik senkronu başlat.
    c.listen(taskRemindersSyncProvider, (_, _) {});
    await settle();
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  group('TaskReminders', () {
    test('reschedule plans timed active tasks only', () async {
      await seedTask(
        'timed',
        'Vitamin al',
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await seedTask('untimed', 'Su iç', time: null);
      await seedTask('paused', 'Esneme', time: '10:00', isActive: false);
      await settle();

      expect(notifications.scheduled, hasLength(1));
      final call = notifications.scheduled.single;
      expect(call.n.taskId, 'timed');
      expect(call.n.localDate, '2026-12-04');
      expect(call.n.fireAt, DateTime.utc(2026, 12, 4, 5, 50)); // 09:00 - 10 dk İstanbul = 05:50 UTC
      expect(call.title, '09:00 · Vitamin al');
      expect(call.includeDoneAction, isTrue);

      final payload = TaskPayload.tryDecode(call.payload)!;
      expect(payload, const TaskPayload(taskId: 'timed', localDate: '2026-12-04', userId: _uid));
    });

    test('plan cancelled for paused task', () async {
      await seedTask(
        't1',
        'Vitamin al',
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await settle();
      expect(notifications.scheduled, hasLength(1));
      final cancelsBefore = notifications.cancelTasksCalls;

      await c.read(taskRepositoryProvider).setActive('t1', active: false);
      await settle();

      expect(notifications.cancelTasksCalls, greaterThan(cancelsBefore));
      expect(notifications.scheduled, isEmpty);
    });

    test('completed today not notified', () async {
      await seedTask('t1', 'Vitamin al', time: '09:00');
      await seedCompletion('c1', 't1', '2026-12-04');
      await settle();

      // Bugün (2026-12-04) için bildirim planlanmaz; yalnızca sonraki 6 gün planlanır.
      expect(notifications.scheduled.where((s) => s.n.localDate == '2026-12-04'), isEmpty);
      expect(notifications.scheduled, hasLength(6));
      expect(notifications.scheduled.first.n.localDate, '2026-12-05');
    });

    test('body includes note and streak', () async {
      // Dün ve evvelsi gün tam → seri 2 gün; bugün 3 planlı, 1 bitti → bugün 1/3 (henüz sayılmadı).
      await seedTask('done-task', 'Su iç', repeatRule: '{"type":"daily"}', startDate: '2026-12-02');
      await seedTask(
        'timed',
        'Vitamin al',
        note: 'Kışın enerjim düşmesin',
        time: '09:00:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await seedTask('extra', 'Esneme', repeatRule: '{"type":"once"}', startDate: '2026-12-04');
      await seedCompletion('c1', 'done-task', '2026-12-02');
      await seedCompletion('c2', 'done-task', '2026-12-03');
      await seedCompletion('c3', 'done-task', '2026-12-04');
      await settle();

      final call = notifications.scheduled.single;
      expect(call.title, '09:00 · Vitamin al');
      expect(call.body, '“Kışın enerjim düşmesin.” Serin 2 gün, bugün 1/3.');

      // Not yoksa yalnızca seri ve bugün durumu yazılır.
      await seedTask(
        'timed',
        'Vitamin al',
        note: null,
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await settle();

      expect(notifications.scheduled.single.body, 'Serin 2 gün, bugün 1/3.');
    });

    test('auto task has no done action', () async {
      await seedTask(
        't-auto',
        'Antrenman yap',
        time: '18:30',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
        defaultTaskId: 'dt-workout',
      );
      await settle();

      expect(notifications.scheduled, hasLength(1));
      expect(notifications.scheduled.single.title, '18:30 · Antrenman yap');
      expect(notifications.scheduled.single.includeDoneAction, isFalse);
    });

    test('disabled settings cancels all task notifications', () async {
      await seedTask(
        't1',
        'Vitamin al',
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await settle();
      expect(notifications.scheduled, hasLength(1));
      final cancelsBefore = notifications.cancelTasksCalls;

      await seedProfile(settings: const NotificationSettings(enabled: false, taskLeadMinutes: 10));
      await settle();

      expect(notifications.cancelTasksCalls, greaterThan(cancelsBefore));
      expect(notifications.scheduled, isEmpty);
    });

    test('taskLeadMinutes değişince bildirim saati güncellenir', () async {
      await seedTask(
        't1',
        'Vitamin al',
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await settle();
      expect(notifications.scheduled.single.n.fireAt, DateTime.utc(2026, 12, 4, 5, 50));

      await seedProfile(settings: const NotificationSettings(enabled: true, taskLeadMinutes: 30));
      await settle();
      expect(notifications.scheduled.single.n.fireAt, DateTime.utc(2026, 12, 4, 5, 30));
    });

    test('ensureTaskPermission ilk kez izin ister, tekrarında veya verilmişse istemez', () async {
      final reminders = c.read(taskRemindersProvider);

      // İzin belirsizken ister ve tercihi işaretler.
      await reminders.ensureTaskPermission();
      expect(notifications.requestPermissionCalls, 1);

      // Tekrar çağrıda yeniden sormaz.
      notifications.currentPermission = PermissionState.denied;
      await reminders.ensureTaskPermission();
      expect(notifications.requestPermissionCalls, 1);

      // İzin zaten verilmişse sormaz.
      await sp.remove(taskPermissionAskedKey);
      notifications.currentPermission = PermissionState.granted;
      await reminders.ensureTaskPermission();
      expect(notifications.requestPermissionCalls, 1);
    });

    test('uygulama açıkken porttan gelen Yaptım eylemini yazar ve yeniden planlar', () async {
      await seedTask(
        't1',
        'Vitamin al',
        time: '09:00',
        repeatRule: '{"type":"once"}',
        startDate: '2026-12-04',
      );
      await settle();
      expect(notifications.scheduled, hasLength(1));

      final port = IsolateNameServer.lookupPortByName(taskActionPortName)!;
      final reply = ReceivePort();
      addTearDown(reply.close);
      const payload = TaskPayload(taskId: 't1', localDate: '2026-12-04', userId: _uid);
      port.send(const TaskActionMessage(payload).toPort(reply.sendPort));

      expect(await reply.first.timeout(const Duration(seconds: 2)), isTrue);
      await settle();

      final rows = await db.select(db.taskCompletions).get();
      expect(rows, hasLength(1));
      expect(rows.single.taskId, 't1');
      expect(rows.single.localDate, '2026-12-04');
      expect(notifications.scheduled, isEmpty);
    });
  });
}
