import 'dart:async';

import 'package:kocum/features/ses/ses_motoru.dart';

/// Telefonun ses hizmeti yerine: ne istendiğini tutar, olayları test verir.
class SahteSes implements SesMotoru {
  final _c = StreamController<SesOlayi>.broadcast(sync: true);
  final cagrilar = <String>[];
  final okunan = <(String, String)>[];
  bool tanima = true, izin = true, izinVerilir = true;
  int dinleme = 0;

  void olay(SesOlayi o) => _c.add(o);

  /// Sıradaki okuma parçası bitti.
  void okundu({bool dilYok = false}) => olay(SesOkundu(okunan[_biten++].$2, tamam: !dilYok, dilYok: dilYok));
  int _biten = 0;

  @override
  Stream<SesOlayi> get olaylar => _c.stream;
  @override
  Future<SesDurumu> durum() async => (tanima: tanima, izin: izin, hizmet: 'Google');
  @override
  Future<bool> izinIste() async {
    cagrilar.add('izin');
    return izin = izinVerilir;
  }

  @override
  Future<void> dinle({int sessizlikMs = 1500}) async {
    dinleme++;
    cagrilar.add('dinle');
  }

  @override
  Future<void> bitir() async => cagrilar.add('bitir');
  @override
  Future<void> birak() async => cagrilar.add('birak');
  @override
  Future<void> oku(String metin, String id) async => okunan.add((metin, id));
  @override
  Future<void> sus() async {
    cagrilar.add('sus');
    _biten = okunan.length;
  }

  @override
  Future<void> ekranAcik(bool acik) async => cagrilar.add('ekran:$acik');
  @override
  Future<bool> ayarAc({required bool ses}) async {
    cagrilar.add('ayar:$ses');
    return true;
  }
}
