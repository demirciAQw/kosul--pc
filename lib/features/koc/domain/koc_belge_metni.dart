/// Belge biçimlerini düz metne çeviren saf Dart yardımcılar: XML gezgini, HTML ve RTF temizliği,
/// karakter kodlaması, Excel tarihleri. Paket eklenmez (uygulama küçük kalsın).
library;

import 'dart:convert';
import 'dart:typed_data';

const _adliVarliklar = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'ccedil': 'ç', 'Ccedil': 'Ç', 'ouml': 'ö', 'Ouml': 'Ö', //
  'uuml': 'ü', 'Uuml': 'Ü', 'hellip': '…', 'ndash': '–', 'mdash': '—', 'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“',
  'deg': '°', 'times': '×', 'divide': '÷', 'middot': '·', 'bull': '•', 'acirc': 'â', 'icirc': 'î', 'ucirc': 'û', 'plusmn': '±',
  'le': '≤', 'ge': '≥', 'ne': '≠', 'radic': '√', 'pi': 'π', 'sup2': '²', 'sup3': '³', 'frac12': '½', 'shy': '',
};
final _varlik = RegExp(r'&(#x?[0-9A-Fa-f]{1,7}|[A-Za-z][A-Za-z0-9]{1,9});');

String varlikCoz(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(_varlik, (m) {
        final g = m[1]!;
        if (!g.startsWith('#')) return _adliVarliklar[g] ?? m[0]!;
        final hex = g.length > 1 && (g[1] == 'x' || g[1] == 'X');
        final n = int.tryParse(g.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
        if (n == null || n > 0x10FFFF || (n >= 0xD800 && n < 0xE000) || (n < 32 && n != 9 && n != 10 && n != 13)) return '';
        return String.fromCharCode(n);
      });

final _ozellik = RegExp(r'''([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');

/// Bir XML açılış etiketi. Adlar ön eksizdir (`w:t` → `t`).
class XmlEtiketi {
  XmlEtiketi(this.ad, this._ham, {required this.kapali});
  final String ad;
  final String _ham;

  /// `<x/>`
  final bool kapali;

  /// Özelliğin değeri; ad ön eksiz ya da ön ekli verilebilir (`r:id`).
  String? operator [](String ad) {
    for (final m in _ozellik.allMatches(_ham)) {
      final n = m[1]!;
      if (n == ad || (!ad.contains(':') && n.endsWith(':$ad'))) return varlikCoz(m[2] ?? m[3] ?? '');
    }
    return null;
  }
}

/// XML'i baştan sona gezer. Doğrulama yapmaz; bozuk parçada kalanı metin saymaz.
/// Dönen false ise gezme durur.
void xmlGez(String x, {bool Function(XmlEtiketi e)? acilis, bool Function(String ad)? kapanis, void Function(String metin)? metin}) {
  String yerelAd(String s) {
    final i = s.indexOf(':');
    return i < 0 ? s : s.substring(i + 1);
  }

  var i = 0;
  while (i < x.length) {
    final lt = x.indexOf('<', i);
    if (lt < 0) return;
    if (lt > i) metin?.call(varlikCoz(x.substring(i, lt)));
    if (x.startsWith('<!--', lt)) {
      final s = x.indexOf('-->', lt);
      if (s < 0) return;
      i = s + 3;
      continue;
    }
    if (x.startsWith('<![CDATA[', lt)) {
      final s = x.indexOf(']]>', lt);
      if (s < 0) return;
      metin?.call(x.substring(lt + 9, s));
      i = s + 3;
      continue;
    }
    final gt = x.indexOf('>', lt);
    if (gt < 0) return;
    i = gt + 1;
    final c = lt + 1 < x.length ? x[lt + 1] : '';
    if (c == '?' || c == '!') continue;
    if (c == '/') {
      if (kapanis != null && !kapanis(yerelAd(x.substring(lt + 2, gt).trim()))) return;
      continue;
    }
    final kapali = x[gt - 1] == '/';
    final ic = x.substring(lt + 1, kapali ? gt - 1 : gt);
    final bosluk = ic.indexOf(RegExp(r'\s'));
    final ad = yerelAd(bosluk < 0 ? ic : ic.substring(0, bosluk));
    if (acilis != null && !acilis(XmlEtiketi(ad, bosluk < 0 ? '' : ic.substring(bosluk), kapali: kapali))) return;
    if (kapali && kapanis != null && !kapanis(ad)) return;
  }
}

/// Art arda boş satırları ve satır sonu boşluklarını toplar.
String metniToparla(String s) =>
    s.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll(RegExp(r'[ \t\u00A0]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

/// Betik ve biçim bölümlerini atar. Kapanışı olmayan bölüm yerinde kalır; her ad için sona kadar en
/// çok bir kez boşuna aranır (bozuk sayfada süre katlanmaz).
String _gorunmeyeniAt(String h) {
  final acilis = RegExp(r'<(script|style|noscript|template)\b', caseSensitive: false);
  final kapanis = {for (final a in const ['script', 'style', 'noscript', 'template']) a: RegExp('</$a\\s*>', caseSensitive: false)};
  final b = StringBuffer();
  var yer = 0;
  for (final m in acilis.allMatches(h)) {
    if (m.start < yer) continue;
    final ad = m[1]!.toLowerCase();
    final son = kapanis[ad]?.allMatches(h, m.end).firstOrNull;
    if (son == null) {
      kapanis.remove(ad);
      continue;
    }
    b
      ..write(h.substring(yer, m.start))
      ..write(' ');
    yer = son.end;
  }
  return (b..write(h.substring(yer))).toString();
}

/// Web sayfasının görünen yazısı.
String htmlMetni(String h) {
  final govde = _gorunmeyeniAt(h);
  const blok = {'p', 'div', 'section', 'article', 'header', 'footer', 'ul', 'ol', 'table', 'tr', 'blockquote', 'pre', 'title', 'main', 'aside', 'figure', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'dt', 'dd'};
  final b = StringBuffer();
  xmlGez(govde, acilis: (e) {
    final a = e.ad.toLowerCase();
    if (a == 'br') b.write('\n');
    if (a == 'li') b.write('\n- ');
    if (blok.contains(a)) b.write('\n');
    if (a.length == 2 && a[0] == 'h' && '123456'.contains(a[1])) b.write('${'#' * int.parse(a[1])} ');
    return true;
  }, kapanis: (ad) {
    final a = ad.toLowerCase();
    if (a == 'td' || a == 'th') b.write(' | ');
    if (blok.contains(a)) b.write('\n');
    return true;
  }, metin: (m) => b.write(m.replaceAll(RegExp(r'\s+'), ' ')));
  return metniToparla(b.toString().replaceAll(RegExp(r'\n +'), '\n'));
}

/// windows-1254 (Türkçe Windows) tablosunun Latin-1'den ayrılan yerleri.
const _cp1254 = {
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, //
  0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013,
  0x97: 0x2014, 0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9F: 0x0178,
  0xD0: 0x011E, 0xDD: 0x0130, 0xDE: 0x015E, 0xF0: 0x011F, 0xFD: 0x0131, 0xFE: 0x015F,
};
String cp1254Coz(List<int> b) {
  final k = Uint16List(b.length);
  for (var i = 0; i < b.length; i++) {
    k[i] = _cp1254[b[i]] ?? b[i];
  }
  return String.fromCharCodes(k);
}

String _utf16(List<int> b, int bas, {required bool buyukUc}) {
  final k = Uint16List((b.length - bas) ~/ 2);
  for (var i = 0; i < k.length; i++) {
    final a = b[bas + 2 * i], c = b[bas + 2 * i + 1];
    k[i] = buyukUc ? (a << 8) | c : (c << 8) | a;
  }
  return String.fromCharCodes(k);
}

/// Metin dosyasının baytlarını çözer: UTF-8, UTF-16 ya da (eski Windows dosyalarında) cp1254.
String metinCoz(List<int> b) {
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) return utf8.decode(b.sublist(3), allowMalformed: true);
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) return _utf16(b, 2, buyukUc: false);
  if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) return _utf16(b, 2, buyukUc: true);
  try {
    return utf8.decode(b);
  } on FormatException {
    return cp1254Coz(b);
  }
}

/// Uzantısı tanınmayan dosya düz metin mi: ilk baytlarda NUL ve denetim karakteri yok, UTF-8 geçerli.
bool metneBenziyor(List<int> bas) {
  if (bas.isEmpty) return false;
  if (bas.any((c) => c == 0 || (c < 32 && c != 9 && c != 10 && c != 13 && c != 12))) return false;
  // Kesilen son karakter hata sayılmasın.
  for (var kes = 0; kes < 4 && kes < bas.length; kes++) {
    try {
      utf8.decode(bas.sublist(0, bas.length - kes));
      return true;
    } on FormatException {
      continue;
    }
  }
  return false;
}

/// RTF'nin düz yazısı (biçim, yazı tipi, resim atılır).
String rtfMetni(String r) {
  const atlanan = {'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'object', 'header', 'footer', 'themedata', 'datastore', 'listtable', 'listoverridetable', 'rsidtbl', 'generator'};
  final b = StringBuffer();
  final yigin = <bool>[];
  var atla = false;
  var ucAtla = 1, bekleyenAtla = 0;
  final sozcuk = RegExp(r'\\([a-zA-Z]+)(-?\d+)? ?');
  var i = 0;
  while (i < r.length) {
    final c = r[i];
    if (c == '{') {
      yigin.add(atla);
      i++;
    } else if (c == '}') {
      atla = yigin.isEmpty ? false : yigin.removeLast();
      i++;
    } else if (c == r'\') {
      if (i + 1 >= r.length) break;
      final n = r[i + 1];
      if (n == "'") {
        final kod = i + 4 <= r.length ? int.tryParse(r.substring(i + 2, i + 4), radix: 16) : null;
        if (bekleyenAtla > 0) {
          bekleyenAtla--;
        } else if (!atla && kod != null) {
          b.write(cp1254Coz([kod]));
        }
        i += 4;
      } else if (n == '*') {
        atla = true;
        i += 2;
      } else if (n == '~') {
        if (!atla) b.write(' ');
        i += 2;
      } else if (r'\{}'.contains(n)) {
        if (!atla) b.write(n);
        i += 2;
      } else {
        final m = sozcuk.matchAsPrefix(r, i);
        if (m == null) {
          i += 2;
          continue;
        }
        i = m.end;
        final ad = m[1]!, sayi = int.tryParse(m[2] ?? '');
        if (atlanan.contains(ad)) atla = true;
        if (ad == 'uc') ucAtla = sayi ?? 1;
        if (atla) continue;
        if (ad == 'par' || ad == 'line' || ad == 'row' || ad == 'sect' || ad == 'page') b.write('\n');
        if (ad == 'tab') b.write('\t');
        if (ad == 'cell') b.write(' | ');
        if (ad == 'u' && sayi != null) {
          b.writeCharCode(sayi < 0 ? sayi + 65536 : sayi);
          bekleyenAtla = ucAtla;
        }
      }
    } else {
      if (bekleyenAtla > 0 && c != '\n' && c != '\r') {
        bekleyenAtla--;
      } else if (!atla && c != '\n' && c != '\r') {
        b.write(c);
      }
      i++;
    }
  }
  return metniToparla(b.toString());
}

/// Excel sayı biçimi: tarih, saat, süre (24 saati aşabilir), yüzde ya da düz sayı.
enum ExcelBicimi { duz, tarih, saat, tarihSaat, sure, yuzde }

ExcelBicimi excelBicimi(int kimlik, String? kod) {
  if (kod == null) {
    if (kimlik == 9 || kimlik == 10) return ExcelBicimi.yuzde;
    if ((kimlik >= 14 && kimlik <= 17) || (kimlik >= 27 && kimlik <= 31) || (kimlik >= 50 && kimlik <= 58)) return ExcelBicimi.tarih;
    if ((kimlik >= 18 && kimlik <= 21) || kimlik == 45 || kimlik == 47) return ExcelBicimi.saat;
    if (kimlik == 22) return ExcelBicimi.tarihSaat;
    if (kimlik == 46) return ExcelBicimi.sure;
    return ExcelBicimi.duz;
  }
  if (RegExp(r'\[(h+|m+|s+)\]', caseSensitive: false).hasMatch(kod)) return ExcelBicimi.sure;
  // Tırnak içi, kaçışlı karakter ve [renk]/[$-tr-TR] bölümleri biçim harfi değildir; ilk bölüm yeter.
  final t = kod.split(';').first.replaceAll(RegExp(r'"[^"]*"|\\.|\[[^\]]*\]|_.|\*.'), '').toLowerCase();
  if (t.contains('%')) return ExcelBicimi.yuzde;
  if (t.contains('general')) return ExcelBicimi.duz;
  final gun = RegExp('[dy]').hasMatch(t) || (t.contains('m') && !RegExp('[hs]').hasMatch(t));
  final saat = RegExp('[hs]').hasMatch(t);
  if (gun && saat) return ExcelBicimi.tarihSaat;
  if (gun) return ExcelBicimi.tarih;
  return saat ? ExcelBicimi.saat : ExcelBicimi.duz;
}

/// Hücredeki sayıyı biçimine göre okunur yazar. [taban1904]: eski Mac dosyaları.
String excelSayisi(String ham, ExcelBicimi b, {bool taban1904 = false}) {
  final n = double.tryParse(ham);
  if (n == null) return ham;
  String iki(int x) => x.toString().padLeft(2, '0');
  String duz(double x) {
    if (x == x.roundToDouble() && x.abs() < 1e15) return x.toStringAsFixed(0);
    // Kayan nokta artığı (0,30000000000000004) görünmesin.
    return double.parse(x.toStringAsPrecision(12)).toString();
  }

  final dakika = (n * 24 * 60).round();
  switch (b) {
    case ExcelBicimi.duz:
      return duz(n);
    case ExcelBicimi.yuzde:
      return '%${duz(n * 100)}';
    case ExcelBicimi.sure:
      return '${n < 0 ? '-' : ''}${dakika.abs() ~/ 60}:${iki(dakika.abs() % 60)}';
    case ExcelBicimi.saat:
      return '${iki((dakika ~/ 60) % 24)}:${iki(dakika % 60)}';
    case ExcelBicimi.tarih || ExcelBicimi.tarihSaat:
      if (n < 0 || n > 2958465) return duz(n);
      // Excel 1900'ü artık yıl sayar: 60. günden öncesi bir gün kayıktır.
      final taban = taban1904 ? DateTime.utc(1904) : (n < 60 ? DateTime.utc(1899, 12, 31) : DateTime.utc(1899, 12, 30));
      final t = taban.add(Duration(minutes: dakika));
      final gun = '${t.year}-${iki(t.month)}-${iki(t.day)}';
      return b == ExcelBicimi.tarih && t.hour == 0 && t.minute == 0 ? gun : '$gun ${iki(t.hour)}:${iki(t.minute)}';
  }
}

/// "BC12" → 54 (sıfırdan başlar); harf yoksa -1.
int excelSutunu(String basvuru) {
  var n = 0;
  for (final c in basvuru.codeUnits) {
    if (c < 0x41 || c > 0x5A) break;
    n = n * 26 + (c - 0x40);
  }
  return n - 1;
}
