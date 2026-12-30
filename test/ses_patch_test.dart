import 'package:flutter_test/flutter_test.dart';

import '../tool/main_activity_patch.dart';
import '../tool/ses_patch.dart';

void main() {
  test('MainActivity: kayıt satırı bir kez', () {
    final a = patchSesMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n'));
    expect(patchSesMainActivity(a), a);
    expect(sesRegisterCall.allMatches(a), hasLength(1));
  });

  test('manifest: mikrofon izni, mikrofonsuz telefonda da kurulur, hizmet görünür; idempotent', () {
    const m = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="x">\n    </application>\n    <queries>\n    </queries>\n</manifest>';
    final s = patchSesManifest(m);
    expect('android.permission.RECORD_AUDIO"'.allMatches(s), hasLength(1));
    expect(s, contains('android.hardware.microphone" android:required="false"'));
    expect(s, contains('android.speech.RecognitionService'));
    expect('<queries>'.allMatches(s), hasLength(1));
    expect(patchSesManifest(s), s);
  });

  test('Kotlin: Türkçe dinler, sesi dosyaya yazmaz, dolar işareti yok', () {
    final k = sesKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k, contains('"tr-TR"'));
    expect(k, isNot(contains('MediaRecorder')));
    expect(k, isNot(contains('AudioRecord')));
    expect(k, isNot(contains('synthesizeToFile')));
    expect(k.contains(r'$'), isFalse);
  });
}
