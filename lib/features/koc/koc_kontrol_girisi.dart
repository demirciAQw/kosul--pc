import 'dart:async';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';
import '../../core/export/geri_yukleme.dart';
import '../../core/media/local_media_storage.dart';
import '../../core/notifications/reminder_service.dart';
import '../settings/settings_providers.dart' show reminderServiceProvider;
import 'koc_kontrol_koprusu.dart';
import 'koc_kontrol_servisi.dart';
import 'koc_providers.dart';

/// Uygulama kapalıyken telefonun başlattığı ekransız çalışma: kontrol yapılır, bildirimler yeniden
/// planlanır, sıradaki kontrol kurulur, motor kapanır. Arayüz bu sırada açılırsa `dur` gelir:
/// veritabanı kapatılır ve kalan işi arayüz üstlenir.
Future<void> kapaliKontrol() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dur = Completer<String>();
  final kapandi = Completer<void>();
  KontrolKoprusu.kanal.setMethodCallHandler((c) async {
    if (c.method != 'dur') return;
    if (!dur.isCompleted) dur.complete('uygulama açıldı');
    await kapandi.future;
  });

  AppDatabase? db;
  ProviderContainer? kap;
  Future<String> calis() async {
    // Geri yükleme bekliyorsa veritabanı değişecek: uygulama açılınca uygulanır.
    if (await geriYuklemeBekliyor(await getApplicationDocumentsDirectory())) return 'geri yükleme bekliyor';
    final d = AppDatabase(driftDatabase(name: 'kocum'));
    if (dur.isCompleted) return 'bırakıldı';
    db = d;
    final k = kap = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(d),
      mediaStorageProvider.overrideWithValue(await LocalMediaStorage.open()),
      reminderServiceProvider.overrideWithValue(ReminderService()),
    ]);
    final ne = await k.read(kocKontrolProvider)();
    await k.read(kocYenidenPlanlaProvider)(sor: false, kontrolden: true);
    return ne;
  }

  final is_ = calis();
  // Yarıda bırakılan iş kapanan veritabanına rastlarsa hatası yutulur.
  unawaited(is_.then((_) {}, onError: (Object _) {}));
  var ne = 'hata';
  try {
    ne = await Future.any([is_, dur.future]);
  } catch (_) {}
  try {
    await db?.close();
    kap?.dispose();
  } catch (_) {}
  kapandi.complete();
  await KontrolKoprusu.bitti(ne);
}
