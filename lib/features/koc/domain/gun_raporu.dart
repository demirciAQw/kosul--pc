/// Günün raporu (saf Dart): uygulama o gün ilk açılınca ve okul çıkışından sonra ilk açılınca koçun
/// verdiği kısa döküm. Kayıtlardan TELEFONDA yazılır, Claude'a istek gitmez. Okul çıkışında ödev
/// sorusu ayrı bir koç sorusudur (`okulSorusu`); rapor soru sormaz ki iki kez sorulmasın.
library;

import 'dart:convert';

import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../uzun/domain/uzun_gorev.dart';
import '../../yapilacaklar/domain/yapilacak.dart';

/// Raporu taşıyan koç mesajının kaynağı (`koc_sohbet.kaynak`).
const kocRaporKaynagi = 'rapor';

/// Raporun isteğe giren hâli: içindekiler zaten bağlamda, iki kez token tutmasın.
const kocRaporKisaHali = '(Günün raporunu ekranda gösterdin: ödevler, çalışma saatleri, uzun vadeli görevler. Güncel hâlleri bağlamda; yineleme.)';

enum RaporTuru {
  acilis('acilis'),
  okul('okul');

  const RaporTuru(this.anahtar);
  final String anahtar;
}

/// Son verilen rapor (`app_meta` [raporAnahtari], cihaza özel).
class RaporKaydi {
  const RaporKaydi({required this.gun, required this.tur, this.kapali = false});
  final String gun;
  final RaporTuru tur;

  /// Öğrenci kartı kapattı.
  final bool kapali;

  String toJson() => jsonEncode({'gun': gun, 'tur': tur.anahtar, 'kapali': kapali});

  static RaporKaydi? ayristir(String? s) {
    if (s == null) return null;
    try {
      final j = jsonDecode(s);
      if (j is! Map || j['gun'] is! String) return null;
      return RaporKaydi(gun: j['gun'] as String, tur: j['tur'] == 'okul' ? RaporTuru.okul : RaporTuru.acilis, kapali: j['kapali'] == true);
    } on FormatException {
      return null;
    }
  }
}

const raporAnahtari = 'koc.rapor';

/// Okul çıkışından bu kadar sonra "okuldan geldi" sayılır.
const okulDonusPayi = Duration(minutes: 10);

/// Şimdi verilecek rapor; yoksa null. Günde en çok iki: ilk açılış ve okul dönüşü. İlk açılış zaten
/// okuldan sonraysa yalnız okul raporu verilir. Gece 04:00'ten önce yeni gün başlamış sayılmaz.
RaporTuru? sonrakiRapor({required DateTime simdi, required DateTime? okulCikisi, required RaporKaydi? son}) {
  if (simdi.hour < 4) return null;
  final tur = okulCikisi != null && !simdi.isBefore(okulCikisi.add(okulDonusPayi)) ? RaporTuru.okul : RaporTuru.acilis;
  if (son != null && son.gun == gunAnahtariYaz(simdi) && (son.tur == RaporTuru.okul || tur == RaporTuru.acilis)) return null;
  return tur;
}

class RaporBolumu {
  const RaporBolumu(this.baslik, this.satirlar, {this.acil = const {}});
  final String baslik;
  final List<String> satirlar;

  /// Kırmızı yazılacak satırların sırası (gecikmiş, bugün son gün).
  final Set<int> acil;
}

class GunRaporu {
  const GunRaporu({required this.tur, required this.giris, required this.bolumler});
  final RaporTuru tur;
  final String giris;
  final List<RaporBolumu> bolumler;

  bool get bos => bolumler.isEmpty;

  /// Sohbete düşen hâli.
  String get metin => [
        giris,
        for (final b in bolumler) '**${b.baslik}**\n${b.satirlar.map((s) => '- $s').join('\n')}',
      ].join('\n\n');
}

String _kalan(int k) => k < 0 ? 'son günü ${-k} gün geçti' : k == 0 ? 'bugün son gün' : k == 1 ? 'yarın son gün' : '$k gün kaldı';

/// [odevGunu] günden uzak ödevler yalnız sayılır.
GunRaporu gunRaporu({
  required RaporTuru tur,
  required DateTime simdi,
  required Iterable<TakvimKalemi> takvim,
  required Iterable<OturumPlani> planlar,
  required Iterable<Yapilacak> yapilacaklar,
  required Iterable<UzunGorev> uzun,
  int odevGunu = 7,
  int enCok = 5,
}) {
  final gun = DateTime(simdi.year, simdi.month, simdi.day);
  final isler = [for (final y in yapilacakSirala(yapilacaklar, simdi)) if (y.acik && y.basladi(simdi) && y.tur != YapilacakTuru.eksikBilgi && !y.isaretli(simdi)) y];
  final yakin = [for (final y in isler) if (y.herGun || (y.kalanGun(simdi) ?? 999) <= odevGunu) y]
    ..sort((a, b) => (a.herGun && a.sonTarih == null ? 0 : a.kalanGun(simdi) ?? 0).compareTo(b.herGun && b.sonTarih == null ? 0 : b.kalanGun(simdi) ?? 0));
  String is_(Yapilacak y) {
    final k = y.kalanGun(simdi);
    final parca = [if (y.herGun) 'bugünkü kısmı', if (k != null) _kalan(k)];
    return '${y.baslik}${y.ders == null ? '' : ' (${y.ders})'}: ${parca.join(', ')}';
  }

  final gosterilen = yakin.take(enCok).toList();
  final sonra = isler.length - gosterilen.length;
  final cikis = okulCikisi(takvim, gun);
  final saatler = [for (final c in calismaSaatleri(takvim, planlar, gun)) if (c.bit.isAfter(simdi) && c.durum == PlanDurumu.planli) c];
  final uzunlar = [for (final g in uzunSirala(uzun)) if (g.durum == UzunDurum.suruyor) g];
  return GunRaporu(
    tur: tur,
    giris: tur == RaporTuru.okul
        ? 'Okul bitti, günün kalanı şöyle.'
        : 'Bugün ${gunAdlari[simdi.weekday - 1]}.${cikis != null && cikis.isAfter(simdi) ? ' Okul çıkışı ${saatMetni(cikis.hour * 60 + cikis.minute)}.' : ''}',
    bolumler: [
      if (isler.isNotEmpty || saatler.isNotEmpty || uzunlar.isNotEmpty || cikis != null)
        RaporBolumu(
          'Ödevler ve görevler',
          [
            if (gosterilen.isEmpty) 'Önümüzdeki $odevGunu güne yazılı iş yok.',
            for (final y in gosterilen) is_(y),
            if (sonra > 0) '$sonra iş daha var, listede duruyor.',
          ],
          acil: {for (final (i, y) in gosterilen.indexed) if ((y.kalanGun(simdi) ?? 1) <= 0) i},
        ),
      if (saatler.isNotEmpty)
        RaporBolumu('Çalışma saatleri', [
          for (final c in saatler.take(4)) '${c.saatler} ${c.baslik}: ${c.ne.isEmpty ? 'ne çalışacağın yazılı değil' : c.ne}',
        ]),
      if (uzunlar.isNotEmpty)
        RaporBolumu('Uzun vadeli', [
          for (final g in uzunlar.take(2))
            () {
              final i = g.siradaki, k = g.kalanGun(simdi);
              return '${g.baslik}${k == null ? '' : ' (${_kalan(k)})'}: ${i == null ? 'sıradaki adımı yazılı değil' : 'sıradaki ${g.adimlar[i].metin}'}';
            }(),
        ]),
    ],
  );
}
