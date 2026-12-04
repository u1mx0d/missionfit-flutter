import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse, NotificationResponseType;
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/data/notifications/notification_service.dart';
import 'package:missionfit/data/notifications/task_actions.dart';
import 'package:missionfit/data/sync/outbox.dart';
import 'package:missionfit/data/tasks/task_repository.dart';
import 'package:missionfit/domain/tasks.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

/// Eklentiye giden görev bildirimi çağrılarını kaydeden sahte platform.
class _FakePlatform implements NotificationsPlatform {
  final scheduledTasks = <ScheduledTask>[];
  final cancelled = <int>[];
  List<int> pending = [];

  @override
  Future<void> initialize(String smallIcon) async {}
  @override
  Future<void> createChannel({
    required String id,
    required String name,
    required Importance importance,
  }) async {}
  @override
  Future<void> createAlertChannel({
    required String id,
    required String name,
    required Int64List vibrationPattern,
  }) async {}
  @override
  Future<bool?> areEnabled() async => true;
  @override
  Future<bool?> requestPermission() async => true;
  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
  }) async {}
  @override
  Future<void> showCountdown(CountdownNotification n) async {}
  @override
  Future<void> scheduleExact(ScheduledAlert n) async {}
  @override
  Future<void> scheduleTask(ScheduledTask n) async => scheduledTasks.add(n);
  @override
  Future<List<int>> pendingIds() async => List.of(pending);
  @override
  Future<void> cancel(int id) async => cancelled.add(id);
  @override
  Future<void> cancelAll() async {}
  @override
  Future<String?> launchPayload() async => null;
  @override
  Stream<String?> get tappedPayloads => const Stream.empty();
}

NotificationResponse _response(String actionId, TaskPayload p) => NotificationResponse(
  notificationResponseType: NotificationResponseType.selectedNotificationAction,
  id: taskNotificationId('${p.taskId}:${p.localDate}'),
  actionId: actionId,
  payload: p.encode(),
);

