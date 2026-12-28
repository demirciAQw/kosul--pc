/// Telefon nöbeti (saf Dart): çalışma saatinde ve teslimi yakın ödev bitene kadar telefonu
/// bıraktıran uyarının NE ZAMAN çalışacağı. Uyarının kendisi (bildirim, flaş, tam sayfa) yerel
/// koddadır (tool/nobet_patch.dart): uygulama kapalıyken de çalışır, yapay zekâya istek gitmez.
///
/// Kural:
/// - Çalışma saati: takvimdeki etüt ve günlük çalışmalar, "tamamladım" denene kadar.
/// - Ödev: türü ödev, teslimi o gün ya da ertesi gün olan açık iş. Okuldan (varsa DYK'dan) bir saat
///   sonra başlar, dersin olmadığı günde 12:00'de; yatma saatinde biter. Kutusu işaretlenince durur.
/// - Ders, uyku, yemek ve sessiz saatlerde uyarmaz; koç susturulduysa da.
///
/// Uygulama engeli ([NobetAyari.engelli]) nöbetten bağımsızdır: çalışma saatinde (istenirse okuldaki
/// derslerde de) seçilen uygulama her açılışta kapatılıp ana ekrana dönülür. Okuldaki derste titreşim, flaş ve
/// uyarı yoktur.
library;

import 'dart:convert';

import '../../koc/domain/koc_mesaj_ayarlari.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../yapilacaklar/domain/yapilacak.dart';

class NobetAyari {
  const NobetAyari({this.acik = false, this.calisma = true, this.odev = true, this.flas = true, this.titresim = true, this.izinli = const {}, this.engelli = const {}, this.engelDers = false});

  /// Öğrenci el sıkışınca ya da Ayarlar'dan açınca çalışır.
  final bool acik;
  final bool calisma;
  final bool odev;
  final bool flas;

  /// Uyarı sürdükçe kesintisiz.
  final bool titresim;

  /// Nöbette serbest uygulamalar: paket adı → görünen ad.
  final Map<String, String> izinli;

  /// Çalışma saatinde açılmayan uygulamalar: paket adı → görünen ad. Boş: engel yok.
  final Map<String, String> engelli;

  /// Okuldaki ders saatlerinde de engellensin.
  final bool engelDers;

  NobetAyari copyWith({bool? acik, bool? calisma, bool? odev, bool? flas, bool? titresim, Map<String, String>? izinli, Map<String, String>? engelli, bool? engelDers}) => NobetAyari(
        acik: acik ?? this.acik,
        calisma: calisma ?? this.calisma,
        odev: odev ?? this.odev,
        flas: flas ?? this.flas,
        titresim: titresim ?? this.titresim,
        izinli: izinli ?? this.izinli,
        engelli: engelli ?? this.engelli,
        engelDers: engelDers ?? this.engelDers,
      );

  String toJson() => jsonEncode({'acik': acik, 'calisma': calisma, 'odev': odev, 'flas': flas, 'titresim': titresim, 'izinli': izinli, 'engelli': engelli, 'engel_ders': engelDers});

  static NobetAyari coz(String? s) {
    if (s == null) return const NobetAyari();
    try {
      final j = jsonDecode(s) as Map<String, Object?>;
      return NobetAyari(
        acik: j['acik'] == true,
        calisma: j['calisma'] != false,
        odev: j['odev'] != false,
        flas: j['flas'] != false,
        titresim: j['titresim'] != false,
        izinli: {if (j['izinli'] case final Map<String, Object?> m) for (final e in m.entries) e.key: '${e.value}'},
        engelli: {if (j['engelli'] case final Map<String, Object?> m) for (final e in m.entries) e.key: '${e.value}'},
        engelDers: j['engel_ders'] == true,
      );
    } catch (_) {
      return const NobetAyari();
    }
  }
}

class NobetPenceresi {
  const NobetPenceresi({required this.bas, required this.bit, required this.baslik, required this.metin, this.uyar = true, this.engel = false});
  final DateTime bas;
  final DateTime bit;
  final String baslik;
  final String metin;

  /// Telefon kullanılınca uyarır.
  final bool uyar;

  /// Seçili uygulamalardan çıkarır.
  final bool engel;

  Map<String, Object?> toJson() =>
      {'bas': bas.millisecondsSinceEpoch, 'bit': bit.millisecondsSinceEpoch, 'baslik': baslik, 'metin': metin, 'uyar': uyar, 'engel': engel};
}

/// Okuldan sonra bu kadar dakika rahat bırakılır.
const nobetOkulArasi = 60;

/// Ders olmayan günde ödev nöbetinin başladığı saat.
const nobetTatilBaslangici = 12 * 60;

/// Teslimi [gun] ya da ertesi gün olan, yapılmamış ödevler. [bugun]: her günkü işin işareti yalnız
/// bugün için bilinir.
List<Yapilacak> nobetOdevleri(Iterable<Yapilacak> l, DateTime gun, {required bool bugun}) => [
      for (final y in l)
        if (y.tur == YapilacakTuru.odev && y.acik && y.basladi(gun) && !(bugun && y.isaretli(gun)))
          if (y.kalanGun(gun) case final k? when k == 0 || k == 1) y,
    ];

