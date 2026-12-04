import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../domain/dates.dart';
import '../../domain/tasks.dart';

export 'package:flutter_local_notifications/flutter_local_notifications.dart' show Importance;

enum PermissionState { granted, denied, unknown }

abstract interface class NotificationService {
  Future<void> init();
  Future<PermissionState> permission();
  Future<PermissionState> requestPermission();

  /// 5 sn bekleyip deneme bildirimini gösterir; çağıran beklememelidir (`unawaited`).
  Future<void> showTest();
  Future<void> cancelAll();

  /// Dinlenme: kilit ekranında geri sayan, sessiz, sürekli bildirim ("+15 sn", "Atla").
  /// [payload] bildirim eylemine geri döner (arka plan işleyicisi bununla çalışır).
  Future<void> showRest({required DateTime endsAt, required String nextLabel, String? payload});

  /// Dinlenme bitişinde tam zamanlı, titreşimli bildirim. Aynı kimliği kullanır; geri sayımın
  /// yerine geçer. [payload] dokununca uygulamaya geri döner.
  Future<void> scheduleRestEnd(DateTime endsAt, {String? nextLabel, String? payload});

  /// Geri sayımı ve bekleyen bitiş alarmını kaldırır.
  Future<void> cancelRest();

  /// Görev bildirimi planlar (`taskChannelId` kanalında; [includeDoneAction] ise "Yaptım" eklenir).
  Future<void> scheduleTask(
    PlannedNotification n, {
    String? title,
    required String body,
    required String payload,
    bool includeDoneAction = true,
  });

  /// Belirli bir görev+gün bildirimini iptal eder.
  Future<void> cancelTask(String taskId, LocalDate localDate);

  /// Yalnızca görev bildirimlerini iptal eder; dinlenme bildirimine dokunmaz.
  Future<void> cancelTasks();

  /// Uygulama bir bildirime dokunularak açıldıysa o bildirimin yükü; değilse null.
  Future<String?> launchPayload();

  /// Uygulama çalışırken dokunulan bildirimlerin yükleri (eylem düğmeleri hariç).
  Stream<String?> get tappedPayloads;
}

const taskChannelId = 'tasks';
const taskChannelName = 'Görev hatırlatmaları';
const taskActionDone = 'task_done';
const taskNotificationIdMin = 100000;
const testNotificationBody = 'MissionFit bildirimleri çalışıyor';

/// Görev+gün anahtarından (`"<taskId>:<date>"`) süreçler arası kararlı ve
/// deneme (`9001`) / dinlenme (`9100`) kimlikleriyle çakışmayan bildirim kimliği üretir.
int taskNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (var i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return taskNotificationIdMin + (hash % (0x7fffffff - taskNotificationIdMin));
}

/// `android/app/src/main/res/drawable/ic_notification.png` (beyaz, şeffaf).
const notificationSmallIcon = 'ic_notification';

const restChannelId = 'rest';
const restChannelName = 'Dinlenme';

/// Geri sayım ve bitiş bildirimi aynı kimliği paylaşır: bitiş, geri sayımın yerine geçer;
/// tek `cancel` ikisini (ve bekleyen alarmı) birden kaldırır.
const restNotificationId = 9100;
const restActionPlus15 = 'rest_plus15';
const restActionSkip = 'rest_skip';

/// Dinlenme bitince güçlü titreşim (bekle, titre, ...; ms).
final restVibrationPattern = Int64List.fromList([0, 700, 250, 700, 250, 1000]);

/// Bildirimdeki bir eylem düğmesi.
class NotificationActionSpec {
  const NotificationActionSpec(this.id, this.label, {required this.cancelsNotification});
  final String id;
  final String label;
  final bool cancelsNotification;
}

/// Geri sayan kronometreli, sürekli ve sessiz bildirim.
class CountdownNotification {
  const CountdownNotification({
    required this.id,
    required this.channelId,
    required this.channelName,
    required this.title,
    required this.body,
    required this.endsAt,
    required this.timeoutAfter,
    required this.actions,
    this.payload,
  });
  final int id;
  final String channelId;
  final String channelName;
  final String title;
  final String body;
  final DateTime endsAt;

  /// Alarm gelmezse (ör. izin yok) sayaç eksiye akmasın diye bildirim bu süre sonunda kalkar.
  final Duration timeoutAfter;
  final List<NotificationActionSpec> actions;
  final String? payload;
}

