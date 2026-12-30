// Android ayarlarını yapar. Tekrar çalıştırmak güvenlidir (idempotent).
//   dart tool/patch_android.dart
//
//  - Bildirim izni (oturum kronometresi için)
//  - Ağ izni (Claude API ile koç)
//  - Uygulama adı: Koçum (debug derlemede "Koçum (deneme)", kimliği ".gece" sonlu)
//  - flutter_local_notifications için core library desugaring
//  - Sabit imza: android/key.properties varsa release APK onunla imzalanır
//    (yoksa eskisi gibi hata ayıklama anahtarı kullanılır)
//  - MainActivity tabanı ve güvenli anahtar deposu (tool/main_activity_patch.dart)
//  - Sesli alarmlar (tool/alarm_patch.dart) ve ses kayıtları
//  - Uyku ve hareket: Health Connect salt okuma kanalı (tool/health_patch.dart)
//  - Eski eklentileri yeni Android SDK ile derleme
//  - Release derlemede lintVital kapalı (tool/lint_patch.dart)
//
// v0.2: harici kırpıcı (uCrop / image_cropper) kaldırıldı; kırpma uygulama içinde.
import 'dart:io';

import 'abi_patch.dart';
import 'alarm_patch.dart';
import 'cevap_servisi_patch.dart';
import 'ekran_suresi_patch.dart';
import 'gece_patch.dart';
import 'health_patch.dart';
import 'kontrol_patch.dart';
import 'lint_patch.dart';
import 'main_activity_patch.dart';
import 'network_patch.dart';
import 'nobet_patch.dart';
import 'pdf_sayfa_patch.dart';
import 'r8_patch.dart';
import 'secure_store_patch.dart';
import 'ses_patch.dart';

const _desugarVersion = '2.1.4';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');
  if (!manifest.existsSync()) {
    stderr.writeln('android/ klasörü bulunamadı. Önce tool/setup.sh (ya da setup.bat) çalıştır.');
    exit(1);
  }
  _patchManifest(manifest);

  final kts = File('android/app/build.gradle.kts');
  final groovy = File('android/app/build.gradle');
  if (kts.existsSync()) {
    _patchKts(kts);
    _patchSigningKts(kts);
  } else if (groovy.existsSync()) {
    _patchGroovy(groovy);
    _patchSigningGroovy(groovy);
  } else {
    stderr.writeln('android/app/build.gradle(.kts) bulunamadı.');
    exit(1);
  }
  _patchRootGradle();
  _copyLauncherIcons();
  _patchMainActivityBase();
  _patchSecureStore();
  _patchEkranSuresi();
  _patchCevapServisi();
  _patchAlarm();
  _patchNobet();
  _patchKontrol();
  _patchPdf();
  _patchSes();
  _patchHealth(kts, groovy, manifest);
  _patchR8(kts, groovy);
  _patchGece(kts, groovy);
  _patchAbi(kts, groovy);
  _patchLint(kts, groovy);
  stdout.writeln('Android ayarları tamam.');
}

/// Deneme (debug) sürümü: ".gece" kimliği ve "Koçum (deneme)" adı; release aynı.
void _patchGece(File kts, File groovy) {
  try {
    if (kts.existsSync()) {
      kts.writeAsStringSync(patchGeceKts(kts.readAsStringSync()));
    } else if (groovy.existsSync()) {
      groovy.writeAsStringSync(patchGeceGroovy(groovy.readAsStringSync()));
    }
  } on GeceYamaHatasi catch (e) {
    stderr.writeln('Deneme sürümü yaması yapılamadı: $e');
    exit(1);
  }
}

/// APK boyutu: yalnız arm64-v8a (tool/abi_patch.dart).
void _patchAbi(File kts, File groovy) {
  if (kts.existsSync()) {
    kts.writeAsStringSync(patchAbiKts(kts.readAsStringSync()));
  } else if (groovy.existsSync()) {
    groovy.writeAsStringSync(patchAbiGroovy(groovy.readAsStringSync()));
  }
}

