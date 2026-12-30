/// Koçun cevabını sesli okunacak cümlelere çevirir (saf Dart): biçim işaretleri, bağlantılar, tablolar ve
/// emojiler okunmaz; matematik işaretleri sözle söylenir.
library;

import '../../koc/domain/koc_hakkimda_oneri.dart' show onerisizMetin;
import '../../koc/domain/koc_markdown.dart';

const _simgeler = {
  '²': ' kare ', '³': ' küp ', '√': ' karekök ', 'π': ' pi ', '×': ' çarpı ', '·': ' çarpı ', '÷': ' bölü ', '≤': ' küçük eşit ', '≥': ' büyük eşit ', //
  '≠': ' eşit değil ', '≈': ' yaklaşık ', '→': ', ', '∞': ' sonsuz ', '°': ' derece ', '∫': ' integral ', '∈': ' elemanıdır ',
};

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]', unicode: true);

String _soz(String s) {
  var t = s.replaceAll(RegExp(r'https?://\S+'), 'bağlantı').replaceAll(_emoji, '');
  _simgeler.forEach((k, v) => t = t.replaceAll(k, v));
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  t = t
      .replaceAllMapped(RegExp(r'%\s?(\d+)'), (m) => 'yüzde ${m[1]}')
      .replaceAllMapped(RegExp(r'(\d|[a-zA-Z)])\s?=\s?'), (m) => '${m[1]} eşittir ')
      .replaceAllMapped(RegExp(r'([\w)])\s\+\s'), (m) => '${m[1]} artı ')
      .replaceAllMapped(RegExp(r'([\w)])\s[-−]\s(?=[\w(])'), (m) => '${m[1]} eksi ')
      .replaceAllMapped(RegExp(r'\b([a-z\d]{1,3})/([a-z\d]{1,3})\b'), (m) => '${m[1]} bölü ${m[2]}');
  return t.replaceAll(RegExp(r'[*_`#|<>\\^]'), ' ').replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r' ([.,!?;:])'), (m) => m[1]!).trim();
}

const _kisaltma = {'vb', 'vs', 'örn', 'dr', 'prof', 'yy', 's', 'no', 'bkz'};

/// Bir satırı cümlelere böler: "3.5", "2. soru" ve kısaltmalar bölünmez.
List<String> _bol(String satir) {
  final out = <String>[];
  var bas = 0;
  for (final m in RegExp(r'[.!?…]+(?=\s|$)').allMatches(satir)) {
    final once = satir.substring(bas, m.start);
    final son = once.split(RegExp(r'\s+')).last.toLowerCase();
    if (m[0] == '.' && (_kisaltma.contains(son) || (RegExp(r'^\d{1,3}$').hasMatch(son) && m.end < satir.length))) continue;
    out.add(satir.substring(bas, m.end).trim());
    bas = m.end;
  }
  if (bas < satir.length && satir.substring(bas).trim().isNotEmpty) out.add(satir.substring(bas).trim());
  return out;
}

/// [yanit]ın okunacak cümleleri. [suruyor]: cevap hâlâ yazılıyor; son cümle değişebileceği için verilmez,
/// böylece yeni metin geldikçe liste yalnız sonuna eklenerek büyür.
List<String> okunacakCumleler(String yanit, {bool suruyor = false}) {
  final metin = onerisizMetin(yanit).replaceAll(RegExp(r'^Kaynak: \[.*$', multiLine: true), '');
  final out = <String>[];
  for (final b in mdCoz(metin)) {
    final yazi = switch (b) {
      MdParagraf(:final parcalar) || MdBaslik(:final parcalar) || MdAlinti(:final parcalar) || MdMadde(:final parcalar) => parcalar.map((p) => p.metin).join(),
      MdKod() => 'Kodu sohbete yazdım.',
      MdTablo() => 'Tabloyu sohbete yazdım.',
      MdCizgi() => '',
    };
    for (final satir in yazi.split('\n')) {
      out.addAll(_bol(satir));
    }
  }
  // Kayıt bölümü başladıysa söz bitmiştir.
  if (suruyor && out.isNotEmpty && !yanit.contains('<kayit>')) out.removeLast();
  return [for (final c in out) if (_soz(c) case final s when RegExp(r'[\wçğıöşüÇĞİÖŞÜ]').hasMatch(s)) s];
}