/// Tam zamanlı (Doze'da da) gösterilecek titreşimli bildirim.
class ScheduledAlert {
  const ScheduledAlert({
    required this.id,
    required this.channelId,
    required this.channelName,
    required this.title,
    required this.body,
    required this.at,
    required this.vibrationPattern,
    this.payload,
  });
  final int id;
  final String channelId;
  final String channelName;
  final String title;
  final String body;
  final DateTime at;
  final Int64List vibrationPattern;
  final String? payload;
}

/// Tam zamanlı (izin yoksa yaklaşık zamanlı) planlanacak görev bildirimi.
class ScheduledTask {
  const ScheduledTask({
    required this.id,
    required this.channelId,
    required this.channelName,
    required this.title,
    required this.body,
    required this.at,
    required this.payload,
    this.actions = const [],
  });
  final int id;
  final String channelId;
  final String channelName;
  final String title;
  final String body;
  final DateTime at;
  final String payload;
  final List<NotificationActionSpec> actions;
}

/// flutter_local_notifications eklentisinin ince sarmalayıcısı; testler bunu taklit eder.
abstract interface class NotificationsPlatform {
  Future<void> initialize(String smallIcon);
  Future<void> createChannel({
    required String id,
    required String name,
    required Importance importance,
  });
  Future<bool?> areEnabled();
  Future<bool?> requestPermission();
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
  });
  Future<void> cancelAll();

  /// Yüksek önemli, sessiz (ses yok), titreşim desenli kanal.
  Future<void> createAlertChannel({
    required String id,
    required String name,
    required Int64List vibrationPattern,
  });
  Future<void> showCountdown(CountdownNotification n);
  Future<void> scheduleExact(ScheduledAlert n);
  Future<void> scheduleTask(ScheduledTask n);

  /// Bekleyen (ve varsa görünen) bildirim kimliklerini döner.
  Future<List<int>> pendingIds();

  /// Gösterilen bildirimi ve aynı kimlikle bekleyen alarmı iptal eder.
  Future<void> cancel(int id);

  /// Uygulamayı açan bildirim dokunuşunun yükü (eylem düğmesi değil); yoksa null.
  Future<String?> launchPayload();

  /// Uygulama çalışırken bildirimin kendisine dokunulunca yükü.
  Stream<String?> get tappedPayloads;
}

class PluginNotificationsPlatform implements NotificationsPlatform {
  /// [onBackgroundResponse] üst düzey (`@pragma('vm:entry-point')`) bir fonksiyon olmalı:
  /// "+15 sn"/"Atla" uygulama kapalıyken ayrı bir isolate'ta onu çağırır.
  PluginNotificationsPlatform({FlutterLocalNotificationsPlugin? plugin, this.onBackgroundResponse})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final DidReceiveBackgroundNotificationResponseCallback? onBackgroundResponse;
  final _taps = StreamController<String?>.broadcast();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> initialize(String smallIcon) async {
    await _plugin.initialize(
      settings: InitializationSettings(android: AndroidInitializationSettings(smallIcon)),
      // Bildirimin kendisine dokunuş (uygulama açıkken ya da arka plandan öne gelirken).
      onDidReceiveNotificationResponse: (r) {
        if (r.notificationResponseType == NotificationResponseType.selectedNotification) {
          _taps.add(r.payload);
        }
      },
      onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
    );
  }

