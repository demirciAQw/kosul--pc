/// Kitap zorluğu ve saat verimi (saf Dart): yalnız oturum kayıtlarından hesaplanır. Az veriyle hüküm
/// verilmez.
library;

import 'konu_durumu.dart' show dersKoku;

/// Oturumun bir kalemi. [dakika]: yalnız oturumda tek kitap varsa o oturumun süresi, yoksa null.
class VerimKaydi {
  const VerimKaydi({required this.oturum, required this.bas, required this.ders, this.kitap, this.konu, this.dakika, required this.dogru, required this.yanlis, required this.bos});
  final String oturum;
  final DateTime bas;
  final String ders;
  final String? kitap;
  final String? konu;
  final int? dakika;
  final int dogru;
  final int yanlis;
  final int bos;
  int get soru => dogru + yanlis + bos;
}

const kitapSoruEsigi = 40;
const kitapOturumEsigi = 2;
const saatOturumEsigi = 5;

/// Hata oranında en az bu fark ya da süre farkı olmadan "daha zor" / "daha verimli" denmez.
const hataFarki = 0.08;
const sureFarki = 1.25;

class VerimOzeti {
  VerimOzeti(this.ad, this.ders);
  final String ad;
  final String ders;
  int soru = 0, hata = 0, _sureliSoru = 0, _dk = 0;
  final oturumlar = <String>{};

  double get hataOrani => soru == 0 ? 0 : hata / soru;

  /// Süresi bilinen oturumlardan soru başına dakika.
  double? get dkSoru => _sureliSoru == 0 ? null : _dk / _sureliSoru;

  String get metin => '$soru soru, %${(hataOrani * 100).round()} yanlış/boş'
      '${dkSoru == null ? '' : ', soru başı ${dkSoru!.toStringAsFixed(1).replaceAll('.', ',')} dk'}';
}

/// Kayıtları [anahtar]a göre toplar. Aynı oturumun süresi bir kez sayılır; soru başına 10 saniyeden kısa
/// ya da 15 dakikadan uzun süre (unutulan sayaç) hesaba katılmaz.
Map<K, VerimOzeti> _topla<K>(Iterable<VerimKaydi> kayitlar, K? Function(VerimKaydi) anahtar, String Function(VerimKaydi) ad) {
  final out = <K, VerimOzeti>{};
  final sureler = <(K, String), (int, int)>{};
  for (final r in kayitlar) {
    final a = anahtar(r);
    if (a == null || r.soru <= 0) continue;
    final o = out.putIfAbsent(a, () => VerimOzeti(ad(r), r.ders));
    o.soru += r.soru;
    o.hata += r.yanlis + r.bos;
    o.oturumlar.add(r.oturum);
    if (r.dakika case final dk?) {
      final (_, n) = sureler[(a, r.oturum)] ?? (dk, 0);
      sureler[(a, r.oturum)] = (dk, n + r.soru);
    }
  }
  for (final e in sureler.entries) {
    final (dk, n) = e.value;
    if (dk * 6 < n || dk > n * 15) continue;
    out[e.key.$1]!
      .._dk += dk
      .._sureliSoru += n;
  }
  return out;
}

/// Kitapların ders ders ölçümü.
List<VerimOzeti> kitapOzetleri(Iterable<VerimKaydi> k) =>
    _topla(k, (r) => r.kitap == null ? null : '${dersKoku(r.ders)}|${r.kitap}', (r) => r.kitap!).values.toList()
      ..sort((a, b) => a.ders != b.ders ? a.ders.compareTo(b.ders) : a.ad.compareTo(b.ad));

bool _yeterli(VerimOzeti o) => o.soru >= kitapSoruEsigi && o.oturumlar.length >= kitapOturumEsigi;

