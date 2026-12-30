/// Bugün okul sınavı var mı (saf Dart): koçun bildiği sınav tarihlerinden ve yapılacaklardan. Çıkış sorusu
/// o gün sınavı da sorar.
library;

import '../../../core/text/turkish_text.dart';
import '../../yapilacaklar/domain/yapilacak.dart';
import 'koc_bilgi.dart';

const _aylar = ['ocak', 'subat', 'mart', 'nisan', 'mayis', 'haziran', 'temmuz', 'agustos', 'eylul', 'ekim', 'kasim', 'aralik'];
final _iso = RegExp(r'\b(\d{4})-(\d{2})-(\d{2})\b');
final _nokta = RegExp(r'\b(\d{1,2})[./](\d{1,2})(?:[./](\d{4}))?\b');
final _yazi = RegExp('\\b(\\d{1,2}) (${_aylar.join('|')})(?: (\\d{4}))?');

/// Metindeki tarihlerden biri [gun] mü. Yıl yazılmadıysa bu yıl sayılır.
bool tarihGecer(String metin, DateTime gun) {
  bool ayni(int? y, int a, int g) => (y ?? gun.year) == gun.year && a == gun.month && g == gun.day;
  return _iso.allMatches(metin).any((m) => ayni(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!))) ||
      _nokta.allMatches(metin).any((m) => ayni(int.tryParse(m[3] ?? ''), int.parse(m[2]!), int.parse(m[1]!))) ||
      _yazi.allMatches(normalizeTr(metin)).any((m) => ayni(int.tryParse(m[3] ?? ''), _aylar.indexOf(m[2]!) + 1, int.parse(m[1]!)));
}

final _sinav = RegExp(r'\b(sinav|sinavi|yazili|yazilisi)\b');

/// "Fizik sınavı" gibi adlar, en çok iki tane.
List<String> bugunkuSinavlar(Iterable<BilgiGozlemi> bilgiler, Iterable<Yapilacak> isler, DateTime gun) {
  String ad(String s) => _sinav.hasMatch(normalizeTr(s)) ? s.trim() : '${s.trim()} sınavı';
  return {
    for (final b in bilgiler)
      if (b.tur == BilgiTuru.sinav && b.durum == BilgiDurumu.gecerli && b.konu.length <= 40 && tarihGecer('${b.alan} ${b.deger}', gun)) ad(b.konu),
    for (final y in isler)
      if (y.kalanGun(gun) == 0 && !y.herGun && y.baslik.length <= 40 && _sinav.hasMatch(normalizeTr(y.baslik))) ad(y.baslik),
  }.take(2).toList();
}
