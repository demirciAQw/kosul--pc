/// Öğrenciyle koçun anlaşmaları (saf Dart). Koç önerir ([AnlasmaDurumu.teklif]); öğrenci telefonu
/// sallayıp el sıkışınca geçerli olur.
library;

import '../../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;

enum AnlasmaDurumu {
  teklif('teklif'),
  gecerli('gecerli'),
  bitti('bitti');

  const AnlasmaDurumu(this.anahtar);
  final String anahtar;

  static AnlasmaDurumu? coz(Object? a) => values.where((x) => x.anahtar == a).firstOrNull;
}

class Anlasma {
  const Anlasma({required this.id, required this.metin, required this.durum, this.bitis, this.elSikisma});
  final String id;
  final String metin;
  final AnlasmaDurumu durum;

  /// YYYY-AA-GG (o gün dahil); null: bitene kadar.
  final String? bitis;
  final DateTime? elSikisma;

  bool gecerli(String bugun) => durum == AnlasmaDurumu.gecerli && (bitis == null || bugun.compareTo(bitis!) <= 0);
}

/// İlk açılıştaki anlaşma: telefon nöbetini açar.
const ilkAnlasmaId = 'anlasma-ilk';
const ilkAnlasmaMetni = 'Çalışma saatimde ve ödevim bitene kadar telefonu bırakacağım. Bırakmazsam Koçum bildirim ve flaşla hatırlatacak.';

const enCokAnlasma = 6;

/// Koç bağlamı: geçerli anlaşmalar ve el bekleyen teklif.
String anlasmaOzeti(List<Anlasma> l, DateTime simdi) {
  final bugun = gunAnahtariYaz(simdi);
  return [
    for (final a in l)
      if (a.gecerli(bugun))
        '- [${a.id}] ${a.metin} (el sıkışıldı ${a.elSikisma == null ? '' : gunAnahtariYaz(a.elSikisma!)}${a.bitis == null ? '' : ', son ${a.bitis}'})'
      else if (a.durum == AnlasmaDurumu.teklif)
        '- [${a.id}] ${a.metin} (TEKLİF, el sıkışılmadı)',
  ].join('\n');
}
