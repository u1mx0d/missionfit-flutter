import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/widgets.dart' show AppLifecycleListener, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notifications/task_actions.dart';
import '../domain/dates.dart';
import '../domain/notification_settings.dart';
import '../domain/streak.dart';
import '../domain/tasks.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'task_providers.dart';
import 'today_provider.dart';

/// İlk saatli görevde bildirim izninin bir kez sorulduğunu tutan yerel anahtar.
const taskPermissionAskedKey = 'taskPermissionAsked';

/// Bildirim başlığı: `"HH:MM · <title>"`.
String formatTaskNotificationTitle(String? time, String title) {
  final minutes = parseLocalTime(time);
  if (minutes == null) return title;
  return '${formatMinutesAsTime(minutes)} · $title';
}

/// Bildirim gövdesi: not varsa `“<note>.” Serin <n> gün, bugün <done>/<scheduled>.`,
/// yoksa `Serin <n> gün, bugün <done>/<scheduled>.`.
String formatTaskNotificationBody({
  String? note,
  required int streak,
  required int done,
  required int scheduled,
}) {
  final summary = 'Serin $streak gün, bugün $done/$scheduled.';
  final trimmed = note?.trim();
  if (trimmed == null || trimmed.isEmpty) return summary;
  final sentence = trimmed.endsWith('.') || trimmed.endsWith('!') || trimmed.endsWith('?')
      ? trimmed
      : '$trimmed.';
  return '“$sentence” $summary';
}

/// Görev bildirimlerini yeniden planlamak için gereken anlık durum.
class ReminderSnapshot {
  const ReminderSnapshot({
    required this.userId,
    required this.tasks,
    required this.completions,
    required this.settings,
    required this.timeZone,
  });

  final String? userId;
  final List<TaskItem> tasks;
  final List<TaskCompletion> completions;
  final NotificationSettings settings;
  final String timeZone;
}

/// Görev bildirimlerini planlar, iptal eder ve ilk saatli görevde bildirim izni ister.
class TaskReminders {
  TaskReminders({
    required this._notifications,
    required this._clock,
    required this._readSnapshot,
    this._prefs,
  });

  final NotificationService _notifications;
  final DateTime Function() _clock;
  final ReminderSnapshot? Function() _readSnapshot;
  final SharedPreferences? _prefs;

  bool _disposed = false;
  bool _pending = false;
  Future<void>? _active;

  bool get isDisposed => _disposed;

  void dispose() {
    _disposed = true;
  }

  /// Mevcut görev bildirimlerini iptal edip güncel duruma göre yeniden planlar.
  ///
  /// Eşzamanlı çağrılar sıraya konur; oturum yoksa veya bildirimler kapalıysa
  /// (`enabled == false`) yalnızca görev bildirimleri iptal edilir.
  Future<void> reschedule() {
    if (_disposed) return Future.value();
    _pending = true;
    return _active ??= _drain();
  }

  Future<void> _drain() async {
    try {
      while (_pending && !_disposed) {
        _pending = false;
        await _runOnce();
      }
    } finally {
      _active = null;
    }
  }

  Future<void> _runOnce() async {
    final snapshot = _readSnapshot();
    if (snapshot == null || _disposed) return;

    await _notifications.cancelTasks();
    if (_disposed) return;

    final userId = snapshot.userId;
    if (userId == null || !snapshot.settings.enabled) return;

    final now = _clock();
    final today = localDateInZone(now, snapshot.timeZone);
    final defs = [for (final item in snapshot.tasks) item.def];
    final plan = notificationPlan(
      tasks: defs,
      completions: snapshot.completions,
      now: now,
      timeZone: snapshot.timeZone,
      leadMinutes: snapshot.settings.taskLeadMinutes,
    );
    if (plan.isEmpty) return;

    final itemsById = {for (final item in snapshot.tasks) item.def.id: item};
    final doneSet = completionSet(snapshot.completions);
    final streak = taskStreak(defs, snapshot.completions, today).current;
    final statusCache = <LocalDate, ({int scheduled, int completed})>{};

    for (final n in plan) {
      if (_disposed) return;
      final item = itemsById[n.taskId];
      if (item == null) continue;
      final status = statusCache.putIfAbsent(
        n.localDate,
        () => dayStatus(defs, doneSet, n.localDate),
      );
      final isAuto = autoKindForSlug(item.defaultSlug) != null;
      await _notifications.scheduleTask(
        n,
        title: formatTaskNotificationTitle(item.def.time, item.def.title),
        body: formatTaskNotificationBody(
          note: item.note,
          streak: streak,
          done: status.completed,
          scheduled: status.scheduled,
        ),
        payload: TaskPayload(taskId: n.taskId, localDate: n.localDate, userId: userId).encode(),
        includeDoneAction: !isAuto,
      );
    }
  }

