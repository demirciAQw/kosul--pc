import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'notifications_init.dart';

/// Günlük hatırlatıcılar (tekrar zamanı, çalışma zamanı).
///
/// Saat dilimi adı gerekmesin diye seçilen yerel saat UTC'ye çevrilip her gün
/// aynı anda tekrarlanır. "Yaklaşık zamanında" modu kullanılır: ek izin ekranı
/// çıkmaz, Android pil tasarrufu için birkaç dakika kaydırabilir.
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

  /// Yapılacak hatırlatmaları: 5300–5339 (tek seferlik).
  static const yapilacakIlkId = 5300;
  static const yapilacakEnCok = 40;

  /// Açık yapılacakların gelecekteki hatırlatmalarını baştan kurar (eskiler iptal edilir).
  /// [hatirlatmalar]: (zaman, başlık), zamana göre sıralı verilmesi gerekmez.
  Future<void> yapilacaklariKur(List<(DateTime, String)> hatirlatmalar) async {
    await init();
    for (var i = 0; i < yapilacakEnCok; i++) {
      await _plugin.cancel(yapilacakIlkId + i);
    }
    final now = DateTime.now();
    final l = [for (final h in hatirlatmalar) if (h.$1.isAfter(now)) h]..sort((a, b) => a.$1.compareTo(b.$1));
    for (var i = 0; i < l.length && i < yapilacakEnCok; i++) {
      await _plugin.zonedSchedule(
        yapilacakIlkId + i,
        'Yapılacak',
        l[i].$2,
        tz.TZDateTime.from(l[i].$1, tz.UTC),
        _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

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
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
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
      'Hatırlatıcılar çalışıyor',
      'Seçtiğin saatte böyle bir bildirim gelecek.',
      _details,
    );
  }
}
