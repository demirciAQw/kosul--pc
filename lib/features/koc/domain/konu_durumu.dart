/// Konu durumu (saf Dart): "işlendi ama hâlâ yanlış", "işlendi, hiç çalışılmadı", "hiç soru yok".
/// Yalnız kayıtlardan hesaplanır (okulda işlenenler, oturumlar, yanlış defteri, denemeler, kitap
/// testleri, koçun notları); Claude çağrısı yoktur. Nedeni bilinmeyen durum TAHMİNDİR ve öyle yazılır.
library;

import '../../../core/text/turkish_text.dart';

enum KonuOlayTuru {
  islendi, // okulda işlendi
  calisti, // oturum ya da "yaptı" notu
  zorlandi, // koçun notu
  duzeldi, // koçun notu
  yanlis,
  bos,
  dogru,
}

class KonuOlayi {
  const KonuOlayi({required this.ders, required this.konu, required this.tur, required this.zaman, this.adet = 1, this.deneme = false});
  final String ders;
  final String konu;
  final KonuOlayTuru tur;
  final DateTime zaman;
  final int adet;
  final bool deneme;
}

/// Kitaplardaki bir konunun testleri.
class KonuTestleri {
  const KonuTestleri({required this.ders, required this.konu, required this.kitap, this.toplam = 0, this.cozulen = 0, this.yanlis = 0, this.dogru = 0, this.siradaki, this.sayfa});
  final String ders;
  final String konu;
  final String kitap;
  final int toplam;
  final int cozulen;
  final int yanlis;
  final int dogru;

  /// Çözülmemiş ilk testin adı ve sayfası.
  final String? siradaki;
  final int? sayfa;
}

enum KonuHali {
  hataSuruyor('İşlendi, hâlâ yanlış var'),
  yanlisBirikti('Yanlışlar birikiyor'),
  calisilmadi('İşlendi, sonra çalışılmadı'),
  soruYok('Hiç soru görünmüyor'),
  toparladi('Toparladı'),
  yolunda('Yolunda');

  const KonuHali(this.ad);
  final String ad;
}

class KonuDurumu {
  const KonuDurumu({required this.ders, required this.konu, required this.hal, required this.gerekce, this.sonIslendi, this.yanlis = 0, this.dogru = 0, this.testler = const []});
  final String ders;
  final String konu;
  final KonuHali hal;

  /// Dayandığı sayılar, kısa cümleyle.
  final String gerekce;
  final DateTime? sonIslendi;
  final int yanlis;
  final int dogru;
  final List<KonuTestleri> testler;

  /// Çözülebilecek ilk kitap testi.
  KonuTestleri? get siradakiTest => testler.where((t) => t.siradaki != null).firstOrNull;
}

/// "AYT Fizik" ve "Fizik" aynı derstir.
String dersKoku(String ders) => normalizeTr(ders).replaceFirst(RegExp(r'^(tyt|ayt|ydt)\s+'), '');

const _bosSozcuk = {'ve', 'ile', 'konusu', 'konu', 'giris', 'test', 'testi', 'testleri', 'soru', 'sorulari', 'unite', 'genel', 'tekrar', 'calisma', 'bankasi', 'temel', 'kavramlar', 'kavrama'};

Set<String> _kokler(String s) => {
      for (final w in normalizeTr(s).split(' '))
        if (w.length >= 3 && !_bosSozcuk.contains(w) && !RegExp(r'^\d+$').hasMatch(w)) w.length > 5 ? w.substring(0, 5) : w,
    };

/// İki konu adı aynı konuyu mu anlatıyor: kısa olanın bütün kökleri uzununda geçer
/// ("Türev" ile "Türevde teğet denklemi"). Kökü kalmayan ad hiçbir şeyle eşleşmez.
bool konuEslesir(String a, String b) => _eslesir(_kokler(a), _kokler(b));

bool _eslesir(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return false;
  final (k, u) = a.length <= b.length ? (a, b) : (b, a);
  return k.every(u.contains);
}