/// Release derlemede lintVital kapalı: eklenti lint hatası APK'yı düşürüyordu.
void _patchLint(File kts, File groovy) {
  if (kts.existsSync()) {
    kts.writeAsStringSync(patchLintKts(kts.readAsStringSync()));
  } else if (groovy.existsSync()) {
    groovy.writeAsStringSync(patchLintGroovy(groovy.readAsStringSync()));
  }
}

/// R8: ML Kit'in kullanılmayan dil okuyucuları için uyarılar kapatılır.
void _patchR8(File kts, File groovy) {
  final rules = File('android/app/proguard-rules.pro');
  rules.writeAsStringSync(patchProguardRules(rules.existsSync() ? rules.readAsStringSync() : null));
  if (kts.existsSync()) {
    kts.writeAsStringSync(patchR8Kts(kts.readAsStringSync()));
  } else if (groovy.existsSync()) {
    groovy.writeAsStringSync(patchR8Groovy(groovy.readAsStringSync()));
  }
}

/// Boş MainActivity'ye `configureFlutterEngine` eklenir (kanallar tek satırla kaydolur).
void _patchMainActivityBase() {
  final activity = _mainActivity();
  if (activity == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; yerel kanallar eklenmedi.');
    return;
  }
  activity.writeAsStringSync(patchMainActivityBase(activity.readAsStringSync()));
}

File? _mainActivity() {
  final root = Directory('android/app/src/main/kotlin');
  if (!root.existsSync()) return null;
  return root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('MainActivity.kt')).firstOrNull;
}

/// Ekran süresi kanalı (tool/ekran_suresi_patch.dart). _patchMainActivityBase'den SONRA.
void _patchEkranSuresi() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; ekran süresi eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumEkran.kt').writeAsStringSync(ekranKotlin(pkg));
  activity.writeAsStringSync(patchEkranMainActivity(activity.readAsStringSync()));
}

/// Koç cevap yazarken süreci ayakta tutan kısa servis. _patchMainActivityBase'den SONRA.
void _patchCevapServisi() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; cevap servisi eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumCevap.kt').writeAsStringSync(cevapKotlin(pkg));
  activity.writeAsStringSync(patchCevapMainActivity(activity.readAsStringSync()));
}

/// Sesli alarmlar: Kotlin dosyası ve ses kayıtları (tool/android_ses). _patchMainActivityBase'den SONRA.
void _patchAlarm() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; alarm eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumAlarm.kt').writeAsStringSync(alarmKotlin(pkg));
  activity.writeAsStringSync(patchAlarmMainActivity(activity.readAsStringSync()));
  final hedef = Directory('android/app/src/main/res/raw')..createSync(recursive: true);
  for (final f in Directory('tool/android_ses/res/raw').listSync().whereType<File>()) {
    f.copySync('${hedef.path}/${f.uri.pathSegments.last}');
  }
}

/// Telefon nöbeti ve el sıkışma (tool/nobet_patch.dart). _patchAlarm'dan SONRA.
void _patchNobet() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; telefon nöbeti eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumNobet.kt').writeAsStringSync(nobetKotlin(pkg));
  activity.writeAsStringSync(patchNobetMainActivity(activity.readAsStringSync()));
}

/// Uygulama kapalıyken kontrol (tool/kontrol_patch.dart). _patchAlarm ve _patchNobet'ten SONRA.
void _patchKontrol() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; kapalıyken kontrol eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumKontrol.kt').writeAsStringSync(kontrolKotlin(pkg));
  activity.writeAsStringSync(patchKontrolMainActivity(activity.readAsStringSync()));
}

/// PDF sayfasını resme çeviren kanal. _patchMainActivityBase'den SONRA.
void _patchPdf() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; PDF kanalı eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumPdf.kt').writeAsStringSync(pdfKotlin(pkg));
  activity.writeAsStringSync(patchPdfMainActivity(activity.readAsStringSync()));
}

