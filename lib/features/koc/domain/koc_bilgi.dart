/// Koçun BİLGİ DEPOSU (saf Dart): dosyalardan ve sohbetten çıkan kısa, tek tek bilgiler.
///
/// Ne işe yarar: koç bir dosyayı bir kez okur, içindekileri buraya "konu · alan = değer" diye
/// yazar ve bir daha okumaz. Depo düz metindir; bu yüzden Claude'un yerine başka bir model
/// (yerel, basit) gelse de aynı depoyu okuyabilir.
///
/// Yanlış bilgiye karşı üç kural:
/// 1. Satırlar GÖZLEMDİR, hüküm değil: "şu gün, şu kaynaktan, şu değer geldi". Üzerine yazılmaz.
/// 2. Güveni model söylemez, [bilgiDerle] kaynaklardan ve günlerden hesaplar.
/// 3. Aynı alana iki farklı değer geldiyse ikisi de kalır ve ÇELİŞKİ olarak görünür.
library;

import '../../../core/text/turkish_text.dart';

/// Bilginin konusu. [eksikAdi] doluysa bu türden hiç bilgi yokken koça "eksik" diye söylenir.
enum BilgiTuru {
  okul('okul', 'Okul ve kurs', eksikAdi: 'okulu ve varsa kursu'),
  ogretmen('ogretmen', 'Öğretmen', eksikAdi: 'öğretmenleri (hangi ders, nasıl işliyor)'),
  ders('ders', 'Ders'),
  sinav('sinav', 'Sınav', eksikAdi: 'okul sınavlarının ve denemelerin tarihleri'),
  duzen('duzen', 'Günlük düzen'),
  calisma('calisma', 'Çalışma biçimi', eksikAdi: 'nasıl ve hangi kaynaklarla çalıştığı'),
  diger('diger', 'Diğer'),

  /// Okunan dosyanın kısa özeti: "bu dosya işlendi" işareti de budur. Koç bunu tür olarak seçemez.
  dosya('dosya', 'Okunan dosya');

  const BilgiTuru(this.anahtar, this.ad, {this.eksikAdi});
  final String anahtar;
  final String ad;
  final String? eksikAdi;

  static BilgiTuru coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return BilgiTuru.diger;
  }

  /// Koçun yazabildiği türler (araç şemasındaki liste).
  static final yazilabilir = [for (final t in values) if (t != dosya) t.anahtar];
}

/// Bilginin nereden geldiği.
enum BilgiKaynagi {
  ogrenciDedi('ogrenci_dedi', 'öğrenci söyledi'),
  dosya('dosya', 'dosyadan'),
  uygulama('uygulama', 'uygulama kaydı'),
  cikarim('cikarim', 'koçun tahmini');

  const BilgiKaynagi(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static BilgiKaynagi? coz(String? a) {
    for (final k in values) {
      if (k.anahtar == a) return k;
    }
    return null;
  }
}

/// Satır silinmez; geçersizse durumu değişir.
enum BilgiDurumu {
  gecerli('gecerli', 'geçerli'),

  /// Bir zamanlar doğruydu, değişti.
  eskidi('eskidi', 'eskidi'),

  /// Hiç doğru değildi (yanlış okundu, yanlış anlaşıldı).
  yanlis('yanlis', 'yanlış');

  const BilgiDurumu(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static BilgiDurumu? coz(String? a) {
    for (final d in values) {
      if (d.anahtar == a) return d;
    }
    return null;
  }
}

const bilgiEnUzunAd = 80;
const bilgiEnUzunDeger = 300;
const bilgiEnUzunOzet = 500;

/// Bu kadar gündür hiç doğrulanmayan bilgi "eski, doğrula" diye görünür.
const bilgiEskimeGunu = 120;

/// Depodaki bir satır.
class BilgiGozlemi {
  const BilgiGozlemi({
    required this.id,
    required this.tur,
    required this.konu,
    required this.alan,
    required this.deger,
    required this.kaynak,
    required this.zaman,
    this.yol,
    this.mesajId,
    this.durum = BilgiDurumu.gecerli,
    this.gecerliSon,
  });

  final String id;
  final BilgiTuru tur;

