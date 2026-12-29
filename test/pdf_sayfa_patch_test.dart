import 'package:flutter_test/flutter_test.dart';

import '../tool/main_activity_patch.dart';
import '../tool/pdf_sayfa_patch.dart';

void main() {
  test('kayıt satırı bir kez eklenir', () {
    final a = patchPdfMainActivity(patchMainActivityBase('package com.kocum.kocum\n\nclass MainActivity : FlutterActivity()\n'));
    expect(patchPdfMainActivity(a), a);
    expect(pdfRegisterCall.allMatches(a), hasLength(1));
  });

  test('Kotlin: paket adı doğru, dolar işareti yok, sayfa sınırı denetlenir', () {
    final k = pdfKotlin('com.kocum.kocum');
    expect(k, startsWith('package com.kocum.kocum'));
    expect(k, contains('no >= pdf.pageCount'));
    for (final m in ['"sayfa"', '"sayfaSayisi"', '"sayfalar"', '"ekran"']) {
      expect(k, contains(m));
    }
    expect(k.contains(r'$'), isFalse);
  });
}