  /// İlk saatli görev kaydedildiğinde bildirim izni ister; izin zaten verilmişse
  /// veya daha önce sorulduysa yeniden istemez.
  Future<void> ensureTaskPermission() async {
    final snapshot = _readSnapshot();
    if (snapshot != null && !snapshot.settings.enabled) return;
    if (await _notifications.permission() == PermissionState.granted) return;
    if (_prefs?.getBool(taskPermissionAskedKey) ?? false) return;
    await _prefs?.setBool(taskPermissionAskedKey, true);
    await _notifications.requestPermission();
  }
}

ReminderSnapshot? _readReminderSnapshot(Ref ref) {
  final userId = ref.read(signedInUserIdProvider);
  if (userId == null) {
    return const ReminderSnapshot(
      userId: null,
      tasks: [],
      completions: [],
      settings: defaultNotificationSettings,
      timeZone: defaultTimeZone,
    );
  }
  final tasksAsync = ref.read(tasksProvider);
  final completionsAsync = ref.read(taskCompletionsProvider);
  if (tasksAsync is! AsyncData<List<TaskItem>> ||
      completionsAsync is! AsyncData<List<TaskCompletion>>) {
    return null;
  }
  final profileAsync = ref.read(profileProvider);
  if (profileAsync.isLoading && !profileAsync.hasValue) {
    return null;
  }
  final profile = profileAsync.value;
  return ReminderSnapshot(
    userId: userId,
    tasks: tasksAsync.value,
    completions: completionsAsync.value,
    settings: profile?.notificationSettings ?? defaultNotificationSettings,
    timeZone: profile?.timezone ?? defaultTimeZone,
  );
}

/// Bildirimdeki "Yaptım" eylemi ana isolate'a bu akıştan gelir. Arka plan isolate'ı
/// kapıyı adıyla bulur; kapı yoksa (uygulama kapalı) eylemi kendisi diske yazar.
final taskActionsProvider = Provider<Stream<TaskActionMessage>>((ref) {
  final port = ReceivePort();
  IsolateNameServer.removePortNameMapping(taskActionPortName);
  IsolateNameServer.registerPortWithName(port.sendPort, taskActionPortName);
  ref.onDispose(() {
    IsolateNameServer.removePortNameMapping(taskActionPortName);
    port.close();
  });
  return port
      .map((msg) {
        ackTaskMessage(msg);
        return TaskActionMessage.fromPort(msg);
      })
      .where((m) => m != null)
      .cast<TaskActionMessage>();
});

final taskRemindersProvider = Provider<TaskReminders>((ref) {
  final reminders = TaskReminders(
    notifications: ref.watch(notificationServiceProvider),
    clock: ref.watch(clockProvider),
    prefs: ref.watch(sharedPreferencesProvider),
    readSnapshot: () => _readReminderSnapshot(ref),
  );
  ref.onDispose(reminders.dispose);
  return reminders;
});

/// Uygulama açıkken görevleri, tamamlamaları, ayarları ve bildirim eylemlerini dinleyip
/// görev hatırlatmalarını güncel tutar.
final taskRemindersSyncProvider = Provider<void>((ref) {
  final reminders = ref.watch(taskRemindersProvider);

  void trigger() => unawaited(
    reminders.reschedule().catchError((Object e, StackTrace st) {
      debugPrint('Görev hatırlatmaları planlanamadı: $e\n$st');
    }),
  );

  final lifecycle = AppLifecycleListener(onResume: trigger);
  final actionSub = ref.read(taskActionsProvider).listen((msg) {
    final userId = ref.read(signedInUserIdProvider);
    if (userId == null || userId != msg.payload.userId) return;
    unawaited(
      applyTaskAction(
        msg.payload,
        repo: ref.read(taskRepositoryProvider),
        notifications: ref.read(notificationServiceProvider),
      ).catchError((Object e, StackTrace st) {
        debugPrint('Bildirimden görev tamamlama uygulanamadı: $e\n$st');
      }),
    );
  });

  ref.onDispose(() {
    lifecycle.dispose();
    unawaited(actionSub.cancel());
  });

  ref.listen(signedInUserIdProvider, (_, _) => trigger());
  ref.listen(tasksProvider, (_, _) => trigger());
  ref.listen(taskCompletionsProvider, (_, _) => trigger());
  ref.listen(
    profileProvider.select((p) => (p.isLoading, p.value?.notificationSettings, p.value?.timezone)),
    (_, _) => trigger(),
  );
  ref.listen(todayProvider.select((t) => t.date), (_, _) => trigger());

  // İlk planlama sağlayıcı kurulurken ertelenir.
  Future.microtask(() {
    if (!reminders.isDisposed) trigger();
  });
});
