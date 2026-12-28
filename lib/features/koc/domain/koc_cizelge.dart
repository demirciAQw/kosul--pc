/// Koçun gizli çalışma notları (saf Dart): 24 saat çizelgesi, okulda işlenen konular ve takip
/// soruları. Öğrenci bunları ekranda görmez; koç konuşmalardan doldurur ve her istekte özetini okur.
///
/// İlke: TEK KAYNAĞA GÜVENİLMEZ. Her blok kaynağını ve güvenini taşır; çelişen iki blok
/// silinmez, özet ikisini de gösterir ve "çelişki" diye işaretler. Boşluklar "bilinmiyor"
/// olarak görünür ki koç uydurmasın, sorsun.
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
  ogrenciDedi('ogrenci_dedi', 'öğrenci söyledi'),
  oturum('oturum', 'uygulamadaki oturum'),
  takvim('takvim', 'takvim planı'),
  ekran('ekran', 'ekran süresi'),
  cikarim('cikarim', 'koçun çıkarımı');

  const CizelgeKaynagi(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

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
  bool kesisir(CizelgeKaydi o) => baslangic.isBefore(o.sonu) && o.baslangic.isBefore(sonu);
}

String _iki(int n) => n.toString().padLeft(2, '0');
String _saat(DateTime t) => '${_iki(t.hour)}:${_iki(t.minute)}';
String _gunSaat(DateTime t, DateTime simdi) {
  final ayniGun = t.year == simdi.year && t.month == simdi.month && t.day == simdi.day;
  return ayniGun ? _saat(t) : '${gunKisaAdlari[t.weekday - 1]} ${_saat(t)}';
}

const _guvenAdi = {1: 'zayıf', 2: 'orta', 3: 'güçlü'};

/// Uyumayla oturum gibi aynı anda olamayacak iki blok. Telefon her şeyle çakışabilir
/// (derste telefon kullanmak çelişki değil, bilgidir); diğerleri birbirini dışlar.
bool _celisir(CizelgeKaydi a, CizelgeKaydi b) =>
    a.tur != b.tur && a.tur != CizelgeTuru.telefon && b.tur != CizelgeTuru.telefon && a.kesisir(b);

/// Son 24 saatin çizelgesi: bloklar, çelişkiler ve 45 dakikadan uzun bilinmeyen aralıklar.
String cizelgeOzeti(List<CizelgeKaydi> kayitlar, DateTime simdi) {
  final bas = simdi.subtract(const Duration(hours: 24));
  final son = [
    for (final k in kayitlar)
      if (k.sonu.isAfter(bas) && !k.baslangic.isAfter(simdi)) k,
  ]..sort((a, b) => a.baslangic.compareTo(b.baslangic));
  if (son.isEmpty) {
    return 'Son 24 saat için hiç kayıt yok. Öğrenciye uyku, okul ve etütü sorarak doldur.';
  }
  final satirlar = <String>[];
  for (final k in son) {
    final cel = [for (final o in son) if (!identical(o, k) && _celisir(k, o)) o];
    satirlar.add('- ${k.id.contains(':') ? '' : '[${k.id}] '}${_gunSaat(k.baslangic, simdi)}–${k.bitis == null ? '?' : _gunSaat(k.bitis!, simdi)} '
        '${k.tur.ad}${k.ders == null ? '' : ' (${k.ders})'}${k.aciklama.isEmpty ? '' : ': ${k.aciklama}'} '
        '· ${k.kaynak.ad}, güven ${_guvenAdi[k.guven] ?? 'orta'}'
        '${cel.isEmpty ? '' : ' · ÇELİŞKİ: ${cel.map((o) => o.id).join(', ')}'}');
  }
  // Bilinmeyen aralıklar: kayıtların kapsamadığı 45 dakikadan uzun boşluklar. Telefon kullanımı
  // "ne yapıyordu" sorusunu cevaplamaz (etütte de olabilir), boşluğu kapatmaz.
  final bosluklar = <String>[];
  var imlec = bas;
  for (final k in son) {
    if (k.tur == CizelgeTuru.telefon) continue;
    if (k.baslangic.difference(imlec).inMinutes > 45) {
      bosluklar.add('${_gunSaat(imlec, simdi)}–${_gunSaat(k.baslangic, simdi)}');
    }
    if (k.sonu.isAfter(imlec)) imlec = k.sonu;
  }
  if (simdi.difference(imlec).inMinutes > 45) bosluklar.add('${_gunSaat(imlec, simdi)}–şimdi');
  return [
    ...satirlar,
    if (bosluklar.isNotEmpty) 'Bilinmeyen aralıklar (uydurma, uygun anda sor): ${bosluklar.join(', ')}',
  ].join('\n');
}

class OkulKaydi {
  const OkulKaydi({required this.id, required this.tarih, required this.ders, required this.konu, this.notAldi, this.notId, this.dyk = false});
  final String id;
  final DateTime tarih;
  final String ders;
  final String konu;
  final bool? notAldi;
  final String? notId;

  /// DYK ya da kurs dersi.
  final bool dyk;
}

/// Son [gun] günde okulda işlenenler, derse göre. Öğrencinin bitirmesi gereken konular buradan
/// çıkar: işlenen ama ilgili çalışma (oturum, soru) görünmeyen konu.
String okulOzeti(List<OkulKaydi> kayitlar, DateTime simdi, {int gun = 21}) {
  final sinir = DateTime(simdi.year, simdi.month, simdi.day - gun);
  final son = [for (final k in kayitlar) if (!k.tarih.isBefore(sinir)) k]..sort((a, b) => a.tarih.compareTo(b.tarih));
  if (son.isEmpty) return 'Kayıt yok.';
  final dersler = <String, List<OkulKaydi>>{};
  for (final k in son) {
    dersler.putIfAbsent(k.ders, () => []).add(k);
  }
  return [
    for (final e in dersler.entries)
      '- ${e.key}: ${e.value.map((k) => '${_iki(k.tarih.day)}.${_iki(k.tarih.month)}${k.dyk ? ' DYK' : ''} ${k.konu}'
          '${k.notAldi == null ? '' : k.notAldi! ? (k.notId == null ? ' (not aldı, fotoğraf yok)' : ' (not kayıtlı)') : ' (not almadı)'}'
          ' [${k.id}]').join('; ')}',
  ].join('\n');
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
