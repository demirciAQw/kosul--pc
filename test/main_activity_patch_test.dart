import 'package:flutter_test/flutter_test.dart';

import '../tool/main_activity_patch.dart';
import '../tool/secure_store_patch.dart';

const _created = '''
package com.kocum.kocum

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity()
''';

void main() {
  test('paket adı okunur', () {
    expect(packageOf(_created), 'com.kocum.kocum');
    expect(packageOf('class X'), isNull);
  });

  test('boş MainActivity kanal kaydına hazırlanır, idempotent', () {
    final out = patchMainActivityBase(_created);
    expect(out, contains('package com.kocum.kocum'));
    expect(out, contains('super.configureFlutterEngine(flutterEngine)'));
    expect(patchMainActivityBase(out), out);
  });

  test('güvenli depo kaydı tabana eklenir', () {
    final out = patchSecureMainActivity(patchMainActivityBase(_created));
    expect(out, contains(secureRegisterCall));
    expect(patchSecureMainActivity(out), out);
  });
}
