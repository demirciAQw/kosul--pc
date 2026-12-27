/// Koçun yanıtının sonundaki `<kayit>` bölümü (saf Dart): satır satır JSON kayıtlar. Telefon bunları
/// çalıştırır; Claude'a ikinci istek gitmez. Bölüm ekranda hiçbir zaman görünmez.
library;

import 'dart:convert';

class KocKayit {
  const KocKayit(this.ad, this.girdi);

  /// Kayıt adı (`cizelge_yaz` gibi); bozuk satırda boş.
  final String ad;
  final Map<String, Object?> girdi;
}

final _bolum = RegExp(r'<kayit>(.*?)(</kayit>|$)', dotAll: true, caseSensitive: false);

/// Akış sırasında daha tamamlanmamış etiket başı ("<kay") ekranda yanıp sönmesin.
final _yarimEtiket = RegExp(r'<(k(a(y(i(t)?)?)?)?|h(a(k(k(i(m(d(a)?)?)?)?)?)?)?|z(a(m(a(n)?)?)?)?)?$', caseSensitive: false);

String kayitsizMetin(String yanit) => yanit.replaceAll(_bolum, '').replaceFirst(_yarimEtiket, '');

/// Yazısı bitmiş, kayıt bölümünü yazıyor mu (ekranda "Kaydediyor…").
bool kayitYaziyor(String akan) {
  final i = akan.toLowerCase().lastIndexOf('<kayit>');
  return i >= 0 && !akan.toLowerCase().contains('</kayit>', i);
}

/// Bölümdeki kayıtlar, sırasıyla. JSON nesneleri süslü parantezle ayrılır: tek satırda, birden çok
/// satırda ya da bir listenin içinde olabilir. Yarım kalan son nesne atılır, bozuk olan boş adla döner.
List<KocKayit> kayitlariAyikla(String yanit) {
  final out = <KocKayit>[];
  for (final m in _bolum.allMatches(yanit)) {
    for (final ham in _nesneler(m.group(1)!)) {
      try {
        final j = (jsonDecode(ham) as Map).cast<String, Object?>();
        out.add(KocKayit('${j.remove('a') ?? ''}', j));
      } on FormatException {
        out.add(const KocKayit('', {}));
      }
    }
  }
  return out;
}

Iterable<String> _nesneler(String s) sync* {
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
      if (--derinlik == 0) yield s.substring(bas, i + 1);
    }
  }
}
