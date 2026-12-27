import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

class Z {
  Z(this.id, this.body, this.zaman, this.kanal, this.mod, this.yuk);
  final int id;
  final String? body;
  final DateTime zaman;
  final String? kanal;
  final AndroidScheduleMode mod;
  final String? yuk;
}

class SahteAndroid implements AndroidFlutterLocalNotificationsPlugin {
  SahteAndroid(this.izin);
  bool izin;
  int istek = 0;

  /// Tam zamanlı alarm izni (Android 12+).
  bool tamZaman = false;
  @override
  Future<bool?> canScheduleExactNotifications() async => tamZaman;
  @override
  Future<bool?> areNotificationsEnabled() async => izin;
  @override
  Future<bool?> requestNotificationsPermission() async {
    istek++;
    return izin;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class SahteBildirimEklentisi implements FlutterLocalNotificationsPlugin {
  SahteBildirimEklentisi({bool izin = true}) : android = SahteAndroid(izin);
  final SahteAndroid android;
  final olaylar = <String>[]; // 'init', 'cancel:5200', 'zoned:5200'
  final zamanli = <Z>[];

  /// Şu an bekleyen (kurulu, iptal edilmemiş, gösterilmemiş) bildirimler.
  final bekleyen = <int, Z>{};

  /// Sistem bildirimi gösterdi: artık bekleyen değil.
  void goster(int id) => bekleyen.remove(id);

  void Function(NotificationResponse)? dokunma;
  NotificationAppLaunchDetails? acilis;

  @override
  T? resolvePlatformSpecificImplementation<T extends FlutterLocalNotificationsPlatform>() => T == AndroidFlutterLocalNotificationsPlugin ? android as T : null;

  @override
  Future<bool?> initialize(InitializationSettings s, {onDidReceiveNotificationResponse, onDidReceiveBackgroundNotificationResponse}) async {
    olaylar.add('init');
    dokunma = onDidReceiveNotificationResponse;
    return true;
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    olaylar.add('cancel:$id');
    bekleyen.remove(id);
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async =>
      [for (final z in bekleyen.values) PendingNotificationRequest(z.id, null, z.body, z.yuk)];

  @override
  Future<void> show(int id, String? title, String? body, NotificationDetails? d, {String? payload}) async => olaylar.add('show:$id');

  @override
  Future<void> zonedSchedule(int id, String? title, String? body, tz.TZDateTime scheduledDate, NotificationDetails d,
      {required AndroidScheduleMode androidScheduleMode, String? payload, DateTimeComponents? matchDateTimeComponents}) async {
    olaylar.add('zoned:$id');
    final z = Z(id, body, scheduledDate, d.android?.channelId, androidScheduleMode, payload);
    zamanli.add(z);
    bekleyen[id] = z;
  }

  @override
  Future<NotificationAppLaunchDetails?> getNotificationAppLaunchDetails() async => acilis;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

