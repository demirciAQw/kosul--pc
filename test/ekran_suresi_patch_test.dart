import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/ekran_suresi_patch.dart';
import '../tool/main_activity_patch.dart';
import '../tool/secure_store_patch.dart';

void main() {
  test('MainActivity: kayıt satırı bir kez, güvenli depoyla birlikte', () {
    var a = patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n');
    a = patchSecureMainActivity(a);
    a = patchEkranMainActivity(a);
    expect(a, contains(ekranRegisterCall));
    expect(a, contains(secureRegisterCall));
    expect(patchEkranMainActivity(a), a);
    expect(ekranRegisterCall.allMatches(a), hasLength(1));
  });

  test('manifest: izin ve tools ad alanı, idempotent', () {
    const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x"></application>\n</manifest>';
    final s = addUsageStatsPermission(m);
    expect(s, contains('android.permission.PACKAGE_USAGE_STATS'));
    expect(s, contains('xmlns:tools="http://schemas.android.com/tools"'));
    expect(s, contains('tools:ignore="ProtectedPermissions"'));
    expect(addUsageStatsPermission(s), s);
    expect('xmlns:tools='.allMatches(addUsageStatsPermission(s)), hasLength(1));
  });

  test('manifest: uygulama adları için yalnız simgesi olanlar sorgulanır, idempotent', () {
    const m = '<manifest>\n    <application/>\n    <queries>\n        <intent/>\n    </queries>\n</manifest>';
    final s = addLauncherQuery(m);
    expect(s, contains('android.intent.category.LAUNCHER'));
    expect('<queries>'.allMatches(s), hasLength(1));
    expect(addLauncherQuery(s), s);
    expect(addLauncherQuery('<manifest>\n</manifest>'), contains('<queries>'));
    expect(s, isNot(contains('QUERY_ALL_PACKAGES')));
  });

  test('Kotlin: kanal, izin denetimi; dolar işareti, günlük ve tüm paketleri görme izni yok', () {
    final k = ekranKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k, contains('"kocum/ekran"'));
    expect(k, contains('OPSTR_GET_USAGE_STATS'));
    expect(k, contains('"izinVarMi"'));
    expect(k, contains('"kullanim"'));
    // Kısıtlı ayarlar (Android 13+) için Koçum'un uygulama bilgisi sayfası.
    expect(k, contains('"uygulamaBilgisi"'));
    expect(k, contains('ACTION_APPLICATION_DETAILS_SETTINGS'));
    expect(k.contains(r'$'), isFalse);
    expect(k.contains('Log.'), isFalse);
    expect(k.contains('QUERY_ALL_PACKAGES'), isFalse);
    expect(k.contains('e.message'), isFalse);
  });

  test('patch_android.dart ekran süresi yamasını tabandan sonra çağırır', () {
    final s = File('tool/patch_android.dart').readAsStringSync();
    expect(s.indexOf('_patchMainActivityBase();'), lessThan(s.indexOf('_patchEkranSuresi();')));
    expect(s, contains('addUsageStatsPermission'));
  });
}
