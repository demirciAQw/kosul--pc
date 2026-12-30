import 'dart:async';
import 'dart:io';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'core/database/app_database.dart';
import 'core/di/core_providers.dart';
import 'core/export/geri_yukleme.dart';
import 'features/koc/koc_kontrol_girisi.dart' as kontrol;
import 'features/koc/koc_kontrol_koprusu.dart';
import 'features/koc/koc_providers.dart' show kocBekleyenDosyaProvider, kocSicakDosyaProvider;
import 'features/settings/settings_providers.dart' show reminderServiceProvider;
import 'core/media/local_media_storage.dart';
import 'core/notifications/reminder_service.dart';
import 'core/notifications/session_chronometer.dart';
import 'core/startup_trace.dart';
import 'features/curriculum/data/curriculum_data.dart';
import 'features/takvim/data/sabit_program_tasima.dart';
import 'features/takvim/data/takvim_deposu.dart';

/// Uygulama kapalıyken kontrolün girişi (tool/kontrol_patch.dart bu adı çağırır).
@pragma('vm:entry-point')
Future<void> kocKontrolGirisi() => kontrol.kapaliKontrol();

/// Kompozisyon kökü: asenkron altyapı burada kurulur ve DI'a verilir.
Future<void> main() async {
  final trace = StartupTrace.instance..mark('main-basi');
  WidgetsFlutterBinding.ensureInitialized();

  // Android 15 uygulamaları kenardan kenara çizer. Bunu her sürümde aynı
  // yapıyoruz; üst ve alt boşlukları AppBar, SafeArea ve NavigationBar bırakır.
  // İlk kareyi bekletmez (platform kanalı yanıtı beklenmez).
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));

  // Uygulama kapalıyken yapılan kontrol tam şu an sürüyorsa bırakır: veritabanı iki yerden açılmasın.
  await KontrolKoprusu.arayuzBasliyor();

  // Yedekten geri yükleme bekliyorsa veritabanı AÇILMADAN uygulanır (eskisi taşınır, silinmez).
  var geriYuklendi = false;
  try {
    geriYuklendi = await bekleyenGeriYuklemeyiUygula(await getApplicationDocumentsDirectory());
  } catch (_) {}

  // Veritabanı tembel açılır; açılışı burada başlatıp medya klasörüyle paralel bekletiriz.
  final database = AppDatabase(driftDatabase(name: 'kocum'));
  final dbReady = database.customSelect('SELECT 1').get().then((_) => trace.mark('db-hazir'));
  final media = await LocalMediaStorage.open();
  final onbellek = await getApplicationCacheDirectory();
  await dbReady;
  if (geriYuklendi) {
    try {
      await geriYuklemeSonrasi(database);
    } catch (_) {}
  }
  // Eski sürümün "haftalık sabit program" metni (ya da eski yedek) takvime taşınır; yoksa bir okuma.
  try {
    await sabitProgramiTasi(database, TakvimDeposu(database));
  } catch (_) {}
  final chronometer = SessionChronometer();
  final reminders = ReminderService();

  runApp(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(database),
      mediaStorageProvider.overrideWithValue(media),
      sessionChronometerProvider.overrideWithValue(chronometer),
      reminderServiceProvider.overrideWithValue(reminders),
      kocBekleyenDosyaProvider.overrideWithValue(File('${onbellek.path}/koc_bekleyen.json')),
      kocSicakDosyaProvider.overrideWithValue(await kontrol.kocSicakDosyasi()),
    ],
    child: const KocumApp(),
  ));

  // Ağır / ilk karede gereksiz işler ilk kareden SONRA: bildirim eklentileri
  // (kullanımdan önce zaten init() beklenir) ve MEB ağacı tohumu (yalnız sürüm
  // yükselince yazar; Drift akışları sonradan günceller).
  WidgetsBinding.instance.addPostFrameCallback((_) {
    trace.mark('ilk-kare');
    unawaited(Future.wait<void>([
      chronometer.init(),
      reminders.init(),
      CurriculumSeeder(database).run(),
    ]).then((_) => trace.mark('gec-baslatmalar-bitti')).catchError((Object _) {}));
  });
}