void main() {
  setUpAll(tzdata.initializeTimeZones);

  final t0 = DateTime.utc(2026, 12, 4, 5, 50);

  group('TaskPayload ve bildirim kimliği', () {
    test('kodlanıp çözülür; bozuk yük null', () {
      const p = TaskPayload(taskId: 't1', localDate: '2026-12-04', userId: 'u1');
      expect(TaskPayload.tryDecode(p.encode()), p);
      expect(TaskPayload.tryDecode(null), isNull);
      expect(TaskPayload.tryDecode('{bozuk'), isNull);
      expect(TaskPayload.tryDecode('{"t":"","d":"2026-12-04","u":"u1"}'), isNull);
      expect(TaskPayload.tryDecode('{"t":"t1","d":"gecersiz","u":"u1"}'), isNull);
      expect(TaskPayload.tryDecode('{"t":"t1","d":"2026-12-04"}'), isNull);
    });

    test('taskNotificationId kararlı ve dinlenme/deneme kimlikleriyle çakışmaz', () {
      final id1 = taskNotificationId('t1:2026-12-04');
      final id2 = taskNotificationId('t1:2026-12-04');
      expect(id1, id2);
      expect(id1, greaterThanOrEqualTo(taskNotificationIdMin));
      expect(id1, isNot(restNotificationId));
      expect(id1, isNot(9001));
    });
  });

  group('LocalNotificationService · görev', () {
    late _FakePlatform platform;
    late LocalNotificationService service;

    setUp(() {
      platform = _FakePlatform();
      service = LocalNotificationService(platform, clock: () => t0);
    });

    test('scheduleTask görev kanalında Yaptım eylemiyle planlar', () async {
      final n = PlannedNotification(
        id: 't1:2026-12-04',
        taskId: 't1',
        title: 'Vitamin al',
        localDate: '2026-12-04',
        fireAt: t0,
      );

      await service.scheduleTask(
        n,
        title: '09:00 · Vitamin al',
        body: 'Serin 3 gün.',
        payload: 'p',
      );

      final scheduled = platform.scheduledTasks.single;
      expect(scheduled.id, taskNotificationId('t1:2026-12-04'));
      expect(scheduled.channelId, taskChannelId);
      expect(scheduled.channelName, taskChannelName);
      expect(scheduled.title, '09:00 · Vitamin al');
      expect(scheduled.body, 'Serin 3 gün.');
      expect(scheduled.at, t0);
      expect(scheduled.payload, 'p');
      expect(scheduled.actions, hasLength(1));
      expect(scheduled.actions.single.id, taskActionDone);
      expect(scheduled.actions.single.label, 'Yaptım');
      expect(scheduled.actions.single.cancelsNotification, isTrue);
    });

    test('scheduleTask includeDoneAction false iken eylem eklemez', () async {
      final n = PlannedNotification(
        id: 't2:2026-12-04',
        taskId: 't2',
        title: 'Antrenman yap',
        localDate: '2026-12-04',
        fireAt: t0,
      );

      await service.scheduleTask(
        n,
        title: '18:30 · Antrenman yap',
        body: 'Serin 1 gün.',
        payload: 'p2',
        includeDoneAction: false,
      );

      expect(platform.scheduledTasks.single.actions, isEmpty);
    });

    test('cancelTasks yalnızca görev bildirimlerini iptal eder, dinlenmeye dokunmaz', () async {
      final taskId1 = taskNotificationId('t1:2026-12-04');
      final taskId2 = taskNotificationId('t2:2026-12-05');
      platform.pending = [9001, restNotificationId, taskId1, taskId2];

      await service.cancelTasks();

      expect(platform.cancelled, [taskId1, taskId2]);
      expect(platform.cancelled, isNot(contains(restNotificationId)));
      expect(platform.cancelled, isNot(contains(9001)));
    });
  });

  group('Bildirimden Yaptım eylemi', () {
    late AppDatabase db;
    late OutboxRepository outbox;
    late TaskRepository repo;
    late _FakePlatform platform;
    late LocalNotificationService service;
    late DateTime now;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      outbox = OutboxRepository(db);
      now = DateTime.utc(2026, 12, 4, 6, 0);
      repo = TaskRepository(db, outbox, userId: 'u1', clock: () => now);
      platform = _FakePlatform();
      service = LocalNotificationService(platform, clock: () => now);
    });

    tearDown(() => db.close());

    TaskPayload payload() => const TaskPayload(taskId: 't1', localDate: '2026-12-04', userId: 'u1');

    test('background done action writes completion', () async {
      await db
          .into(db.tasks)
          .insert(
            TasksCompanion.insert(
              id: 't1',
              userId: 'u1',
              title: 'Vitamin al',
              startDate: '2026-12-01',
              createdAt: '2026-12-01T00:00:00Z',
              updatedAt: '2026-12-01T00:00:00Z',
            ),
          );

      await applyTaskAction(payload(), repo: repo, notifications: service);

      final expectedId = TaskRepository.completionId('t1', '2026-12-04');
      final rows = await db.select(db.taskCompletions).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, expectedId);
      expect(rows.single.userId, 'u1');
      expect(rows.single.taskId, 't1');
      expect(rows.single.localDate, '2026-12-04');

      final ops = await outbox.pending();
      expect(ops, hasLength(1));
      expect(ops.single.type, 'task_completions.upsert');
      expect(ops.single.key, 'task_completions:$expectedId');

      expect(platform.cancelled, [taskNotificationId('t1:2026-12-04')]);

      // Tekrar gelirse ikinci satır veya ikinci outbox işlemi açmaz.
      await applyTaskAction(payload(), repo: repo, notifications: service);
      expect(await db.select(db.taskCompletions).get(), hasLength(1));
      expect(await outbox.pending(), hasLength(1));
    });

    test('ana isolate açıksa eylem oraya iletilir, alındı gelince disk açılmaz', () async {
      final port = ReceivePort();
      addTearDown(port.close);
      final received = <TaskActionMessage>[];
      port.listen((m) {
        received.add(TaskActionMessage.fromPort(m)!);
        ackTaskMessage(m);
      });
      final applied = <TaskActionMessage>[];
      var stale = 0;

      await handleTaskResponse(
        _response(taskActionDone, payload()),
        mainPort: () => port.sendPort,
        applyInBackground: applied.add,
        onStalePort: () => stale++,
      );

      expect(received.single.payload, payload());
      expect(applied, isEmpty);
      expect(stale, 0);
    });

    test('kayıtlı kapı ölü → kayıt silinir, eylem arka planda uygulanır', () async {
      final dead = ReceivePort();
      addTearDown(dead.close);
      final applied = <TaskActionMessage>[];
      var stale = 0;

      await handleTaskResponse(
        _response(taskActionDone, payload()),
        mainPort: () => dead.sendPort,
        applyInBackground: applied.add,
        onStalePort: () => stale++,
        ackTimeout: const Duration(milliseconds: 50),
      );

      expect(stale, 1);
      expect(applied.single.payload, payload());
    });

    test('uygulama kapalıysa ve kapı yoksa arka planda uygulanır', () async {
      final applied = <TaskActionMessage>[];

      await handleTaskResponse(
        _response(taskActionDone, payload()),
        mainPort: () => null,
        applyInBackground: applied.add,
      );

      expect(applied.single.payload, payload());
    });

    test('ilgisiz eylem ve düz dokunuş yok sayılır', () async {
      final applied = <TaskActionMessage>[];
      await handleTaskResponse(
        const NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotification,
          id: 1,
        ),
        mainPort: () => null,
        applyInBackground: applied.add,
      );
      await handleTaskResponse(
        _response('rest_skip', payload()),
        mainPort: () => null,
        applyInBackground: applied.add,
      );
      expect(applied, isEmpty);
    });
  });
}
