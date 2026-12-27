import 'dart:async';

import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Bildirimdeki amblem: tek renk, zemini saydam (tool/make_icon.py). Android durum çubuğunda yalnız
/// saydamlığa bakar; zeminli uygulama simgesi orada boş görünür.
const bildirimSimgesi = 'ic_bildirim';

/// Amblemin rengi (uygulamanın mavisi).
const bildirimRengi = Color(0xFF1A73E8);

/// Bildirim eklentisinin TEK kurulumu: hatırlatıcılar, kronometre ve koç mesajları aynı eklentiyi
/// kullanır; dokunma işleyicisi bir kez bağlanır. Her eklenti örneği için bir kez çalışır.
final _kurulum = Expando<Future<void>>('bildirimKurulumu');
final _dokunmalar = StreamController<String>.broadcast();

/// Bildirime dokunma akışı: yük (payload) metni. Uygulama açıkken (arka plandan dönüş) gelir;
/// soğuk başlangıçta [launchPayload] kullanılır.
Stream<String> get notificationTaps => _dokunmalar.stream;

Future<void> initNotificationsOnce(FlutterLocalNotificationsPlugin plugin) => _kurulum[plugin] ??= plugin.initialize(
      const InitializationSettings(android: AndroidInitializationSettings(bildirimSimgesi)),
      onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null && p.isNotEmpty) _dokunmalar.add(p);
      },
    ).then((_) {});

/// Uygulama bir bildirime dokunularak (soğuk) açıldıysa yükü; yoksa null. Bir kez okunur.
Future<String?> launchPayload(FlutterLocalNotificationsPlugin plugin) async {
  await initNotificationsOnce(plugin);
  final d = await plugin.getNotificationAppLaunchDetails();
  if (d == null || !d.didNotificationLaunchApp) return null;
  final p = d.notificationResponse?.payload;
  return p == null || p.isEmpty ? null : p;
}

/// Tam zamanlı bildirim izni varsa dakikasında, yoksa yaklaşık zamanında (pil tasarrufu birkaç dakika
/// kaydırabilir) gelir.
Future<AndroidScheduleMode> zamanlamaModu(FlutterLocalNotificationsPlugin plugin) async {
  try {
    final tam = await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.canScheduleExactNotifications();
    return tam == true ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;
  } catch (_) {
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }
}