  /// Neyle ilgili: "Fizik öğretmeni", "Okul".
  final String konu;

  /// Hangi özelliği: "sınav tipi", "etüt kuralı".
  final String alan;
  final String deger;
  final BilgiKaynagi kaynak;
  final DateTime zaman;

  /// Dosyadan geldiyse dosyanın yolu (`koc/…`).
  final String? yol;

  /// Hangi öğrenci mesajının turunda yazıldı. O mesaj koçtan gizlenirse bilgi de gizlenir.
  final String? mesajId;
  final BilgiDurumu durum;

  /// Bu günün sonuna kadar geçerli ("bu dönem", "cuma günkü sınav"). Null: süresiz.
  final DateTime? gecerliSon;

  /// Aynı alanın değerleri bu anahtarla buluşur (büyük harf, Türkçe harf, noktalama fark etmez).
  String get alanAnahtari => bilgiAnahtari(konu, alan);
  String get degerAnahtari => normalizeTr(deger);

  bool yasiyor(DateTime simdi) {
    if (durum != BilgiDurumu.gecerli) return false;
    final son = gecerliSon;
    return son == null || simdi.isBefore(DateTime(son.year, son.month, son.day + 1));
  }
}

String bilgiAnahtari(String konu, String alan) => '${normalizeTr(konu)}|${normalizeTr(alan)}';

/// Bir alanın tek bir değeri: aynı şeyi söyleyen bütün gözlemler birleşmiş hali.
class BilgiDegeri {
  const BilgiDegeri({required this.deger, required this.guven, required this.kaynaklar, required this.ilk, required this.son, required this.adet, required this.idler});
  final String deger;

  /// 1 zayıf, 2 orta, 3 güçlü ([bilgiGuveni]).
  final int guven;
  final Set<BilgiKaynagi> kaynaklar;
  final DateTime ilk;
  final DateTime son;
  final int adet;
  final List<String> idler;

  bool eski(DateTime simdi) => simdi.difference(son).inDays > bilgiEskimeGunu;
}

/// Derlenmiş bir alan. [degerler] birden çoksa kaynaklar çelişiyor demektir; en güvenilir önde.
class BilgiAlani {
  const BilgiAlani({required this.tur, required this.konu, required this.alan, required this.degerler});
  final BilgiTuru tur;
  final String konu;
  final String alan;
  final List<BilgiDegeri> degerler;