  @override
  Future<String?> launchPayload() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    final r = d?.notificationResponse;
    if (d?.didNotificationLaunchApp != true || r == null) return null;
    return r.notificationResponseType == NotificationResponseType.selectedNotification
        ? r.payload
        : null;
  }

  @override
  Stream<String?> get tappedPayloads => _taps.stream;

  @override
  Future<void> createChannel({
    required String id,
    required String name,
    required Importance importance,
  }) async {
    await _android?.createNotificationChannel(
      AndroidNotificationChannel(id, name, importance: importance),
    );
  }

  @override
  Future<bool?> areEnabled() async => _android?.areNotificationsEnabled();

  @override
  Future<bool?> requestPermission() async => _android?.requestNotificationsPermission();

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
  }) async {
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<void> createAlertChannel({
    required String id,
    required String name,
    required Int64List vibrationPattern,
  }) async {
    await _android?.createNotificationChannel(
      AndroidNotificationChannel(
        id,
        name,
        importance: Importance.high,
        playSound: false,
        vibrationPattern: vibrationPattern,
      ),
    );
  }

  // Kanal ayarları (önem, ses, desen) yalnızca kanal yoksa kullanılır; `createAlertChannel`
  // ile aynı tutulur. Simge açıkça verilir: arka plan isolate'ında `initialize` çağrılmaz.
  AndroidNotificationDetails _alertDetails({
    required String channelId,
    required String channelName,
    required Int64List vibrationPattern,
    bool silent = false,
    bool ongoing = false,
    int? when,
    Duration? timeoutAfter,
    List<AndroidNotificationAction>? actions,
  }) => AndroidNotificationDetails(
    channelId,
    channelName,
    icon: notificationSmallIcon,
    importance: Importance.high,
    priority: Priority.high,
    playSound: false,
    vibrationPattern: vibrationPattern,
    silent: silent,
    onlyAlertOnce: silent,
    ongoing: ongoing,
    autoCancel: !ongoing,
    showWhen: true,
    when: when,
    usesChronometer: when != null,
    chronometerCountDown: when != null,
    timeoutAfter: timeoutAfter?.inMilliseconds,
    visibility: NotificationVisibility.public,
    actions: actions,
  );

  List<AndroidNotificationAction> _toAndroidActions(List<NotificationActionSpec> actions) => [
    for (final a in actions)
      AndroidNotificationAction(
        a.id,
        a.label,
        cancelNotification: a.cancelsNotification,
        showsUserInterface: false,
      ),
  ];

  Future<void> _zonedWithExactFallback(
    Future<void> Function(AndroidScheduleMode mode) schedule,
  ) async {
    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException catch (e) {
      // Tam alarm izni geri alınmışsa birkaç dakika gecikebilen alarmla yine haber verilir.
      if (e.code != 'exact_alarms_not_permitted') rethrow;
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> showCountdown(CountdownNotification n) async {
    await _plugin.show(
      id: n.id,
      title: n.title,
      body: n.body,
      payload: n.payload,
      notificationDetails: NotificationDetails(
        android: _alertDetails(
          channelId: n.channelId,
          channelName: n.channelName,
          vibrationPattern: restVibrationPattern,
          silent: true,
          ongoing: true,
          when: n.endsAt.millisecondsSinceEpoch,
          timeoutAfter: n.timeoutAfter,
          actions: _toAndroidActions(n.actions),
        ),
      ),
    );
  }

  @override
  Future<void> scheduleExact(ScheduledAlert n) => _zonedWithExactFallback(
    (mode) => _plugin.zonedSchedule(
      id: n.id,
      title: n.title,
      body: n.body,
      scheduledDate: tz.TZDateTime.from(n.at, tz.UTC),
      androidScheduleMode: mode,
      payload: n.payload,
      notificationDetails: NotificationDetails(
        android: _alertDetails(
          channelId: n.channelId,
          channelName: n.channelName,
          vibrationPattern: n.vibrationPattern,
          // Bitiş bildirimi bir dakika sonra kendiliğinden kalkar.
          timeoutAfter: const Duration(minutes: 1),
        ),
      ),
    ),
  );

  @override
  Future<void> scheduleTask(ScheduledTask n) => _zonedWithExactFallback(
    (mode) => _plugin.zonedSchedule(
      id: n.id,
      title: n.title,
      body: n.body,
      scheduledDate: tz.TZDateTime.from(n.at, tz.UTC),
      androidScheduleMode: mode,
      payload: n.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          n.channelId,
          n.channelName,
          icon: notificationSmallIcon,
          importance: Importance.high,
          priority: Priority.high,
          autoCancel: true,
          visibility: NotificationVisibility.public,
          actions: n.actions.isEmpty ? null : _toAndroidActions(n.actions),
        ),
      ),
    ),
  );

  @override
  Future<List<int>> pendingIds() async {
    final ids = <int>{for (final r in await _plugin.pendingNotificationRequests()) r.id};
    try {
      for (final a in await _plugin.getActiveNotifications()) {
        if (a.id != null) ids.add(a.id!);
      }
    } catch (_) {
      // Eski Android sürümlerinde veya desteklemeyen platformlarda yalnızca bekleyenler alınır.
    }
    return ids.toList();
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);
}

