import 'package:flutter_test/flutter_test.dart';

import '../tool/alarm_patch.dart';
import '../tool/kontrol_patch.dart';
import '../tool/main_activity_patch.dart';
import '../tool/nobet_patch.dart';

void main() {
  const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x">\n    </application>\n</manifest>';

  test('MainActivity ve manifest: bir kez, dışa kapalı, telefon açılınca yeniden kurulur', () {
    final a = patchKontrolMainActivity(patchNobetMainActivity(patchAlarmMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n'))));
    expect(patchKontrolMainActivity(a), a);
    expect(kontrolRegisterCall.allMatches(a), hasLength(1));
    final s = patchKontrolManifest(patchNobetManifest(patchAlarmManifest(m)));
    expect(patchKontrolManifest(s), s);
    expect(s, contains('android.permission.BIND_JOB_SERVICE'));
    expect(s.contains('android:exported="true"'), isFalse);
    expect(s.substring(s.indexOf('KocumKontrolAlici')), contains('BOOT_COMPLETED'));
  });

  test('Kotlin: dolar işareti yok, ağ yok, yedek alarm işten önce kurulur, güncelleme beklenir', () {
    final k = kontrolKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k.contains(r'$'), isFalse);
    expect(k.contains('http'), isFalse);
    expect(k.indexOf('alarm(c, simdi + YEDEK_MS)'), lessThan(k.indexOf('js.schedule')));
    expect(k, contains('if (!KocumKontrol.surumTamam(this)'));
    expect(k, contains('"kocKontrolGirisi"'));
  });
}