typedef _Ara = (DateTime, DateTime);

List<_Ara> _cikar(List<_Ara> l, Iterable<_Ara> yasak) {
  var out = l;
  for (final (a, b) in yasak) {
    out = [
      for (final (x, y) in out)
        if (!b.isAfter(x) || !a.isBefore(y)) (x, y) else ...[if (a.isAfter(x)) (x, a), if (b.isBefore(y)) (b, y)],
    ];
  }
  return out;
}

/// Bugünden başlayarak [gunSayisi] günün nöbet pencereleri, zaman sırasıyla ve çakışmadan. Uygulama
/// açılmasa da sonraki günler kurulu kalsın diye birkaç gün önden hesaplanır.
List<NobetPenceresi> nobetPencereleri({
  required NobetAyari ayar,
  required KocMesajAyarlari mesaj,
  required List<TakvimKalemi> takvim,
  required List<OturumPlani> planlar,
  required Iterable<Yapilacak> yapilacaklar,
  required DateTime simdi,
  int gunSayisi = 3,
}) {
  final engel = ayar.engelli.isNotEmpty;
  if (!ayar.acik && !engel) return const [];
  final bugun = DateTime(simdi.year, simdi.month, simdi.day);
  DateTime an(int gun, int dk) => DateTime(bugun.year, bugun.month, bugun.day + gun, dk ~/ 60, dk % 60);
  final sessiz = <_Ara>[
    if (mesaj.susBitis case final s? when s.isAfter(simdi)) (bugun, s),
    for (var g = -1; g < gunSayisi; g++)
      if (mesaj.sessizBasla != mesaj.sessizBit) (an(g, mesaj.sessizBasla), an(mesaj.sessizBasla > mesaj.sessizBit ? g + 1 : g, mesaj.sessizBit)),
  ];
  final yasak = <_Ara>[
    ...sessiz,
    for (var g = -1; g < gunSayisi; g++) ...[
      for (final k in takvim)
        if (const {TakvimTuru.ders, TakvimTuru.uyku, TakvimTuru.yemek}.contains(k.tur) && k.gunde(an(g, 0).weekday)) (an(g, k.baslangicDk), an(g, k.baslangicDk + k.sureDk)),
    ],
  ];
  final out = <NobetPenceresi>[];
  void ekle(DateTime bas, DateTime bit, String baslik, String metin, {bool uyar = true, bool engel = false, List<_Ara>? kapali}) {
    if (!bit.isAfter(bas)) return;
    // Çalışma saati önce gelir: ödev penceresi onun üstüne binmez.
    for (final (a, b) in _cikar([(bas, bit)], [...kapali ?? yasak, for (final p in out) (p.bas, p.bit)])) {
      if (b.isAfter(simdi) && b.difference(a).inMinutes >= 5) out.add(NobetPenceresi(bas: a, bit: b, baslik: baslik, metin: metin, uyar: uyar, engel: engel));
    }
  }

  final uyar = ayar.acik && ayar.calisma;
  if (uyar || engel) {
    for (final s in calismaSaatleri(takvim, planlar, bugun, gunSayisi: gunSayisi)) {
      if (s.durum != PlanDurumu.tamam) ekle(s.bas, s.bit, 'Çalışma saatin', s.ne.isEmpty ? s.baslik : s.ne, uyar: uyar, engel: engel);
    }
  }
  if (engel && ayar.engelDers) {
    for (var g = 0; g < gunSayisi; g++) {
      for (final k in gununKalemleri(takvim, an(g, 0))) {
        if (k.tur == TakvimTuru.ders) ekle(an(g, k.baslangicDk), an(g, k.baslangicDk + k.sureDk), 'Ders saati', k.baslik, uyar: false, engel: true, kapali: sessiz);
      }
    }
  }
  if (ayar.acik && ayar.odev) {
    for (var g = 0; g < gunSayisi; g++) {
      final gun = an(g, 0);
      final odevler = nobetOdevleri(yapilacaklar, gun, bugun: g == 0);
      if (odevler.isEmpty) continue;
      final okul = okulBitisi(takvim, gun), kurs = kursBitisi(takvim, gun);
      final son = okul == null ? kurs : (kurs != null && kurs.isAfter(okul) ? kurs : okul);
      final yatma = mesaj.yatma;
      // Gece yarısından sonraki yatma saati o günün sonudur.
      final bit = yatma != null && yatma >= 18 * 60 ? an(g, yatma) : an(g + 1, 0);
      ekle(son?.add(const Duration(minutes: nobetOkulArasi)) ?? an(g, nobetTatilBaslangici), bit, 'Ödevin bitmedi',
          odevler.length == 1 ? odevler.first.baslik : '${odevler.first.baslik} ve ${odevler.length - 1} ödev daha');
    }
  }
  return out..sort((a, b) => a.bas.compareTo(b.bas));
}