class LocalNotificationService implements NotificationService {
  LocalNotificationService(
    this._platform, {
    Future<void> Function(Duration)? delay,
    DateTime Function()? clock,
  }) : _delay = delay ?? Future<void>.delayed,
       _clock = clock ?? DateTime.now;

  final NotificationsPlatform _platform;
  final Future<void> Function(Duration) _delay;
  final DateTime Function() _clock;

  static const _testId = 9001;
  static const testDelay = Duration(seconds: 5);

  @override
  Future<void> init() async {
    await _platform.initialize(notificationSmallIcon);
    await _platform.createChannel(
      id: taskChannelId,
      name: taskChannelName,
      importance: Importance.high,
    );
    await _platform.createAlertChannel(
      id: restChannelId,
      name: restChannelName,
      vibrationPattern: restVibrationPattern,
    );
  }

  @override
  Future<PermissionState> permission() async => _state(await _platform.areEnabled());

  @override
  Future<PermissionState> requestPermission() async => _state(await _platform.requestPermission());

  PermissionState _state(bool? granted) => switch (granted) {
    true => PermissionState.granted,
    false => PermissionState.denied,
    null => PermissionState.unknown,
  };

  // Eklentinin zonedSchedule'ı Android 12+ ta tam alarm izni ister; inexact ise gecikebilir.
  // Uygulama açıkken 5 sn bekleyip `show` kullanmak izinsiz ve zamanında çalışır.
  @override
  Future<void> showTest() async {
    await _delay(testDelay);
    await _platform.show(
      id: _testId,
      title: 'MissionFit',
      body: testNotificationBody,
      channelId: taskChannelId,
      channelName: taskChannelName,
    );
  }

  @override
  Future<void> cancelAll() => _platform.cancelAll();

  @override
  Future<void> showRest({required DateTime endsAt, required String nextLabel, String? payload}) {
    final left = endsAt.difference(_clock());
    return _platform.showCountdown(
      CountdownNotification(
        id: restNotificationId,
        channelId: restChannelId,
        channelName: restChannelName,
        title: 'Dinlenme',
        body: nextLabel,
        endsAt: endsAt,
        timeoutAfter: (left.isNegative ? Duration.zero : left) + const Duration(seconds: 2),
        payload: payload,
        actions: const [
          NotificationActionSpec(restActionPlus15, '+15 sn', cancelsNotification: false),
          NotificationActionSpec(restActionSkip, 'Atla', cancelsNotification: true),
        ],
      ),
    );
  }

  @override
  Future<void> scheduleRestEnd(DateTime endsAt, {String? nextLabel, String? payload}) =>
      _platform.scheduleExact(
        ScheduledAlert(
          id: restNotificationId,
          channelId: restChannelId,
          channelName: restChannelName,
          title: 'Dinlenme bitti',
          body: nextLabel ?? 'Sıradaki sete geç.',
          at: endsAt,
          vibrationPattern: restVibrationPattern,
          payload: payload,
        ),
      );

  @override
  Future<void> cancelRest() => _platform.cancel(restNotificationId);

  @override
  Future<void> scheduleTask(
    PlannedNotification n, {
    String? title,
    required String body,
    required String payload,
    bool includeDoneAction = true,
  }) => _platform.scheduleTask(
    ScheduledTask(
      id: taskNotificationId(n.id),
      channelId: taskChannelId,
      channelName: taskChannelName,
      title: title ?? n.title,
      body: body,
      at: n.fireAt,
      payload: payload,
      actions: includeDoneAction
          ? const [NotificationActionSpec(taskActionDone, 'Yaptım', cancelsNotification: true)]
          : const [],
    ),
  );

  @override
  Future<void> cancelTask(String taskId, LocalDate localDate) =>
      _platform.cancel(taskNotificationId('$taskId:$localDate'));

  @override
  Future<void> cancelTasks() async {
    final ids = await _platform.pendingIds();
    for (final id in ids) {
      if (id >= taskNotificationIdMin) {
        await _platform.cancel(id);
      }
    }
  }

  @override
  Future<String?> launchPayload() => _platform.launchPayload();

  @override
  Stream<String?> get tappedPayloads => _platform.tappedPayloads;
}
