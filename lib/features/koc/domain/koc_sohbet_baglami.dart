/// Her istekte değişen sohbet bağlamı (saf Dart): öbür sohbetler ve koçun son bildirimleri.
library;

import 'koc_istek.dart';
import 'koc_zaman.dart';

const enCokObur = 8;

class OburSohbet {
  const OburSohbet({required this.kanal, required this.ad, required this.zaman, required this.adet, this.proje});

  /// `ana` ya da sohbet kimliği (`sohbet_oku` bunu bekler).
  final String kanal;
  final String ad;
  final DateTime zaman;
  final int adet;
  final String? proje;
}

/// "Öbür sohbetler": adı, son yazışma zamanı ve kimliği. İçerik yazmaz; koç isterse `sohbet_oku` ile
/// okur. En yeni [enCokObur] sohbet, ana kanal hep listede.
String oburSohbetMetni(List<OburSohbet> l, DateTime simdi, {YerelSaat yerel = cihazSaati}) {
  if (l.isEmpty) return '';
  final sirali = [...l]..sort((a, b) => a.kanal == anaKanal ? -1 : (b.kanal == anaKanal ? 1 : b.zaman.compareTo(a.zaman)));
  return [
    '## Öbür sohbetler (yalnız adları; gerekirse sohbet_oku)',
    for (final o in sirali.take(enCokObur))
      '- [${o.kanal}] ${zamanTaklitsiz(o.ad)}${o.proje == null ? '' : ' (proje: ${zamanTaklitsiz(o.proje!)})'}: '
          '${o.adet} mesaj, son ${tarihSaatMetni(yerel(o.zaman))}',
    if (l.length > enCokObur) '…ve ${l.length - enCokObur} sohbet daha',
  ].join('\n');
}

class SonBildirim {
  const SonBildirim({required this.zaman, required this.metin, required this.cevaplandi});
  final DateTime zaman;
  final String metin;
  final bool cevaplandi;
}

/// Koçun son bir günde telefona gönderdikleri: aynı soruyu yeniden sormasın, cevapsız kalanı bilsin.
String sonBildirimMetni(List<SonBildirim> l, {YerelSaat yerel = cihazSaati}) => l.isEmpty
    ? ''
    : [
        '## Son bildirimlerin (telefonuna senin adınla gitti)',
        for (final b in l) '- ${tarihSaatMetni(yerel(b.zaman))}: ${b.metin}${b.cevaplandi ? '' : ' (ardından yazmadı)'}',
      ].join('\n');
