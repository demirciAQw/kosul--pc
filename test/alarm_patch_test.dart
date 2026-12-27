import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';

import '../tool/alarm_patch.dart';
import '../tool/cevap_servisi_patch.dart';
import '../tool/ekran_suresi_patch.dart';
import '../tool/main_activity_patch.dart';

void main() {
  const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x">\n    </application>\n</manifest>';

  test('MainActivity: kayıt satırı bir kez', () {
    final a = patchAlarmMainActivity(patchCevapMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n')));
    expect(patchAlarmMainActivity(a), a);
    expect(alarmRegisterCall.allMatches(a), hasLength(1));
    expect(a, contains(cevapRegisterCall));
  });

  test('manifest: izinler, servis, alıcı ve ekran dışa kapalı; idempotent; öbür yamalarla birlikte', () {
    final s = patchAlarmManifest(addCevapServisi(addLauncherQuery(m)));
    expect(patchAlarmManifest(s), s);
    expect(RegExp(r'FOREGROUND_SERVICE"').allMatches(s), hasLength(1));
    for (final izin in ['FOREGROUND_SERVICE_MEDIA_PLAYBACK', 'USE_EXACT_ALARM', 'SCHEDULE_EXACT_ALARM', 'USE_FULL_SCREEN_INTENT', 'VIBRATE', 'WAKE_LOCK']) {
      expect(s, contains('android.permission.$izin"'));
    }
    expect(s, contains('android:foregroundServiceType="mediaPlayback"'));
    expect(s.contains('android:exported="true"'), isFalse);
    expect('<queries>'.allMatches(s), hasLength(1));
    expect(s, contains('android.intent.action.BOOT_COMPLETED'));
  });

  test('Kotlin: dolar işareti yok, kendiliğinden susar, tek dokunuşla kapanır', () {
    final k = alarmKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k.contains(r'$'), isFalse);
    expect(k, contains('postDelayed({ kapat() }'));
    expect(k, contains('KEYCODE_VOLUME_DOWN'));
    // Uyanma alarmı çalarken gelen alarm sıraya girer; "Bugün sustur" yalnız ders alarmlarını susturur.
    expect(k, contains('siradaki = a'));
    expect(k, contains('if (dersMi(a) && simdi < susBitis(c))'));
  });

  test('uygulamadaki her hazır sesin kaydı ve Kotlin karşılığı var', () {
    final k = alarmKotlin('x');
    for (final s in AlarmSesi.values.where((s) => s.anahtar.startsWith('kocum_'))) {
      expect(File('tool/android_ses/res/raw/${s.anahtar}.ogg').existsSync(), isTrue, reason: s.anahtar);
      expect(k, contains('R.raw.${s.anahtar}'));
    }
    final kayitlar = Directory('tool/android_ses/res/raw').listSync().whereType<File>().map((f) => f.uri.pathSegments.last.replaceAll('.ogg', ''));
    expect({for (final s in AlarmSesi.values) s.anahtar}, containsAll(kayitlar));
  });
}