class _Grup {
  _Grup(this.ders, this.konu) : kok = _kokler(konu);
  final String ders;
  final String konu;
  final Set<String> kok;
  final olaylar = <KonuOlayi>[];
  final testler = <KonuTestleri>[];
}

String _gunAy(DateTime t) => '${t.day}.${t.month}';

/// Konuların durumu, ilgilenilmesi gerekenler önce.
List<KonuDurumu> konuDurumlari(List<KonuOlayi> olaylar, List<KonuTestleri> testler, DateTime simdi) {
  final gruplar = <String, List<_Grup>>{};
  // En genel ad (en az kök) grubu kurar: "Türev", sonra "Türevde teğet denklemi" ona girer.
  final sirali = [for (final o in olaylar) if (o.konu.trim().isNotEmpty) o]
    ..sort((a, b) => _kokler(a.konu).length.compareTo(_kokler(b.konu).length));
  for (final o in sirali) {
    final kok = _kokler(o.konu);
    if (kok.isEmpty) continue;
    final l = gruplar.putIfAbsent(dersKoku(o.ders), () => []);
    final g = l.where((g) => _eslesir(g.kok, kok)).firstOrNull ?? (l..add(_Grup(o.ders, o.konu.trim()))).last;
    g.olaylar.add(o);
  }
  for (final t in testler) {
    final kok = _kokler(t.konu);
    if (kok.isEmpty) continue;
    final l = gruplar.putIfAbsent(dersKoku(t.ders), () => []);
    final g = l.where((g) => _eslesir(g.kok, kok)).firstOrNull ?? (l..add(_Grup(t.ders, t.konu.trim()))).last;
    g.testler.add(t);
  }

  final out = <KonuDurumu>[];
  for (final g in [for (final l in gruplar.values) ...l]) {
    int say(bool Function(KonuOlayi) k) => g.olaylar.where(k).fold(0, (a, o) => a + o.adet);
    DateTime? sonu(bool Function(KonuOlayi) k) => g.olaylar.where(k).fold<DateTime?>(null, (a, o) => a == null || o.zaman.isAfter(a) ? o.zaman : a);
    bool hata(KonuOlayi o) => o.tur == KonuOlayTuru.yanlis || o.tur == KonuOlayTuru.bos;
    final islendi = sonu((o) => o.tur == KonuOlayTuru.islendi);
    final ilkIslendi = g.olaylar.where((o) => o.tur == KonuOlayTuru.islendi).fold<DateTime?>(null, (a, o) => a == null || o.zaman.isBefore(a) ? o.zaman : a);
    final testYanlis = g.testler.fold(0, (a, t) => a + t.yanlis), testDogru = g.testler.fold(0, (a, t) => a + t.dogru);
    final cozulen = g.testler.fold(0, (a, t) => a + t.cozulen), testToplam = g.testler.fold(0, (a, t) => a + t.toplam);
    final yanlis = say(hata) + testYanlis, dogru = say((o) => o.tur == KonuOlayTuru.dogru) + testDogru;
    final sonHata = sonu(hata);
    final zorlandi = sonu((o) => o.tur == KonuOlayTuru.zorlandi), duzeldi = sonu((o) => o.tur == KonuOlayTuru.duzeldi);
    final calisti = sonu((o) => o.tur == KonuOlayTuru.calisti || o.tur == KonuOlayTuru.dogru || hata(o));
    final sonraHata = ilkIslendi == null ? 0 : say((o) => hata(o) && !o.zaman.isBefore(ilkIslendi));
    final deneme = say((o) => hata(o) && o.deneme);
    KonuDurumu d(KonuHali h, String gerekce) => KonuDurumu(ders: g.ders, konu: g.konu, hal: h, gerekce: gerekce, sonIslendi: islendi, yanlis: yanlis, dogru: dogru, testler: g.testler);
    final denemeEki = deneme == 0 ? '' : ', $deneme tanesi denemede';

    if (duzeldi != null && (sonHata == null || duzeldi.isAfter(sonHata))) {
      out.add(d(KonuHali.toparladi, '${_gunAy(duzeldi)} notu: düzeldi, sonra yanlış yok'));
    } else if (ilkIslendi != null && (sonraHata >= 2 || (sonraHata >= 1 && zorlandi != null))) {
      out.add(d(KonuHali.hataSuruyor, '${_gunAy(ilkIslendi)} işlendi, sonra $sonraHata yanlış ya da boş$denemeEki (son ${_gunAy(sonHata!)})'));
    } else if (sonHata != null && yanlis >= 3 && yanlis >= dogru) {
      out.add(d(KonuHali.yanlisBirikti, '$yanlis yanlış ya da boş, $dogru doğru$denemeEki (son ${_gunAy(sonHata)})${islendi == null ? '; okulda işlendiği kayıtlı değil' : ''}'));
    } else if (islendi != null && simdi.difference(islendi).inDays >= 3 && cozulen == 0 && (calisti == null || calisti.isBefore(DateTime(ilkIslendi!.year, ilkIslendi.month, ilkIslendi.day)))) {
      out.add(d(KonuHali.calisilmadi, '${_gunAy(islendi)} işlendi, o günden beri oturum, soru ya da test kaydı yok'));
    } else if (g.olaylar.isEmpty && testToplam > 0 && cozulen == 0) {
      out.add(d(KonuHali.soruYok, 'kitapta $testToplam test var, hiçbiri çözülmedi; işlendiği de kayıtlı değil. TAHMİN: ya daha görmedi ya da hiç bakmadı'));
    } else if (islendi != null && yanlis == 0 && dogru == 0 && cozulen == 0) {
      out.add(d(KonuHali.soruYok, '${_gunAy(islendi)} işlendi, hiç soru kaydı yok. TAHMİN: çözmüyor ya da çözüp yazmıyor'));
    } else if (yanlis == 0 && (dogru > 0 || cozulen >= 2)) {
      out.add(d(KonuHali.yolunda, '${cozulen > 0 ? '$cozulen test, ' : ''}$dogru doğru, yanlış yok'));
    } else if (g.olaylar.isNotEmpty) {
      out.add(d(KonuHali.yolunda, '$yanlis yanlış ya da boş, $dogru doğru'));
    }
  }
  int puan(KonuDurumu k) => switch (k.hal) {
        KonuHali.hataSuruyor => 0,
        KonuHali.yanlisBirikti => 1,
        KonuHali.calisilmadi => 2,
        KonuHali.soruYok => k.sonIslendi != null ? 3 : 4,
        KonuHali.toparladi => 5,
        KonuHali.yolunda => 6,
      };
  return out
    ..sort((a, b) {
      final p = puan(a).compareTo(puan(b));
      return p != 0 ? p : b.yanlis != a.yanlis ? b.yanlis.compareTo(a.yanlis) : a.konu.compareTo(b.konu);
    });
}