/// Aynı dersin yeterli verisi olan kitapları ikişer ikişer. İkisinde de ortak konularda yeterli soru varsa
/// yalnız onlar karşılaştırılır.
List<String> kitapKiyaslari(List<VerimKaydi> kayitlar) {
  final gruplar = <String, List<VerimKaydi>>{};
  for (final r in kayitlar) {
    if (r.kitap != null) gruplar.putIfAbsent(dersKoku(r.ders), () => []).add(r);
  }
  final out = <String>[];
  for (final l in gruplar.values) {
    final adlar = {for (final r in l) r.kitap!}.toList()..sort();
    for (var i = 0; i < adlar.length; i++) {
      for (var j = i + 1; j < adlar.length; j++) {
        final a = [for (final r in l) if (r.kitap == adlar[i]) r], b = [for (final r in l) if (r.kitap == adlar[j]) r];
        final ortak = {for (final r in a) r.konu}.intersection({for (final r in b) r.konu}).whereType<String>().toSet();
        VerimOzeti? ozet(List<VerimKaydi> x) => kitapOzetleri(x).firstOrNull;
        var oa = ozet([for (final r in a) if (ortak.contains(r.konu)) r]), ob = ozet([for (final r in b) if (ortak.contains(r.konu)) r]);
        final ayniKonu = oa != null && ob != null && _yeterli(oa) && _yeterli(ob);
        if (!ayniKonu) {
          oa = ozet(a);
          ob = ozet(b);
        }
        if (oa == null || ob == null || !_yeterli(oa) || !_yeterli(ob)) continue;
        final fark = oa.hataOrani - ob.hataOrani;
        final sa = oa.dkSoru, sb = ob.dkSoru;
        VerimOzeti? zor;
        if (fark.abs() >= hataFarki) {
          zor = fark > 0 ? oa : ob;
        } else if (sa != null && sb != null && (sa >= sb * sureFarki || sb >= sa * sureFarki)) {
          zor = sa > sb ? oa : ob;
        }
        out.add('${oa.ders}: ${zor == null ? '${oa.ad} ile ${ob.ad} arasında belirgin zorluk farkı yok' : '${zor.ad} sana daha zor geliyor'} '
            '(${oa.ad}: ${oa.metin}; ${ob.ad}: ${ob.metin}; ${ayniKonu ? 'aynı konularda' : 'konular farklı olabilir'})');
      }
    }
  }
  return out;
}

enum SaatDilimi {
  sabah('Sabah (05–12)'),
  ogle('Öğleden sonra (12–17)'),
  aksam('Akşam (17–21)'),
  gece('Gece (21–05)');

  const SaatDilimi(this.ad);
  final String ad;

  static SaatDilimi bul(DateTime t) => t.hour >= 5 && t.hour < 12
      ? sabah
      : t.hour >= 12 && t.hour < 17
          ? ogle
          : t.hour >= 17 && t.hour < 21
              ? aksam
              : gece;
}

Map<SaatDilimi, VerimOzeti> saatOzetleri(Iterable<VerimKaydi> k) => _topla(k, (r) => SaatDilimi.bul(r.bas), (r) => SaatDilimi.bul(r.bas).ad);

/// En verimli saat dilimi. Karşılaştırma aynı dersin içinde yapılır (ders farkı saat farkı sanılmasın);
/// her dilimde en az [saatOturumEsigi] oturum gerekir.
String saatYorumu(List<VerimKaydi> kayitlar) {
  final hepsi = saatOzetleri(kayitlar);
  final yeterli = [for (final d in SaatDilimi.values) if ((hepsi[d]?.oturumlar.length ?? 0) >= saatOturumEsigi) d];
  if (yeterli.length < 2) return 'Saat karşılaştırması için veri yetersiz: en az iki saat diliminde $saatOturumEsigi oturum gerekiyor.';
  final dersler = <String, Map<SaatDilimi, VerimOzeti>>{};
  for (final ders in {for (final r in kayitlar) dersKoku(r.ders)}) {
    dersler[ders] = saatOzetleri(kayitlar.where((r) => dersKoku(r.ders) == ders));
  }
  SaatDilimi? iyi, kotu;
  var enBuyuk = 0.0;
  for (final a in yeterli) {
    for (final b in yeterli) {
      var toplam = 0.0, agirlik = 0;
      for (final m in dersler.values) {
        final x = m[a], y = m[b];
        if (x == null || y == null) continue;
        final w = x.soru < y.soru ? x.soru : y.soru;
        toplam += (y.hataOrani - x.hataOrani) * w;
        agirlik += w;
      }
      if (agirlik < kitapSoruEsigi) continue;
      final fark = toplam / agirlik;
      if (fark > enBuyuk) {
        enBuyuk = fark;
        iyi = a;
        kotu = b;
      }
    }
  }
  if (iyi == null || enBuyuk < hataFarki) return 'Saat dilimleri arasında belirgin bir doğruluk farkı görünmüyor.';
  return 'En verimli saatin ${iyi.ad}: aynı derslerde ${kotu!.ad} dilimine göre yanlış/boş oranın yaklaşık ${(enBuyuk * 100).round()} puan düşük.';
}