  bool get celiski => degerler.length > 1;
  DateTime get son => degerler.map((d) => d.son).reduce((a, b) => a.isAfter(b) ? a : b);
  String get aramaMetni => normalizeTr('${tur.ad} $konu $alan ${degerler.map((d) => d.deger).join(' ')}');
}

/// Güven kuralı. Öğrencinin tek sözü de tek başına güçlü değildir:
/// - 3 güçlü: iki ayrı TÜR kaynak aynı şeyi söylüyor ya da bilgi en az 3 ayrı günde geldi.
/// - 2 orta: dosyada ya da uygulama kaydında var ya da 2 ayrı günde geldi.
/// - 1 zayıf: tek söz ya da yalnız koçun tahmini. Tahmin kanıt sayılmaz, güveni artırmaz.
int bilgiGuveni(Iterable<BilgiGozlemi> gozlemler) {
  final kanit = [for (final g in gozlemler) if (g.kaynak != BilgiKaynagi.cikarim) g];
  final turler = {for (final g in kanit) g.kaynak};
  final gunler = {for (final g in kanit) DateTime(g.zaman.year, g.zaman.month, g.zaman.day)};
  if (turler.length >= 2 || gunler.length >= 3) return 3;
  if (turler.contains(BilgiKaynagi.dosya) || turler.contains(BilgiKaynagi.uygulama) || gunler.length == 2) return 2;
  return 1;
}

/// Gözlemlerden bugünkü bilgiyi çıkarır. Geçersiz işaretlenen, süresi dolan ve dosya özeti olan
/// satırlar girmez. Sıra: konu, alan.
List<BilgiAlani> bilgiDerle(Iterable<BilgiGozlemi> gozlemler, DateTime simdi) {
  final alanlar = <String, List<BilgiGozlemi>>{};
  for (final g in gozlemler) {
    if (g.tur == BilgiTuru.dosya || !g.yasiyor(simdi)) continue;
    alanlar.putIfAbsent(g.alanAnahtari, () => []).add(g);
  }
  final out = <BilgiAlani>[];
  for (final grup in alanlar.values) {
    grup.sort((a, b) => a.zaman.compareTo(b.zaman));
    final degerler = <String, List<BilgiGozlemi>>{};
    for (final g in grup) {
      degerler.putIfAbsent(g.degerAnahtari, () => []).add(g);
    }
    final liste = [
      for (final l in degerler.values)
        BilgiDegeri(
          deger: l.last.deger,
          guven: bilgiGuveni(l),
          kaynaklar: {for (final g in l) g.kaynak},
          ilk: l.first.zaman,
          son: l.last.zaman,
          adet: l.length,
          idler: [for (final g in l) g.id],
        ),
    ]..sort((a, b) => a.guven != b.guven ? b.guven.compareTo(a.guven) : b.son.compareTo(a.son));
    out.add(BilgiAlani(tur: grup.last.tur, konu: grup.last.konu, alan: grup.last.alan, degerler: liste));
  }
  out.sort((a, b) {
    final k = compareTr(a.konu, b.konu);
    return k != 0 ? k : compareTr(a.alan, b.alan);
  });
  return out;
}

/// İşlenmiş dosyalar: yol → özet (en yeni özet geçerli).
Map<String, String> islenenDosyalar(Iterable<BilgiGozlemi> gozlemler) {
  final sirali = [
    for (final g in gozlemler)
      if (g.tur == BilgiTuru.dosya && g.yol != null && g.durum == BilgiDurumu.gecerli) g,
  ]..sort((a, b) => a.zaman.compareTo(b.zaman));
  return {for (final g in sirali) g.yol!: g.deger};
}

/// Aramada Türkçe ekler sorun çıkarmasın diye kelimenin başı yeter: "öğretmenimin" → "ogret".
List<String> _kokler(String metin) => [
      for (final w in normalizeTr(metin).split(' '))
        if (w.length >= 3) w.length > 5 ? w.substring(0, 5) : w,
    ];

int _puan(BilgiAlani a, Set<String> kokler) {
  if (kokler.isEmpty) return 0;
  final kelimeler = a.aramaMetni.split(' ');
  return kokler.where((k) => kelimeler.any((w) => w.startsWith(k))).length;
}

/// [sorgu]ya uyan alanlar, en uygunu önde. Sorgu boşsa hepsi.
List<BilgiAlani> bilgiAra(List<BilgiAlani> alanlar, String sorgu) {
  final kokler = _kokler(sorgu).toSet();
  if (kokler.isEmpty) return alanlar;
  final puanli = [
    for (final a in alanlar)
      if (_puan(a, kokler) case final p when p > 0) (a, p),
  ]..sort((x, y) => x.$2 != y.$2 ? y.$2.compareTo(x.$2) : y.$1.son.compareTo(x.$1.son));
  return [for (final p in puanli) p.$1];
}

/// Her istekte koça giden kadarı: önce mesajla ilgili olanlar, sonra çelişkiler, sonra en yeniler.
/// Depo büyüse de istek büyümez; kalanı koç `bilgi_ara` ile bulur.
List<BilgiAlani> bilgiSec(List<BilgiAlani> alanlar, String mesaj, {int enCok = 40}) {
  if (alanlar.length <= enCok) return alanlar;
  final kokler = _kokler(mesaj).toSet();
  int puan(BilgiAlani a) => _puan(a, kokler) * 2 + (a.celiski ? 1 : 0);
  final sirali = [...alanlar]..sort((a, b) {
      final p = puan(b).compareTo(puan(a));
      return p != 0 ? p : b.son.compareTo(a.son);
    });
  final secilen = sirali.take(enCok).toSet();
  return [for (final a in alanlar) if (secilen.contains(a)) a];
}

const _guvenAdi = {1: 'zayıf', 2: 'orta', 3: 'güçlü'};
String bilgiGuvenAdi(int guven) => _guvenAdi[guven] ?? 'zayıf';

/// "alan = değer (güçlü)"; çelişkide "alan = A (orta) | B (zayıf) ÇELİŞKİ".
String bilgiAlanMetni(BilgiAlani a, DateTime simdi) => '${a.alan} = '
    '${a.degerler.map((d) => '${d.deger} (${bilgiGuvenAdi(d.guven)}${d.kaynaklar.length == 1 && d.kaynaklar.single == BilgiKaynagi.cikarim ? ', tahmin' : ''}${d.eski(simdi) ? ', eski: doğrula' : ''})').join(' | ')}'
    '${a.celiski ? ' ÇELİŞKİ' : ''}';

/// Konu başına tek satır (kimlik yazılmaz: koç konu, alan ve değerle işaret eder).
String bilgiSatirlari(List<BilgiAlani> alanlar, DateTime simdi) {
  final konular = <String, List<BilgiAlani>>{};
  for (final a in alanlar) {
    konular.putIfAbsent(normalizeTr(a.konu), () => []).add(a);
  }
  return [
    for (final l in konular.values) '- ${l.first.konu}: ${l.map((a) => bilgiAlanMetni(a, simdi)).join('; ')}',
  ].join('\n');
}

/// Koçun her istekte gördüğü "Bilgi deposu" bölümü. Boş dönerse bölüm yazılmaz.
///
/// [islenmemis]: okunabilir ama özeti olmayan yeni dosyalar (yol → ad).
String bilgiOzeti({
  required List<BilgiAlani> alanlar,
  required DateTime simdi,
  required String mesaj,
  Map<String, String> dosyalar = const {},
  Map<String, String> islenmemis = const {},
  bool takvimBos = false,
  int enCok = 60,
  int enCokDosya = 8,
}) {
  final secilen = bilgiSec(alanlar, mesaj, enCok: enCok);
  final varOlan = {for (final a in alanlar) a.tur};
  final eksik = [
    if (takvimBos) 'haftalık ders programı',
    for (final t in BilgiTuru.values)
      if (t.eksikAdi != null && !varOlan.contains(t)) t.eksikAdi!,
  ];
  // Harita eklenme sırasını korur: sondakiler en yeni işlenenlerdir.
  final sonDosyalar = dosyalar.entries.toList().reversed.take(enCokDosya);
  return [
    if (secilen.isNotEmpty) bilgiSatirlari(secilen, simdi),
    if (secilen.length < alanlar.length) '(${alanlar.length} alandan ${secilen.length} tanesi; kalanı bilgi_ara ile)',
    if (sonDosyalar.isNotEmpty) ...[
      'İşlenmiş dosyalar (yeniden açma, bilgisi yukarıda ya da takvimde):',
      for (final d in sonDosyalar) '- ${d.key}: ${d.value.length > 160 ? '${d.value.substring(0, 160)}…' : d.value}',
    ],
    if (islenmemis.isNotEmpty) ...[
      islenmemisDosyaMetni(islenmemis),
    ],
    if (eksik.isNotEmpty) 'Henüz bilmediklerin (uygun anda, birer birer öğren): ${eksik.join('; ')}',
  ].join('\n');
}

String islenmemisDosyaMetni(Map<String, String> l) => l.isEmpty
    ? ''
    : ['İŞLENMEMİŞ dosyalar (bilgilerini çıkar, bilgi_yaz ile dosya özetini de yaz):', for (final d in l.entries) '- ${d.key} · ${d.value}'].join('\n');

/// Seyrek bağlama sığmayan ama öğrencinin son mesajıyla ilgili bilgiler; yoksa boş.
String ilgiliBilgiler(List<BilgiAlani> alanlar, String mesaj, DateTime simdi, {int enCok = 60, int ek = 12}) {
  if (alanlar.length <= enCok) return '';
  final gonderilen = bilgiSec(alanlar, '', enCok: enCok).toSet();
  final kokler = _kokler(mesaj).toSet();
  final l = [for (final a in alanlar) if (!gonderilen.contains(a) && _puan(a, kokler) > 0) a]..sort((a, b) => _puan(b, kokler).compareTo(_puan(a, kokler)));
  return l.isEmpty ? '' : bilgiSatirlari(l.take(ek).toList(), simdi);
}
