/// Koçun kendi takvimi (saf Dart): gün gün, ders ders kısa notlar.
library;

enum GunlukTuru {
  yapti('yapti', 'Yaptı'),
  yapmadi('yapmadi', 'Yapmadı'),
  zorlandi('zorlandi', 'Zorlandı'),
  duzeldi('duzeldi', 'Düzeldi'),
  gun('gun', 'Gün'),
  not('not', 'Not');

  const GunlukTuru(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static GunlukTuru coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return GunlukTuru.not;
  }
}

/// Bilginin kaynağı: öğrencinin sözü, uygulamanın ölçümü ya da koçun tahmini.
enum GunlukKaynagi {
  ogrenciDedi('ogrenci_dedi', 'sen söyledin'),
  olculdu('olculdu', 'uygulama ölçtü'),
  cikarim('cikarim', 'koçun tahmini');

  const GunlukKaynagi(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static GunlukKaynagi coz(String? a) {
    for (final k in values) {
      if (k.anahtar == a) return k;
    }
    return GunlukKaynagi.cikarim;
  }
}

const gunlukEnUzun = 240;

class GunlukNotu {
  const GunlukNotu({required this.id, required this.gun, required this.tur, required this.metin, required this.kaynak, this.ders, this.konu, this.bagli});
  final String id;

  /// YYYY-AA-GG.
  final String gun;
  final GunlukTuru tur;
  final String metin;
  final GunlukKaynagi kaynak;
  final String? ders;
  final String? konu;
  final String? bagli;
}

/// Takvimde görünen bir satır: koçun notu, okulda işlenen ya da ölçülen çalışma.
class GunlukSatiri {
  const GunlukSatiri({required this.ders, required this.baslik, required this.kaynak, this.metin = '', this.notId});
  final String ders;
  final String baslik;
  final String metin;
  final GunlukKaynagi kaynak;

  /// Doluysa koçun notu: öğrenci düzeltebilir ya da silebilir.
  final String? notId;
}

/// Koç bağlamı: son günlerin notları, derse göre kısa. [kimlik]: kısa kimlik.
String gunlukOzeti(List<GunlukNotu> l, {int enCok = 14, String Function(String)? kimlik}) => [
      for (final n in l.take(enCok))
        '- ${n.gun.substring(5)} ${n.ders ?? 'gün'}${n.konu == null ? '' : ' · ${n.konu}'}: ${n.tur.ad.toLowerCase()}, ${n.metin}'
            '${n.kaynak == GunlukKaynagi.cikarim ? ' (tahmin)' : n.kaynak == GunlukKaynagi.olculdu ? ' (ölçüldü)' : ''}',
    ].join('\n');
