import 'package:flutter_test/flutter_test.dart';

import '../tool/cevap_servisi_patch.dart';
import '../tool/main_activity_patch.dart';
import '../tool/secure_store_patch.dart';

void main() {
  test('MainActivity: kayıt satırı bir kez', () {
    var a = patchSecureMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n'));
    a = patchCevapMainActivity(a);
    expect(patchCevapMainActivity(a), a);
    expect(cevapRegisterCall.allMatches(a), hasLength(1));
    expect(a, contains(secureRegisterCall));
  });

  test('manifest: izin, kısa ve dışa kapalı servis; idempotent', () {
    const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x">\n    </application>\n</manifest>';
    final s = addCevapServisi(m);
    expect(s, contains('android.permission.FOREGROUND_SERVICE"'));
    expect(s, contains('android:foregroundServiceType="shortService"'));
    expect(s, contains('android:exported="false"'));
    expect(addCevapServisi(s), s);
    expect('KocumCevapServisi'.allMatches(s), hasLength(1));
  });

  test('Kotlin: süre dolunca ve kaydırılınca kapanır; dolar işareti yok', () {
    final k = cevapKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k, contains('override fun onTimeout'));
    expect(k, contains('override fun onTaskRemoved'));
    expect(k, contains('START_NOT_STICKY'));
    expect(k, contains('Intent.ACTION_VIEW, u'));
    expect(k, contains('u.scheme != "https"'));
    expect(k.contains(r'$'), isFalse);
  });
}
