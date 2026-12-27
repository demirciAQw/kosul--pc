import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/ekran_suresi_patch.dart';
import '../tool/health_patch.dart';
import '../tool/main_activity_patch.dart';

const _manifest = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="x">
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
            </intent-filter>
        </activity>
    </application>
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT"/>
        </intent>
    </queries>
</manifest>
''';

void main() {
  test('manifest: üç okuma izni, gerekçe etkinlikleri, tek queries; idempotent', () {
    final s = patchHealthManifest(addLauncherQuery(_manifest));
    for (final p in healthPermissions) {
      expect('android:name="$p"'.allMatches(s), hasLength(1));
    }
    expect(healthPermissions.every((p) => p.contains('.READ_')), isTrue);
    expect(s, contains('androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE'));
    expect(s, contains('android.intent.action.VIEW_PERMISSION_USAGE'));
    expect(s, contains('com.google.android.apps.healthdata'));
    expect(s, contains('PROCESS_TEXT'));
    expect(s, contains('android.intent.category.LAUNCHER'));
    expect('<queries>'.allMatches(s), hasLength(1));
    // Gerekçe MainActivity'nin İÇİNDE.
    expect(s.indexOf('PERMISSIONS_RATIONALE'), lessThan(s.indexOf('</activity>')));
    expect(patchHealthManifest(s), s);
  });

  test('gradle: minSdk en az 26, bağımlılık bir kez', () {
    final k = patchHealthKts('android {\n    defaultConfig {\n        minSdk = flutter.minSdkVersion\n    }\n}\n');
    expect(k, contains('minSdk = maxOf(26, flutter.minSdkVersion)'));
    expect(k, contains('implementation("$healthDependency")'));
    expect(patchHealthKts(k), k);
    final g = patchHealthGroovy('android {\n    defaultConfig {\n        minSdkVersion flutter.minSdkVersion\n    }\n}\n');
    expect(g, contains('minSdkVersion Math.max(26, (flutter.minSdkVersion) as int)'));
    expect(patchHealthGroovy(g), g);
  });

  test('MainActivity kaydı bir kez', () {
    final a = patchHealthMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n'));
    expect(healthRegisterCall.allMatches(a), hasLength(1));
    expect(patchHealthMainActivity(a), a);
  });

  test('Kotlin: salt okuma, Android 14 izin yolu; dolar işareti, günlük, hata ayrıntısı yok', () {
    final k = healthKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k, contains('a.requestPermissions('));
    expect(k, contains('createRequestPermissionResultContract'));
    expect(k.contains(r'$'), isFalse);
    expect(k.contains('Log.'), isFalse);
    expect(k.contains('e.message'), isFalse);
    expect(k.contains('insertRecords'), isFalse);
    expect(k.contains('getWritePermission'), isFalse);
    expect(k.contains('HeartRate'), isFalse);
  });

  test('patch_android.dart sağlık yamasını MainActivity tabanından sonra çağırır', () {
    final s = File('tool/patch_android.dart').readAsStringSync();
    expect(s.indexOf('_patchMainActivityBase();'), lessThan(s.indexOf('_patchHealth(kts, groovy, manifest);')));
  });
}
