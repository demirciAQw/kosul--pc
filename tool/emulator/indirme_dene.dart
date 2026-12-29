// Emülatörde uygulamanın kendi indirme koduyla MEB kitabı indirip sayfa açar (yalnız sayı yazar,
// kitabın içeriğini hiçbir yere koymaz). `flutter build apk -t tool/emulator/indirme_dene.dart`
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kocum/features/koc/data/kitap_indirici.dart';
import 'package:kocum/features/koc/domain/meb_kitap.dart';
import 'package:path_provider/path_provider.dart';

void yaz(String s) => print('KITAP: $s'); // ignore: avoid_print

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Directionality(textDirection: TextDirection.ltr, child: Text('deneme')));
  final d = Directory('${(await getTemporaryDirectory()).path}/kitap');
  const kanal = MethodChannel('kocum/pdf');
  for (final k in mebKitaplari) {
    final s = Stopwatch()..start();
    try {
      final f = await KitapIndirici().indir(k, d);
      final mb = (await f.length() / 1048576).toStringAsFixed(1);
      final sn = s.elapsed.inSeconds;
      s.reset();
      var sayfa = '';
      for (final no in [0, 60, k.sayfa - 1]) {
        final y = await kanal.invokeMethod<String>('sayfa', {'yol': f.path, 'no': no, 'genislik': 1100});
        sayfa += y == null ? ' $no:YOK' : ' $no:${(await File(y).length()) ~/ 1024}KB';
        if (y != null) await File(y).delete();
      }
      final fazla = await kanal.invokeMethod<String>('sayfa', {'yol': f.path, 'no': k.sayfa, 'genislik': 100});
      yaz('TAMAM ${k.no} ${k.ad} ${mb}MB ${sn}sn sayfa$sayfa ${s.elapsedMilliseconds}ms ${fazla == null ? 'sayfa-sayisi-dogru' : 'SAYFA-FAZLA'}');
      await f.delete();
    } catch (e) {
      yaz('HATA ${k.no} ${k.ad} $e');
    }
  }
  yaz('BITTI');
}