/// Sesle yazma ve okuma kanalı (tool/ses_patch.dart). _patchMainActivityBase'den SONRA.
void _patchSes() {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; ses kanalı eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumSes.kt').writeAsStringSync(sesKotlin(pkg));
  activity.writeAsStringSync(patchSesMainActivity(activity.readAsStringSync()));
}

/// Health Connect (salt okuma): bağımlılık, izinler, Kotlin kanalı. _patchMainActivityBase'den SONRA.
void _patchHealth(File kts, File groovy, File manifest) {
  final activity = _mainActivity();
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; sağlık kanalı eklenmedi.');
    return;
  }
  if (kts.existsSync()) {
    kts.writeAsStringSync(patchHealthKts(kts.readAsStringSync()));
  } else if (groovy.existsSync()) {
    groovy.writeAsStringSync(patchHealthGroovy(groovy.readAsStringSync()));
  }
  manifest.writeAsStringSync(patchHealthManifest(manifest.readAsStringSync()));
  File('${activity.parent.path}/KocumHealth.kt').writeAsStringSync(healthKotlin(pkg));
  activity.writeAsStringSync(patchHealthMainActivity(activity.readAsStringSync()));
}

/// Claude API anahtarı için Keystore korumalı depo (kanal kocum/secure).
/// _patchMainActivityBase'den SONRA çalışmalı.
void _patchSecureStore() {
  final root = Directory('android/app/src/main/kotlin');
  final activity = root.existsSync()
      ? root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('MainActivity.kt')).firstOrNull
      : null;
  final pkg = activity == null ? null : packageOf(activity.readAsStringSync());
  if (activity == null || pkg == null) {
    stderr.writeln('Uyarı: MainActivity.kt bulunamadı; güvenli depo eklenmedi.');
    return;
  }
  File('${activity.parent.path}/KocumSecure.kt').writeAsStringSync(secureKotlin(pkg));
  activity.writeAsStringSync(patchSecureMainActivity(activity.readAsStringSync()));
}

/// Koçum simgesi: tool/android_icon/res altındakiler (tool/make_icon.py ile
/// üretilir) Flutter'ın varsayılan simgelerinin üzerine kopyalanır.
void _copyLauncherIcons() {
  final src = Directory('tool/android_icon/res');
  final dst = Directory('android/app/src/main/res');
  if (!src.existsSync() || !dst.existsSync()) {
    stderr.writeln('Uyarı: uygulama simgesi kopyalanamadı (klasör yok).');
    return;
  }
  var count = 0;
  for (final entity in src.listSync(recursive: true)) {
    if (entity is! File) continue;
    final relative = entity.path.substring(src.path.length + 1);
    final target = File('${dst.path}/$relative');
    target.parent.createSync(recursive: true);
    entity.copySync(target.path);
    count++;
  }
  stdout.writeln('Uygulama simgesi: $count dosya kopyalandı.');
}

void _patchManifest(File file) {
  var s = file.readAsStringSync();

  // Zamanlanmış hatırlatıcılar: telefon yeniden başlayınca yeniden kurulsun.
  if (!s.contains('RECEIVE_BOOT_COMPLETED')) {
    s = s.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application',
    );
  }
  if (!s.contains('ScheduledNotificationReceiver')) {
    s = s.replaceFirst('</application>', '''
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    </application>''');
  }

  if (!s.contains('POST_NOTIFICATIONS')) {
    s = s.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n    <application',
    );
  }
  // Eski sürümün eklediği uCrop etkinliği: kütüphane artık yok, kaynağı da yok.
  s = s.replaceAll(
    RegExp(r'\s*<activity\s+android:name="com\.yalantis\.ucrop\.UCropActivity"[^>]*/>'),
    '',
  );
  // Ad yer tutucudur: release "Koçum", debug "Koçum (deneme)" (tool/gece_patch.dart).
  s = patchGeceManifest(s);
  // Sesle yazma ve sesli sohbet: mikrofon izni (düğmeye basınca istenir).
  s = patchSesManifest(s);
  // İnternet: koç Claude API'ye doğrudan bağlanır.
  s = addInternetPermission(s);
  // Ekran süresi: kullanıcı Ayarlar > Kullanım erişimi'nden açar.
  s = addLauncherQuery(addUsageStatsPermission(s));
  // Koç cevap yazarken uygulamadan çıkılınca kısa servis.
  s = addCevapServisi(s);
  // Çalışma alarmları: tam zamanlı alarm, kısa ses servisi, kilit ekranında kapatma.
  s = patchAlarmManifest(s);
  // Telefon nöbeti: servis, alıcı, tam sayfa ve izinler (tool/nobet_patch.dart).
  s = patchNobetManifest(s);
  // Uygulama kapalıyken kontrol: iş ve alıcı.
  s = patchKontrolManifest(s);
  file.writeAsStringSync(s);
}

