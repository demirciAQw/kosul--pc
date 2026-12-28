import 'package:flutter/services.dart';

/// Kapalıyken kontrolün yerel ucu (kanal `kocum/kontrol`, tool/kontrol_patch.dart). Android dışında ve
/// kanal yokken sessizce geçer.
class KontrolKoprusu {
  const KontrolKoprusu();
  static const kanal = MethodChannel('kocum/kontrol');

  static Future<void> _cagir(String ad, [Object? arg]) async {
    try {
      await kanal.invokeMethod<void>(ad, arg);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Sıradaki kontrol; null: kontrol yok.
  Future<void> kur(DateTime? t) => _cagir('kur', {'sonraki': t?.millisecondsSinceEpoch ?? 0});

  /// Arayüz veritabanını açmadan önce: süren kapalı kontrol varsa bıraktırır (veritabanı iki yerden
  /// açılmasın).
  static Future<void> arayuzBasliyor() => _cagir('arayuzBasliyor');

  /// Kapalı kontrol bitti (yalnız başsız motor çağırır).
  static Future<void> bitti(String ne) => _cagir('bitti', {'ne': ne});
}
