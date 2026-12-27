import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'notifications_init.dart';

/// Günlük hatırlatıcılar (tekrar zamanı, çalışma zamanı).
///
/// Saat dilimi adı gerekmesin diye seçilen yerel saat UTC'ye çevrilip her gün
/// aynı anda tekrarlanır. Tam zaman izni varsa dakikasında gelir ([zamanlamaModu]).
/// `git:<yol>` yükü: bildirime dokununca açılacak sayfa.
const gitOnEki = 'git:';

class ReminderService {
  ReminderService([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const reviewId = 5101;
  static const studyId = 5102;
  static const _testId = 5199;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'kocum_reminders',
      'Hatırlatıcılar',
      channelDescription: 'Günlük tekrar ve çalışma hatırlatmaları',
      color: bildirimRengi,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
  );

  /// Eklenti kurulumu bir kez yapılır (ortak [initNotificationsOnce]); açılışı yavaşlatmamak için
  /// ilk kareden sonra başlatılır, kullanım öncesi de beklenir.
  Future<void> init() => initNotificationsOnce(_plugin);

  Future<bool> requestPermission() async {
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  /// Ödev/görev hatırlatmaları ve çalışma saati hatırlatmaları (tek seferlik).
  static const yapilacakIlkId = 5400;
  static const calismaIlkId = 5500;
  static const enCok = 40;

  /// 10.4 ve öncesinin yapılacak numaraları; 5300 koçun cevap servisinindir.
  static const _eskiIlkId = 5300;

  /// Bir türün gelecekteki hatırlatmalarını baştan kurar: (zaman, başlık, metin). [git]: dokununca
  /// açılacak sayfa.
  Future<void> topluKur(int ilkId, List<(DateTime, String, String)> hatirlatmalar, {required String git}) async {
    await init();
    for (final p in await _plugin.pendingNotificationRequests()) {
      if ((p.id >= ilkId && p.id < ilkId + enCok) || (p.id >= _eskiIlkId && p.id < _eskiIlkId + enCok)) await _plugin.cancel(p.id);
    }
    final now = DateTime.now();
    final l = [for (final h in hatirlatmalar) if (h.$1.isAfter(now)) h]..sort((a, b) => a.$1.compareTo(b.$1));
    final mod = await zamanlamaModu(_plugin);
    for (var i = 0; i < l.length && i < enCok; i++) {
      await _plugin.zonedSchedule(
        ilkId + i,
        l[i].$2,
        l[i].$3,
        tz.TZDateTime.from(l[i].$1, tz.UTC),
        ilkId == calismaIlkId ? _calisma : _details,
        androidScheduleMode: mod,
        payload: '$gitOnEki$git',
      );
    }
  }

  static const _calisma = NotificationDetails(
    android: AndroidNotificationDetails(
      'kocum_calisma',
      'Çalışma saati hatırlatması',
      channelDescription: 'Çalışma saatinden birkaç dakika önce',
      color: bildirimRengi,
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  /// [hour]:[minute] (yerel saat) için her gün tekrarlayan bildirim kurar.
  Future<void> scheduleDaily({
    required int id,
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    await init();
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(next, tz.UTC),
      _details,
      androidScheduleMode: await zamanlamaModu(_plugin),
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> cancel(int id) async {
    await init();
    await _plugin.cancel(id);
  }

  /// Ayarlardan "dene": bildirimlerin gerçekten geldiğini hemen gösterir.
  Future<void> showTest() async {
    await init();
    await _plugin.show(
      _testId,
      'Bildirimler çalışıyor',
      'Koçun soruları ve hatırlatmalar böyle gelecek.',
      _details,
    );
  }
}
