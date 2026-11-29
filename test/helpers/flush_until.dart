import 'package:flutter_test/flutter_test.dart';

/// [start]'ın döndürdüğü kayıt bekleyişini bitene dek sahte ve gerçek saati dönüşümlü ilerletir.
///
/// Neden: kalem oturumunun kayıt kuyruğu, çizgi bitince sahte saatte (testWidgets bölgesi) kurulan
/// işleri de bekler. `tester.runAsync(flush)` içinde sahte saat ilerlemediği için bekleyiş hiç
/// bitmiyor ve test 10 dk'da zaman aşımına düşüyordu.
Future<void> flushUntil(WidgetTester t, Future<void> Function() start, {int rounds = 60}) async {
  var done = false;
  Object? error;
  start().then((_) => done = true, onError: (Object e) {
    error = e;
    done = true;
  });
  for (var i = 0; i < rounds && !done; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
  if (error != null) throw error!;
  if (!done) fail('kayıt kuyruğu bitmedi');
  await t.pump();
}
