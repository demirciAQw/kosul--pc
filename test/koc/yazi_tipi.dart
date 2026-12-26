import 'dart:io';

import 'package:flutter/services.dart';

/// Testlerde gerçek yazı genişliği: varsayılan test yazı tipi her harfi kare çizer, telefon düzenini
/// göstermez. Uygulamadaki Noto Sans, Roboto yerine kullanılır; simgeler Flutter'ın kendi dosyasından.
Future<void> yaziTipiYukle() async {
  Future<ByteData> oku(String yol) async => ByteData.sublistView(await File(yol).readAsBytes());
  for (final aile in ['Roboto', 'monospace']) {
    await (FontLoader(aile)
          ..addFont(oku('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(oku('assets/fonts/NotoSans-Bold.ttf')))
        .load();
  }
  final kok = Platform.environment['FLUTTER_ROOT'];
  final simge = File('$kok/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (kok != null && simge.existsSync()) await (FontLoader('MaterialIcons')..addFont(oku(simge.path))).load();
}
