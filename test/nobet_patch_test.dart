import 'package:flutter_test/flutter_test.dart';

import '../tool/alarm_patch.dart';
import '../tool/main_activity_patch.dart';
import '../tool/nobet_patch.dart';

void main() {
  const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x">\n    </application>\n</manifest>';

  test('MainActivity ve manifest: bir kez, alarmla birlikte, dışa kapalı', () {
    final a = patchNobetMainActivity(patchAlarmMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n')));
    expect(patchNobetMainActivity(a), a);
    expect(a, contains(alarmRegisterCall));
    final s = patchNobetManifest(patchAlarmManifest(m));
    expect(patchNobetManifest(s), s);
    expect(RegExp(r'FOREGROUND_SERVICE"').allMatches(s), hasLength(1));
    expect(s, contains('android:foregroundServiceType="specialUse"'));
    expect(s, contains('PROPERTY_SPECIAL_USE_FGS_SUBTYPE'));
    expect(s.contains('android:exported="true"'), isFalse);
  });

  test('Kotlin: dolar işareti yok; flaş saniyede bir; acil çıkış, görüşme ve alarm korunur', () {
    final k = nobetKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k.contains(r'$'), isFalse);
    expect(k, contains('if (yanik) 400L else 600L'));
    expect('10 dakika ara'.allMatches(k).length, greaterThanOrEqualTo(2));
    expect('Bugünlük kapat'.allMatches(k).length, greaterThanOrEqualTo(2));
    expect(k, contains('AudioManager.MODE_NORMAL) return false'));
    expect(k, contains('KocumAlarmServisi.canli != null) return false'));
    expect(k, contains('Intent.ACTION_DIAL'));
    // Titreşim alarm niteliğinde ve kesintisiz; bildirim kanalı ayrıca titremez.
    expect(k, contains('VibrationAttributes.USAGE_ALARM'));
    expect(k, contains('KocumTitresim.ver(this, KocumTitresim.SUREKLI, true)'));
    expect(k, contains('k.enableVibration(false)'));
    // Odak modu sessizdir: kendi kanalı düşük önemli, titreşimsiz; görüşme bölünmez.
    expect(k, contains('KANAL_ODAK, "Odak modu", NotificationManager.IMPORTANCE_LOW'));
    final cikar = k.substring(k.indexOf('private fun cikar('), k.indexOf('private fun kaciyor('));
    expect(cikar.contains('KocumTitresim'), isFalse);
    expect(cikar, contains('AudioManager.MODE_NORMAL) return false'));
    // Engellenemeyenler (telefon, mesaj, WhatsApp, ayarlar, saat…) listeden düşer; erişilebilirlik izni istenmez.
    expect(k, contains('com.whatsapp'));
    expect(k, contains('getDefaultSmsPackage'));
    expect(k, contains('if (!hep.contains(it)) engelli.add(it)'));
    expect(k.contains('AccessibilityService'), isFalse);
    // İnternet yok, yapay zekâ yok.
    expect(k.contains('http'), isFalse);
  });
}
