import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding, debugPrint;
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse;

import '../../domain/dates.dart';
import '../db/database.dart';
import '../sync/outbox.dart';
import '../tasks/task_repository.dart';
import 'notification_service.dart';

/// Görev bildirimindeki "Yaptım" eylemi. Uygulama açıksa ana isolate'a iletilir;
/// kapalıysa arka plan isolate'ında doğrudan yerel veritabanına ve outbox'a yazılır.

/// Bildirimin taşıdığı bağlam: eylem uygulama kapalıyken de uygulanabilsin.
class TaskPayload {
  const TaskPayload({required this.taskId, required this.localDate, required this.userId});

  final String taskId;
  final LocalDate localDate;
  final String userId;

  String encode() => jsonEncode({'t': taskId, 'd': localDate, 'u': userId});

  static TaskPayload? tryDecode(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return null;
      final t = j['t'], d = j['d'], u = j['u'];
      if (t is! String ||
          t.isEmpty ||
          d is! String ||
          !isLocalDate(d) ||
          u is! String ||
          u.isEmpty) {
        return null;
      }
      return TaskPayload(taskId: t, localDate: d, userId: u);
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TaskPayload &&
      other.taskId == taskId &&
      other.localDate == localDate &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(taskId, localDate, userId);
}

/// Isolate'lar arasında taşınan görev tamamlama eylemi.
class TaskActionMessage {
  const TaskActionMessage(this.payload);

  final TaskPayload payload;

  /// `SendPort` yalnızca basit değerler taşır. [reply] verilirse alan taraf alındığını
  /// (`true`) oraya bildirir.
  List<Object> toPort([SendPort? reply]) => [taskActionDone, payload.encode(), ?reply];

  static TaskActionMessage? fromPort(Object? msg) {
    if (msg is! List || msg.length < 2 || msg[0] != taskActionDone) return null;
    final p = TaskPayload.tryDecode(msg[1] is String ? msg[1] as String : null);
    return p == null ? null : TaskActionMessage(p);
  }
}

/// Ana isolate'ın görev eylemlerini dinlediği kapının adı ([IsolateNameServer]).
const taskActionPortName = 'missionfit.task_actions';

/// Ana isolate gelen mesajın alındığını bildirir (mesajda yanıt kapısı varsa).
void ackTaskMessage(Object? msg) {
  if (msg is List && msg.length >= 3 && msg[2] is SendPort) (msg[2] as SendPort).send(true);
}

/// "Yaptım" eylemini uygular: o günün bildirimini iptal eder ve tamamlamayı yazar.
Future<void> applyTaskAction(
  TaskPayload p, {
  required TaskRepository repo,
  required NotificationService notifications,
}) async {
  try {
    await notifications.cancelTask(p.taskId, p.localDate);
  } catch (e, st) {
    debugPrint('Görev bildirimi iptal edilemedi: $e\n$st');
  }
  await repo.setCompleted(p.taskId, p.localDate, completed: true);
}

/// Bildirim yanıtını yönlendirir: ana isolate açıksa ona iletir, değilse burada uygular.
/// Kayıtlı kapı ölmüş bir isolate'a ait olabilir; [ackTimeout] içinde alındı bilgisi
/// gelmezse kapı kaydı silinir ve eylem arka planda uygulanır.
Future<void> handleTaskResponse(
  NotificationResponse r, {
  required SendPort? Function() mainPort,
  required FutureOr<void> Function(TaskActionMessage) applyInBackground,
  void Function()? onStalePort,
  Duration ackTimeout = const Duration(seconds: 1),
}) async {
  if (r.actionId != taskActionDone) return;
  final payload = TaskPayload.tryDecode(r.payload);
  if (payload == null) return;
  final msg = TaskActionMessage(payload);
  final port = mainPort();
  if (port != null) {
    final reply = ReceivePort();
    try {
      port.send(msg.toPort(reply.sendPort));
      final acked = await reply.first.timeout(ackTimeout, onTimeout: () => false);
      if (acked == true) return;
    } finally {
      reply.close();
    }
    onStalePort?.call();
  }
  await applyInBackground(msg);
}

/// Eklentinin arka plan isolate'ında çağrılır (uygulama arka planda ya da kapalı).
@pragma('vm:entry-point')
Future<void> taskNotificationBackgroundHandler(NotificationResponse r) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await handleTaskResponse(
      r,
      mainPort: () => IsolateNameServer.lookupPortByName(taskActionPortName),
      onStalePort: () => IsolateNameServer.removePortNameMapping(taskActionPortName),
      applyInBackground: (m) async {
        final db = AppDatabase.open();
        try {
          await applyTaskAction(
            m.payload,
            repo: TaskRepository(db, OutboxRepository(db), userId: m.payload.userId),
            notifications: LocalNotificationService(PluginNotificationsPlatform()),
          );
        } finally {
          await db.close();
        }
      },
    );
  } catch (e, st) {
    debugPrint('Görev eylemi uygulanamadı: $e\n$st');
  }
}
