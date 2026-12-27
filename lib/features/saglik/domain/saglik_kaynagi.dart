/// Telefonun sağlık kaydı (Android: Health Connect). Saf Dart; platform okuması arkasındadır.
library;

import 'saglik.dart';

enum SaglikTuru {
  uyku('uyku'),
  adim('adim'),
  egzersiz('egzersiz');

  const SaglikTuru(this.anahtar);
  final String anahtar;
}

/// Ayarın istediği türler.
Set<SaglikTuru> istenenTurler(SaglikAyari a) => {
      if (a.uyku) SaglikTuru.uyku,
      if (a.hareket) ...[SaglikTuru.adim, SaglikTuru.egzersiz],
    };

enum SaglikHazirlik {
  /// Bu telefonda yok.
  yok,

  /// Health Connect uygulaması kurulmalı ya da güncellenmeli (Android 13 ve altı).
  kur,
  hazir,
}

class SaglikKaynakDurumu {
  const SaglikKaynakDurumu({required this.hazirlik, this.izinler = const {}});
  final SaglikHazirlik hazirlik;
  final Set<SaglikTuru> izinler;
}

class SaglikOkuma {
  const SaglikOkuma({this.uyku = const [], this.adim = const [], this.egzersiz = const []});
  final List<HamUyku> uyku;
  final List<(String gun, int adim)> adim;
  final List<HamEgzersiz> egzersiz;
}

abstract interface class SaglikKaynagi {
  bool get destekleniyor;
  Future<SaglikKaynakDurumu> durum();

  /// Sistem izin ekranını açar, dönüşte güncel durumu verir.
  Future<SaglikKaynakDurumu> izinIste(Set<SaglikTuru> turler);

  /// Yalnız izni verilmiş türler istenir. Okunamazsa null.
  Future<SaglikOkuma?> oku(DateTime bas, DateTime bit, Set<SaglikTuru> turler);

  /// Koçum'un Health Connect izin sayfası.
  Future<bool> izinAyariAc();
  Future<bool> magazaAc();

  /// Huawei Sağlık uygulaması (kuruluysa).
  Future<bool> saatUygulamasiAc();
}

/// Desteklenmeyen platform.
class OlcumsuzSaglik implements SaglikKaynagi {
  const OlcumsuzSaglik();
  static const _yok = SaglikKaynakDurumu(hazirlik: SaglikHazirlik.yok);
  @override
  bool get destekleniyor => false;
  @override
  Future<SaglikKaynakDurumu> durum() async => _yok;
  @override
  Future<SaglikKaynakDurumu> izinIste(Set<SaglikTuru> turler) async => _yok;
  @override
  Future<SaglikOkuma?> oku(DateTime bas, DateTime bit, Set<SaglikTuru> turler) async => null;
  @override
  Future<bool> izinAyariAc() async => false;
  @override
  Future<bool> magazaAc() async => false;
  @override
  Future<bool> saatUygulamasiAc() async => false;
}
