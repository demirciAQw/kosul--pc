/// Koçun yanıtının sonundaki `<kayit>` bölümü (saf Dart): satır satır JSON kayıtlar. Telefon bunları
/// çalıştırır; Claude'a ikinci istek gitmez. Bölüm ekranda hiçbir zaman görünmez.
///
/// Yalnız yanıtın SONUNDAKİ bölüm çalışır: koçun bir dosyadan aktardığı metnin içinde geçen bölüm
/// kayıt değildir. Çalışmayan hiçbir satır sessizce kaybolmaz; koç nedenini görür.
library;

import 'dart:convert';

import 'koc_bilgi.dart';
import 'koc_gunluk.dart';

class KocKayit {
  const KocKayit(this.ad, this.girdi, {this.sorun});

  /// Kayıt adı (`cizelge_yaz` gibi).
  final String ad;
  final Map<String, Object?> girdi;

  /// Doluysa kayıt çalıştırılmaz; neden koça söylenir.
  final String? sorun;
}

const _ac = '<kayit>', _kapa = '</kayit>';
final _bolum = RegExp(r'<kayit>(.*?)(</kayit>|$)', dotAll: true, caseSensitive: false);

/// Akış sırasında daha tamamlanmamış etiket başı ("<kay") ekranda yanıp sönmesin.
final _yarimEtiket = RegExp(r'<(k(a(y(i(t)?)?)?)?|h(a(k(k(i(m(d(a)?)?)?)?)?)?)?|z(a(m(a(n)?)?)?)?)?$', caseSensitive: false);

/// Yazılamayan kayıtlar için koça aynı turda dönen not (bir kez).
String kayitSorunuMetni(List<String> sorunlar) => 'Son yanıtındaki şu kayıtlar olmadı ya da beklediğin gibi olmadı, öbürleri yazıldı:\n${sorunlar.join('\n')}\n'
    'Düzeltebildiğini yalnız <kayit> bölümüyle yeniden yaz. Öğrenciye söylediğin bir şey artık doğru değilse tek kısa cümleyle düzelt; değilse yazı yazma.';

/// Sessiz bir kaydın (öğrenciye söylenmeyen) yanlış seçeneğini en yakın genel seçeneğe çevirir: bu
/// yüzden ne kayıt kaybolur ne de düzeltme için yeni istek gider.
Map<String, Object?> sessizToparla(String ad, Map<String, Object?> girdi) {
  Map<String, Object?> sec(Map<String, Object?> g, String alan, Set<String> olan, String yoksa) =>
      g[alan] == null || olan.contains(g[alan]) ? g : {...g, alan: yoksa};
  switch (ad) {
    case 'gunluk_yaz':
      return sec(sec(girdi, 'tur', {for (final t in GunlukTuru.values) t.anahtar}, GunlukTuru.not.anahtar), 'kaynak', {for (final k in GunlukKaynagi.values) k.anahtar}, GunlukKaynagi.cikarim.anahtar);
    case 'bilgi_yaz' when girdi['bilgiler'] is List:
      return {
        ...girdi,
        'bilgiler': [
          for (final b in girdi['bilgiler']! as List)
            if (b is Map) sec(sec(b.cast<String, Object?>(), 'tur', BilgiTuru.yazilabilir.toSet(), 'diger'), 'kaynak', {for (final k in BilgiKaynagi.values) k.anahtar}, BilgiKaynagi.cikarim.anahtar) else b,
        ],
      };
  }
  return girdi;
}

String kayitsizMetin(String yanit) => yanit.replaceAll(_bolum, '').replaceFirst(_yarimEtiket, '');

/// Yazısı bitmiş, kayıt bölümünü yazıyor mu (ekranda "Kaydediyor…").
bool kayitYaziyor(String akan) {
  final i = akan.lastIndexOf(_ac);
  return i >= 0 && !akan.contains(_kapa, i);
}

/// Yanıtın sonundaki bölümlerin içleri (arada yalnız boşluk ve `<hakkimda>` önerileri olabilir).
({List<String> bolumler, bool yarim}) _sondakiler(String y) {
  final out = <String>[];
  var son = y.length;
  var yarim = false;
  final a = y.lastIndexOf(_ac);
  if (a >= 0 && !y.contains(_kapa, a)) {
    out.add(y.substring(a + _ac.length));
    son = a;
    yarim = true;
  }
  while (true) {
    final e = y.substring(0, son).trimRight().length;
    final bas = y.substring(0, e);
    if (bas.endsWith(_kapa)) {
      final i = bas.lastIndexOf(_ac);
      if (i < 0) break;
      out.insert(0, bas.substring(i + _ac.length, e - _kapa.length));
      son = i;
    } else if (bas.endsWith('</hakkimda>')) {
      final i = bas.lastIndexOf('<hakkimda');
      if (i < 0) break;
      son = i;
    } else {
      break;
    }
  }
  return (bolumler: out, yarim: yarim);
}

/// Yanıttaki kayıtlar, sırasıyla. JSON nesneleri tek satırda, birden çok satırda ya da bir listenin
/// içinde olabilir. Bozuk ya da yarım kalan satır yalnız kendini bozar, [KocKayit.sorun] ile döner.
List<KocKayit> kayitlariAyikla(String yanit) {
  final s = _sondakiler(yanit);
  return [
    if (_bolum.allMatches(yanit).length > s.bolumler.length) const KocKayit('', {}, sorun: 'yanıtın ortasındaki <kayit> çalıştırılmadı; bölüm en sonda olmalı'),
    for (final b in s.bolumler) ..._coz(b),
  ];
}

final _kayitBasi = RegExp(r'^\s*[\[,]?\s*\{\s*"a"\s*:');

List<KocKayit> _coz(String bolum) {
  final out = <KocKayit>[];
  final tampon = StringBuffer();
  void bitir() {
    final s = tampon.toString();
    tampon.clear();
    final (nesneler, tam) = _nesneler(s);
    for (final ham in nesneler) {
      try {
        final j = (jsonDecode(ham) as Map).cast<String, Object?>();
        out.add(KocKayit('${j.remove('a') ?? ''}', j));
      } on FormatException {
        out.add(const KocKayit('', {}, sorun: 'geçersiz JSON'));
      }
    }
    if (!tam) out.add(const KocKayit('', {}, sorun: 'yarım ya da bozuk satır'));
  }

  for (final satir in bolum.split('\n')) {
    if (_kayitBasi.hasMatch(satir)) bitir();
    tampon.writeln(satir);
  }
  bitir();
  return out;
}

/// Süslü parantezle ayrılan nesneler ve sonunda açık nesne kalıp kalmadığı.
(List<String>, bool) _nesneler(String s) {
  final out = <String>[];
  var derinlik = 0, bas = 0;
  var tirnak = false;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (tirnak) {
      if (c == r'\') {
        i++;
      } else if (c == '"') {
        tirnak = false;
      }
      continue;
    }
    if (c == '"') {
      tirnak = derinlik > 0;
    } else if (c == '{') {
      if (derinlik++ == 0) bas = i;
    } else if (c == '}' && derinlik > 0) {
      if (--derinlik == 0) out.add(s.substring(bas, i + 1));
    }
  }
  return (out, derinlik == 0);
}
