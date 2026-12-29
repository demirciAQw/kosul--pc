// Emülatörde uygulamanın kendi indirme ve sayfa koduyla MEB kitaplarını dener. Yalnız sayı yazar;
// kitabın içeriğini hiçbir yere koymaz ve Claude'a hiç çıkmaz.
// `flutter build apk -t tool/emulator/indirme_dene.dart`
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:kocum/features/koc/data/kitap_indirici.dart';
import 'package:kocum/features/koc/domain/kitap_okuma.dart';
import 'package:kocum/features/koc/domain/meb_kitap.dart';
import 'package:kocum/features/koc/kitap_okuma_servisi.dart';
import 'package:path_provider/path_provider.dart';

/// 28 kitabın dörtte biri (0-3); verilmezse hepsi.
const dilim = int.fromEnvironment('DILIM', defaultValue: -1);

void yaz(String s) => print('KITAP: $s'); // ignore: avoid_print

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Directionality(textDirection: TextDirection.ltr, child: Text('deneme')));
  final d = await Directory('${(await getTemporaryDirectory()).path}/kitap').create(recursive: true);
  final s = AndroidKitapSayfaci();
  for (final k in [for (final (i, k) in mebKitaplari.indexed) if (dilim < 0 || i % 4 == dilim) k]) {
    final sure = Stopwatch()..start();
    try {
      final f = await KitapIndirici().indir(k, d);
      final mb = (await f.length() / 1048576).toStringAsFixed(1);
      final sn = sure.elapsed.inSeconds;
      sure.reset();
      final n = await s.sayfaSayisi(f);
      final p = kitabiBol(k.no, n)[2];
      final l = await s.ciz(f, p.bas, p.son, d);
      var bayt = 0, jeton = 0;
      for (final x in l) {
        final b = await x.readAsBytes();
        bayt += b.length;
        final r = (await (await ui.instantiateImageCodec(b)).getNextFrame()).image;
        final j = resimJetonu(r.width, r.height);
        if (j > sayfaJetonu || r.width < 900) throw StateError('resim ${r.width}x${r.height}');
        jeton += j;
        r.dispose();
        await x.delete();
      }
      yaz('TAMAM ${k.no} ${k.ad} ${mb}MB ${sn}sn, ${n == k.sayfa ? 'sayfa $n' : 'SAYFA FARKLI $n/${k.sayfa}'}, ${l.length} resim ${bayt ~/ 1024}KB, sayfa basina $jeton/${l.length} token, ${sure.elapsedMilliseconds}ms');
      await f.delete();
    } catch (e) {
      yaz('HATA ${k.no} ${k.ad} $e');
    }
  }
  yaz('BITTI');
}
