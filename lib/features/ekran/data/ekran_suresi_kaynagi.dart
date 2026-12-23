import 'package:flutter/services.dart';

import '../domain/ekran_suresi.dart';

/// Android: `kocum/ekran` kanalı (tool/ekran_suresi_patch.dart).
class AndroidEkranSuresi implements EkranSuresiKaynagi {
  const AndroidEkranSuresi();
  static const _kanal = MethodChannel('kocum/ekran');

  @override
  bool get destekleniyor => true;

  @override
  Future<bool> izinVarMi() async {
    try {
      return await _kanal.invokeMethod<bool>('izinVarMi') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> izinAc() async {
    try {
      return await _kanal.invokeMethod<bool>('izinAc') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> uygulamaBilgisiAc() async {
    try {
      return await _kanal.invokeMethod<bool>('uygulamaBilgisi') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<List<UygulamaSuresi>?> kullanim(DateTime bas, DateTime bit) async {
    try {
      final r = await _kanal.invokeListMethod<Object?>('kullanim', {'bas': bas.millisecondsSinceEpoch, 'bit': bit.millisecondsSinceEpoch});
      if (r == null) return const [];
      return [
        for (final x in r)
          if (x is Map && x['ms'] is num)
            UygulamaSuresi(
              ad: x['ad'] is String ? x['ad'] as String : (x['paket'] as String? ?? '?'),
              paket: x['paket'] as String?,
              dk: ((x['ms'] as num) / 60000).round(),
            ),
      ];
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
