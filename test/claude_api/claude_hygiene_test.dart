import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dartFiles(String dir) => Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

String _kod(File f) => f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');

/// Anahtar/istek/yanıt günlüğe yazılmasın: Claude API ve koç kodunda günlük çağrısı yok.
void main() {
  test('claude_api ve koc kodunda print/debugPrint/log/stderr yazımı yok', () {
    final files = [..._dartFiles('lib/features/claude_api'), ..._dartFiles('lib/features/koc')];
    expect(files, isNotEmpty);
    final bad = RegExp(r'\b(print|debugPrint|developer\.log|stderr\.write\w*|stdout\.write\w*)\s*\(');
    for (final f in files) {
      expect(bad.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });

  test('anahtar app_meta / veritabanı / eşitleme koduna girmez', () {
    final src = [for (final f in _dartFiles('lib/features/claude_api')) _kod(f)].join('\n');
    expect(src, isNot(contains('app_meta')));
    expect(src, isNot(contains('appDatabaseProvider')));
    expect(src, isNot(contains('customStatement')));
  });

  test('koc kodu anahtarı bilmez: ApiKeyStore/apiKeyStoreProvider/x-api-key/reveal yok (büyük/küçük harf duyarsız); ApiKey tipini yalnız Claude modeli alır', () {
    for (final f in _dartFiles('lib/features/koc')) {
      final src = _kod(f).toLowerCase();
      expect(src, isNot(contains('apikeystore')), reason: f.path); // ApiKeyStore ve apiKeyStoreProvider
      expect(src, isNot(contains('x-api-key')), reason: f.path);
      expect(src, isNot(contains('reveal(')), reason: f.path);
      expect(src, isNot(contains('sk-ant')), reason: f.path);
      if (!f.path.endsWith('claude_coach_model.dart')) expect(src, isNot(contains('apikey')), reason: f.path);
    }
  });

  test('koc domain ve data saf Dart: flutter içe aktarması yok', () {
    for (final f in [..._dartFiles('lib/features/koc/domain'), ..._dartFiles('lib/features/koc/data')]) {
      expect(f.readAsStringSync(), isNot(contains('package:flutter')), reason: f.path);
    }
  });
}