void _patchKts(File file) {
  var s = file.readAsStringSync();
  if (s.contains('isCoreLibraryDesugaringEnabled')) return;

  if (s.contains('compileOptions {')) {
    s = s.replaceFirst('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true');
  } else {
    s = s.replaceFirst(
      'android {',
      'android {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }',
    );
  }
  s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:$_desugarVersion")\n}\n';
  file.writeAsStringSync(s);
}

void _patchGroovy(File file) {
  var s = file.readAsStringSync();
  if (s.contains('coreLibraryDesugaringEnabled')) return;

  if (s.contains('compileOptions {')) {
    s = s.replaceFirst('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true');
  } else {
    s = s.replaceFirst(
      'android {',
      'android {\n    compileOptions {\n        coreLibraryDesugaringEnabled true\n    }',
    );
  }
  s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:$_desugarVersion'\n}\n";
  file.writeAsStringSync(s);
}

// ───────────────────────── Sabit imza ─────────────────────────
//
// Her derleme farklı bir hata ayıklama anahtarıyla imzalanırsa Android yeni
// sürümü eskisinin üstüne kurmaz; kaldır-yükle gerekir ve veriler silinir.
// key.properties (CI'da GitHub Secrets'tan üretilir) varsa release APK hep
// aynı anahtarla imzalanır ve güncellemeler üstüne kurulur.

const _signingMarker = 'kocum-release-signing';

   void _patchSigningKts(File file) {
     var s = file.readAsStringSync();
     if (s.contains(_signingMarker)) return;
     // Kotlin DSL'de import dosyanın en başında olmalı.
     s = 'import java.util.Properties\n\n$s';

  const header = '''
// $_signingMarker: android/key.properties varsa sabit anahtarla imzala.
val kocumKeystoreProperties = Properties()
val kocumKeystoreFile = rootProject.file("key.properties")
if (kocumKeystoreFile.exists()) {
    kocumKeystoreFile.inputStream().use { kocumKeystoreProperties.load(it) }
}

''';
  const configs = '''
    signingConfigs {
        create("release") {
            if (kocumKeystoreFile.exists()) {
                keyAlias = kocumKeystoreProperties.getProperty("keyAlias")
                keyPassword = kocumKeystoreProperties.getProperty("keyPassword")
                storeFile = kocumKeystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = kocumKeystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {''';
  const pick =
      'signingConfig = if (kocumKeystoreFile.exists()) signingConfigs.getByName("release") '
      'else signingConfigs.getByName("debug")';

  final androidBlock = RegExp(r'^android \{', multiLine: true);
  if (!androidBlock.hasMatch(s) || !s.contains('    buildTypes {')) {
    stderr.writeln('Uyarı: build.gradle.kts beklenen biçimde değil; sabit imza eklenemedi.');
    return;
  }
  s = s.replaceFirst(androidBlock, '${header}android {');
  s = s.replaceFirst('    buildTypes {', configs);
  if (s.contains('signingConfig = signingConfigs.getByName("debug")')) {
    s = s.replaceFirst('signingConfig = signingConfigs.getByName("debug")', pick);
  } else {
    s = s.replaceFirst(RegExp(r'release \{'), 'release {\n            $pick');
  }
  file.writeAsStringSync(s);
}

