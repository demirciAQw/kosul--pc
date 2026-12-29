/// Günlük çizelgenin kayıtları (saf Dart): saatli bloklar, okulda işlenen konular ve koçun gizli takip
/// soruları. Hepsinin tek yerde görünen hâli `gun_cizelgesi.dart`tadır.
///
/// İlke: TEK KAYNAĞA GÜVENİLMEZ. Her blok kaynağını ve güvenini taşır; çelişen iki blok
/// silinmez, koç ikisini de "çelişki" diye görür. Boşluklar "bilinmiyor" olarak görünür ki koç
/// uydurmasın, sorsun.
library;

import '../../takvim/domain/takvim.dart';

enum CizelgeTuru {
  uyku('uyku', 'Uyku'),
  ders('ders', 'Okul dersi'),
  etut('etut', 'Etüt'),
  calisma('calisma', 'Çalışma'),
  serbest('serbest', 'Serbest'),
  yemek('yemek', 'Yemek'),
  yol('yol', 'Yol'),
  telefon('telefon', 'Telefon'),
  diger('diger', 'Diğer');

  const CizelgeTuru(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static CizelgeTuru coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return CizelgeTuru.diger;
  }
}

/// Bloğun nereden geldiği. Öğrencinin sözü tek başına "kesin" değildir.
enum CizelgeKaynagi {
  ogrenciDedi('ogrenci_dedi', 'öğrenci söyledi', 'sen söyledin'),

  /// Öğrenci çizelgeye kendi eliyle yazdı ya da düzeltti.
  elle('elle', 'öğrenci yazdı', 'sen yazdın'),
  oturum('oturum', 'uygulamadaki oturum', 'uygulama ölçtü'),
  takvim('takvim', 'takvim planı', 'takvimden'),
  ekran('ekran', 'ekran süresi', 'telefon ölçtü'),
  cikarim('cikarim', 'koçun çıkarımı', 'koçun tahmini');

  const CizelgeKaynagi(this.anahtar, this.ad, this.ekranda);
  final String anahtar;

  /// Koça giden ad.
  final String ad;

  /// Öğrencinin gördüğü ad.
  final String ekranda;

  static CizelgeKaynagi coz(String? a) {
    for (final k in values) {
      if (k.anahtar == a) return k;
    }
    return CizelgeKaynagi.cikarim;
  }
}

class CizelgeKaydi {
  const CizelgeKaydi({
    required this.id,
    required this.baslangic,
    required this.tur,
    required this.kaynak,
    this.bitis,
    this.aciklama = '',
    this.ders,
    this.guven = 2,
  });

  final String id;
  final DateTime baslangic;
  final DateTime? bitis;
  final CizelgeTuru tur;
  final String aciklama;
  final String? ders;
  final CizelgeKaynagi kaynak;

  /// 1 zayıf, 2 orta, 3 güçlü.
  final int guven;

  DateTime get sonu => bitis ?? baslangic;
}

String _iki(int n) => n.toString().padLeft(2, '0');
String _saat(DateTime t) => '${_iki(t.hour)}:${_iki(t.minute)}';
String _gunSaat(DateTime t, DateTime simdi) {
  final ayniGun = t.year == simdi.year && t.month == simdi.month && t.day == simdi.day;
  return ayniGun ? _saat(t) : '${gunKisaAdlari[t.weekday - 1]} ${_saat(t)}';
}

class OkulKaydi {
  const OkulKaydi({required this.id, required this.tarih, required this.ders, required this.konu, this.notAldi, this.notId, this.dyk = false, this.basDk, this.bitDk});
  final String id;
  final DateTime tarih;
  final String ders;
  final String konu;
  final bool? notAldi;
  final String? notId;

  /// DYK ya da kurs dersi.
  final bool dyk;

  /// Dersin saati (gece yarısından dakika); bilinmiyorsa null.
  final int? basDk;
  final int? bitDk;

  /// Koça gizli ders notunun varlığı da söylenmez.
  OkulKaydi notsuz() => OkulKaydi(id: id, tarih: tarih, ders: ders, konu: konu, dyk: dyk, basDk: basDk, bitDk: bitDk);
}

class KocTakip {
  const KocTakip({required this.id, required this.soru, required this.sorulacak, this.neden = '', this.sayac = 0});
  final String id;
  final String soru;
  final String neden;
  final DateTime sorulacak;
  final int sayac;

  bool zamaniGeldi(DateTime simdi) => !sorulacak.isAfter(simdi);
}

/// Açık takipler; zamanı gelenler önce, "ŞİMDİ SOR" diye.
String takipOzeti(List<KocTakip> takipler, DateTime simdi) {
  if (takipler.isEmpty) return '';
  final sirali = [...takipler]..sort((a, b) => a.sorulacak.compareTo(b.sorulacak));
  return [
    for (final t in sirali)
      '- [${t.id}] ${t.zamaniGeldi(simdi) ? 'ŞİMDİ SOR' : '${_gunSaat(t.sorulacak, simdi)} sonra'}: ${t.soru}'
          '${t.neden.isEmpty ? '' : ' (neden: ${t.neden})'}${t.sayac == 0 ? '' : ' · ${t.sayac} kez soruldu'}',
  ].join('\n');
}
