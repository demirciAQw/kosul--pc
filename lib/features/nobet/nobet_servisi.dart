import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'domain/nobet.dart';

/// Telefonun nöbet için izin durumu. Android dışında hepsi varsayılandır.
class NobetDurumu {
  const NobetDurumu({this.kullanim = false, this.ustte = false, this.araBitis});

  /// Kullanım erişimi: hangi uygulamanın açık olduğunu görmek için.
  final bool kullanim;

  /// Diğer uygulamaların üzerinde gösterme: tam sayfa uyarı için.
  final bool ustte;

  /// "10 dakika ara" ya da "bugünlük kapat" bu ana kadar.
  final DateTime? araBitis;
}

/// Yerel kanal `kocum/nobet` (tool/nobet_patch.dart). Kanal yokken sessizce geçer.
class NobetServisi {
  const NobetServisi();
  static const _ch = MethodChannel('kocum/nobet');

  Future<T?> _cagir<T>(String ad, [Map<String, Object?>? arg]) async {
    try {
      return await _ch.invokeMethod<T>(ad, arg);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> kur(List<NobetPenceresi> l, NobetAyari a) => _cagir<void>('kur', {
        'liste': jsonEncode([for (final p in l) p.toJson()]),
        'ayar': jsonEncode({'flas': a.flas, 'izinli': a.izinli.keys.toList()}),
      });

  /// Uyarıyı 20 saniye gösterir.
  Future<void> dene(NobetAyari a) => _cagir<void>('dene', {'ayar': jsonEncode({'flas': a.flas, 'izinli': const <String>[]})});

  /// Verilmiş arayı kaldırır.
  Future<void> araBitir() => _cagir<void>('araBitir');

  Future<NobetDurumu> durum() async {
    final m = await _cagir<Map<Object?, Object?>>('durum') ?? const {};
    final ara = (m['ara'] as num?)?.toInt() ?? 0;
    return NobetDurumu(
      kullanim: m['kullanim'] == true,
      ustte: m['ustte'] == true,
      araBitis: ara > DateTime.now().millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(ara) : null,
    );
  }

  Future<void> ustteIzniAc() => _cagir<void>('ustteAc');

  /// Telefon sallanınca bir kez tamamlanır. Sensör yoksa null döner. [iptal] dinlemeyi bırakır.
  Future<bool?> sallamaBekle() => _cagir<bool>('salla');
  Future<void> sallamaBirak() => _cagir<void>('sallaBirak');
}