void _patchSigningGroovy(File file) {
  var s = file.readAsStringSync();
  if (s.contains(_signingMarker)) return;

  const header = '''
// $_signingMarker: android/key.properties varsa sabit anahtarla imzala.
def kocumKeystoreProperties = new Properties()
def kocumKeystoreFile = rootProject.file('key.properties')
if (kocumKeystoreFile.exists()) {
    kocumKeystoreFile.withReader('UTF-8') { kocumKeystoreProperties.load(it) }
}

''';
  const configs = '''
    signingConfigs {
        release {
            if (kocumKeystoreFile.exists()) {
                keyAlias kocumKeystoreProperties['keyAlias']
                keyPassword kocumKeystoreProperties['keyPassword']
                storeFile file(kocumKeystoreProperties['storeFile'])
                storePassword kocumKeystoreProperties['storePassword']
            }
        }
    }

    buildTypes {''';
  const pick = 'signingConfig kocumKeystoreFile.exists() ? signingConfigs.release : signingConfigs.debug';

  final androidBlock = RegExp(r'^android \{', multiLine: true);
  if (!androidBlock.hasMatch(s) || !s.contains('    buildTypes {')) {
    stderr.writeln('Uyarı: build.gradle beklenen biçimde değil; sabit imza eklenemedi.');
    return;
  }
  s = s.replaceFirst(androidBlock, '${header}android {');
  s = s.replaceFirst('    buildTypes {', configs);
  s = s.replaceFirst(RegExp(r'signingConfig\s*=?\s*signingConfigs\.debug'), pick);
  file.writeAsStringSync(s);
}

const _marker = 'kocum-force-compile-sdk';

/// Bazı eklentiler eski bir compileSdk ile yayınlanmış
/// ama bağımlılıkları 34 ve üstünü istiyor; derleme "checkReleaseAarMetadata"
/// adımında düşüyor. Tüm kütüphane modüllerini yeni SDK ile derleriz.
void _patchRootGradle() {
  final kts = File('android/build.gradle.kts');
  final groovy = File('android/build.gradle');

  if (kts.existsSync()) {
    final s = kts.readAsStringSync();
    if (s.contains(_marker)) return;
    kts.writeAsStringSync(s + _rootKts);
  } else if (groovy.existsSync()) {
    final s = groovy.readAsStringSync();
    if (s.contains(_marker)) return;
    groovy.writeAsStringSync(s + _rootGroovy);
  } else {
    stderr.writeln('android/build.gradle(.kts) bulunamadı.');
    exit(1);
  }
}

// Eklenti sınıflarına bağlı olmamak için yansıma (reflection) kullanılır;
// kök betiğin sınıf yolunda Android eklentisi olmayabilir.
const _rootKts = r'''

// kocum-force-compile-sdk: eski eklentileri yeni Android SDK ile derle.
subprojects {
    val forceCompileSdk: Project.() -> Unit = {
        if (plugins.hasPlugin("com.android.library")) {
            val androidExt = extensions.findByName("android")
            val setter = androidExt?.javaClass?.methods?.firstOrNull {
                (it.name == "compileSdkVersion" || it.name == "setCompileSdkVersion") &&
                    it.parameterTypes.size == 1 &&
                    it.parameterTypes[0] == Int::class.javaPrimitiveType
            }
            setter?.invoke(androidExt, 36)
        }
    }
    if (state.executed) forceCompileSdk() else afterEvaluate { forceCompileSdk() }
}
''';

const _rootGroovy = r'''

// kocum-force-compile-sdk: eski eklentileri yeni Android SDK ile derle.
subprojects {
    def forceSdk = { p ->
        if (p.plugins.hasPlugin('com.android.library')) {
            p.android.compileSdkVersion 36
        }
    }
    if (project.state.executed) {
        forceSdk(project)
    } else {
        project.afterEvaluate { forceSdk(project) }
    }
}
''';
