/// Çıkış sorusunun söylenen cevabını derslere ayırır (saf Dart): "matematikte türev gördük, fizik boştu"
/// → Matematik: "türev", Fizik: boş geçti. Claude'a istek gitmez; sonuç formda görünür, öğrenci düzeltip
/// kaydeder. Ayrılamayan kısım günün notudur.
library;

import '../../../core/text/turkish_text.dart';

typedef DersSozu = ({String konu, bool bos});
typedef CikisSozu = ({Map<int, DersSozu> dersler, String gun});

const _yok = {'ve', 'dersi', 'dersinde', 'ders', 'dili', 'bilgisi', 'tyt', 'ayt', 'yeni', 'secmeli', 'temel'};
final _bos = RegExp(r'\b(bos|bostu|bos gecti|gelmedi|girmedi|islemedik|yapmadik)\b');
final _bas = RegExp(r'^(?:dersinde|dersi|dersine|ders|ise|da|de|ta|te|konu olarak|bugün|biz)\s+', caseSensitive: false);
final _son = RegExp(
    r'(?:^|[\s,.;]+)(?:(?:konusunu|konusuna|konusu)\s+)?(?:işledik|işlemiştik|gördük|yaptık|başladık|geçtik|çözdük|anlattı|vardı|bitirdik|devam ettik|işlendi|sonra|ardından|ve|bir de)\s*$',
    caseSensitive: false);

/// Dersi tanıtan kökler: "Türk Dili ve Edebiyatı" → turk, edebi.
Set<String> _kokler(String ders) => {
      for (final w in normalizeTr(ders).split(' '))
        if (w.length >= 3 && !_yok.contains(w)) w.length > 5 ? w.substring(0, 5) : w,
    };

String _temizle(String s) {
  var t = s.trim().replaceFirst(RegExp(r'^[,.;:\s]+'), '');
  for (var i = 0; i < 4; i++) {
    final once = t;
    t = t.replaceFirst(_bas, '').replaceFirst(_son, '').trim();
    if (t == once) break;
  }
  t = t.replaceFirst(RegExp(r'[,.;:\s]+$'), '');
  return t.isEmpty ? t : '${t[0] == 'i' ? 'İ' : t[0].toUpperCase()}${t.substring(1)}';
}

/// [dersler]: formdaki derslerin adları, sırasıyla. Aynı ders iki kez geçerse konular birleşir.
CikisSozu dersleriAyikla(String soz, List<String> dersler) {
  final kokler = [for (final d in dersler) _kokler(d)];
  final sozcukler = [for (final m in RegExp(r'\S+').allMatches(soz)) (bas: m.start, bit: m.end, kok: normalizeTr(m[0]!))];
  final yerler = <({int ders, int bas, int bit})>[];
  for (final w in sozcukler) {
    for (final (i, k) in kokler.indexed) {
      if (!k.any((x) => x.length >= 4 ? w.kok.startsWith(x) : w.kok == x || RegExp('^$x(de|da|te|ta)\$').hasMatch(w.kok))) continue;
      // "Türk dili edebiyatında": aynı dersin art arda sözcükleri tek geçiştir.
      if (yerler.isNotEmpty && yerler.last.ders == i && soz.substring(yerler.last.bit, w.bas).trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty && !_yok.contains(normalizeTr(x))).isEmpty) {
        yerler.last = (ders: i, bas: yerler.last.bas, bit: w.bit);
      } else {
        yerler.add((ders: i, bas: w.bas, bit: w.bit));
      }
      break;
    }
  }
  if (yerler.isEmpty) {
    final t = soz.trim();
    // Tek ders varsa adını söylemeye gerek yok.
    if (dersler.length == 1 && t.isNotEmpty) return (dersler: {0: (konu: _bos.hasMatch(normalizeTr(t)) ? '' : _temizle(t), bos: _bos.hasMatch(normalizeTr(t)))}, gun: '');
    return (dersler: const {}, gun: t);
  }
  final out = <int, DersSozu>{};
  for (final (n, y) in yerler.indexed) {
    final parca = soz.substring(y.bit, n + 1 < yerler.length ? yerler[n + 1].bas : soz.length);
    final kisa = normalizeTr(parca);
    final bos = _bos.hasMatch(kisa) && kisa.split(' ').length <= 6;
    final konu = bos ? '' : _temizle(parca);
    final eski = out[y.ders];
    out[y.ders] = eski == null ? (konu: konu, bos: bos) : (konu: [eski.konu, konu].where((x) => x.isNotEmpty).join(', '), bos: eski.bos && bos);
  }
  return (dersler: out, gun: _temizle(soz.substring(0, yerler.first.bas)));
}