String konuSatiri(KonuDurumu k) {
  final t = k.siradakiTest;
  return '- ${k.ders} · ${k.konu}: ${k.hal.ad} (${k.gerekce})'
      '${t == null || k.hal == KonuHali.toparladi || k.hal == KonuHali.yolunda ? '' : '. Kitapta çözülmemiş test: ${t.kitap}, ${t.siradaki}${t.sayfa == null ? '' : ', s. ${t.sayfa}'}'}';
}

/// Koç bağlamı: yalnız ilgilenilecek konular (en çok [enCok]). Hiç yoksa boş.
String konuDurumOzeti(List<KonuDurumu> l, {int enCok = 6}) {
  final onemli = [for (final k in l) if (k.hal.index <= KonuHali.calisilmadi.index || (k.hal == KonuHali.soruYok && k.sonIslendi != null)) k];
  final hic = [for (final k in l) if (k.hal == KonuHali.soruYok && k.sonIslendi == null) k];
  return [
    for (final k in onemli.take(enCok)) konuSatiri(k),
    if (onemli.length > enCok) '(${onemli.length - enCok} konu daha; konu_durumu ile)',
    if (hic.isNotEmpty) 'Kitapta olup hiç dokunulmamış konu: ${hic.length} (${hic.take(3).map((k) => k.konu).join(', ')}${hic.length > 3 ? '…' : ''})',
  ].join('\n');
}
