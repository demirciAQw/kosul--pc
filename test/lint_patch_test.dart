import 'package:flutter_test/flutter_test.dart';

import '../tool/lint_patch.dart';

void main() {
  test('kts: lintVital kapatılır, idempotent', () {
    final out = patchLintKts('android {\n}\n');
    expect(out, contains('checkReleaseBuilds = false'));
    expect(out, contains('abortOnError = false'));
    expect(lintMarker.allMatches(out).length, 1);
    expect(patchLintKts(out), out);
  });

  test('groovy: lintVital kapatılır, idempotent', () {
    final out = patchLintGroovy('android {\n}\n');
    expect(out, contains('checkReleaseBuilds false'));
    expect(patchLintGroovy(out), out);
  });
}
