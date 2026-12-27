import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/platform.dart';
import '../ocr/data/page_image_tools.dart';
import 'data/koc_arac_yurutucu.dart' show SoruKirpici;

const _kanal = MethodChannel('kocum/pdf');

/// Soruyu ekten keser: PDF ise önce sayfa resme çevrilir. Claude'a ikinci görsel gitmez; kesme
/// telefondadır. Çıktı, elle çekilen soru fotoğrafları gibi WebP'dir.
Future<String?> _kirp(String yol, List<int>? kutu, {int? sayfa}) async {
  final gecici = <String>[];
  try {
    var kaynak = yol;
    if (sayfa != null) {
      final s = await _kanal.invokeMethod<String>('sayfa', {'yol': yol, 'no': sayfa - 1, 'genislik': 2000});
      if (s == null) return null;
      kaynak = s;
      gecici.add(s);
    }
    if (kutu != null) {
      final k = await FlutterPageImageTools().crop(kaynak, [for (final x in kutu) x / 1000], enUzun: 2000);
      if (k == null) return null;
      kaynak = k;
      gecici.add(k);
    }
    if (gecici.isEmpty) return null;
    final hedef = '${(await getTemporaryDirectory()).path}/koc_soru_${DateTime.now().microsecondsSinceEpoch}.webp';
    final w = await FlutterImageCompress.compressAndGetFile(kaynak, hedef, quality: 82, minWidth: 2000, minHeight: 2000, format: CompressFormat.webp);
    if (w != null) return w.path;
    gecici.remove(kaynak);
    return kaynak;
  } catch (_) {
    return null;
  } finally {
    for (final g in gecici) {
      try {
        await File(g).delete();
      } catch (_) {}
    }
  }
}

final soruKirpiciProvider = Provider<SoruKirpici?>((ref) => isAndroid ? _kirp : null);
