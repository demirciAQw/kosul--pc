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
/// Odak modu ([NobetAyari.odak]) nöbetten bağımsızdır: ders, etüt ve DYK saatlerinde (teneffüs boş) ve
/// hafta sonu sabahı 12:00'ye kadar kendi açılır. Seçilen uygulama her açılışta kapatılır; ses, titreşim ve
/// flaş yoktur, bildirimi sessizdir. Bu saatlerde nöbet de uyarmaz.
library;

import 'dart:convert';

import '../../koc/domain/koc_mesaj_ayarlari.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../yapilacaklar/domain/yapilacak.dart';

class NobetAyari {
  const NobetAyari({this.acik = false, this.calisma = true, this.odev = true, this.flas = true, this.titresim = true, this.izinli = const {}, this.odak = true, this.engelli = const {}, this.haftaSonu = true, this.haftaSonuBas});

  /// Öğrenci el sıkışınca ya da Ayarlar'dan açınca çalışır.
  final bool acik;
  final bool calisma;
  final bool odev;
  final bool flas;

  /// Uyarı sürdükçe kesintisiz.
  final bool titresim;

  /// Nöbette serbest uygulamalar: paket adı → görünen ad.
  final Map<String, String> izinli;

  /// Odak modu saatinde kendi açılır.
  final bool odak;

  /// Odak modunda kapatılan uygulamalar: paket adı → görünen ad. Boşsa kapatılan bir şey yok.
  final Map<String, String> engelli;

  /// Cumartesi ve pazar sabahı da ([odakHaftaSonuBitisi]ne kadar).
  final bool haftaSonu;

  /// Hafta sonu başlangıcı (dakika); null: bilinen uyanma saati ([haftaSonuBaslangici]).
  final int? haftaSonuBas;

  NobetAyari copyWith({bool? acik, bool? calisma, bool? odev, bool? flas, bool? titresim, Map<String, String>? izinli, bool? odak, Map<String, String>? engelli, bool? haftaSonu, int? haftaSonuBas}) => NobetAyari(
        acik: acik ?? this.acik,
        calisma: calisma ?? this.calisma,
        odev: odev ?? this.odev,
        flas: flas ?? this.flas,
        titresim: titresim ?? this.titresim,
        izinli: izinli ?? this.izinli,
        odak: odak ?? this.odak,
        engelli: engelli ?? this.engelli,
        haftaSonu: haftaSonu ?? this.haftaSonu,
        haftaSonuBas: haftaSonuBas ?? this.haftaSonuBas,
      );

  String toJson() => jsonEncode({
        'acik': acik,
        'calisma': calisma,
        'odev': odev,
        'flas': flas,
        'titresim': titresim,
        'izinli': izinli,
        'odak': odak,
        'engelli': engelli,
        'hafta_sonu': haftaSonu,
        'hafta_sonu_bas': haftaSonuBas,
      });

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
        odak: j['odak'] != false,
        haftaSonu: j['hafta_sonu'] != false,
        haftaSonuBas: switch (j['hafta_sonu_bas']) { final int d when d >= 0 && d < odakHaftaSonuBitisi => d, _ => null },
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

/// Hafta sonu odak modu bu saatte biter.
const odakHaftaSonuBitisi = 12 * 60;

/// Hiç kapatılamayan uygulamalar; seçim listesinde de çıkmaz. Telefon, mesaj, saat, kamera ve ayarları
/// yerel taraf ayrıca korur (telefona göre değişir).
const odaktaHepAcik = {'com.whatsapp', 'com.whatsapp.w4b'};

/// Hafta sonu odak modunun başlangıcı: öğrencinin seçtiği, yoksa takvimdeki uykunun bitişi, yoksa sessiz
/// saatin bitişi.
int haftaSonuBaslangici(NobetAyari ayar, Iterable<TakvimKalemi> takvim, KocMesajAyarlari mesaj, int weekday) {
  if (ayar.haftaSonuBas case final b?) return b;
  final dun = weekday == 1 ? 7 : weekday - 1;
  for (final k in takvim) {
    if (k.tur == TakvimTuru.uyku && k.bitisDk < odakHaftaSonuBitisi && k.gunde(k.geceyiGecer ? dun : weekday)) return k.bitisDk;
  }
  return mesaj.sessizBit < odakHaftaSonuBitisi ? mesaj.sessizBit : 7 * 60;
}

/// Odak modunun bölümleri: takvimde saati girilmemiş olan ekranda sorulur.
enum OdakBolumu {
  ders('Ders'),
  etut('Etüt'),
  dyk('DYK');

  const OdakBolumu(this.ad);
  final String ad;

  static OdakBolumu? kalemin(TakvimKalemi k) => switch (k.tur) {
        TakvimTuru.ders => kursMu(k) ? dyk : ders,
        TakvimTuru.etut => etut,
        _ => null,
      };
}

/// Hangi bölümün haftada kaç günü takvimde var (0: girilmemiş).
Map<OdakBolumu, int> odakGunleri(Iterable<TakvimKalemi> takvim) => {
      for (final b in OdakBolumu.values)
        b: {for (final k in takvim) if (OdakBolumu.kalemin(k) == b) ...maskeGunleri(k.gunler)}.length,
    };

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

/// Şu an bir odak penceresinin içinde miyiz.
bool odakSuruyor({required NobetAyari ayar, required KocMesajAyarlari mesaj, required List<TakvimKalemi> takvim, required DateTime simdi}) =>
    nobetPencereleri(ayar: ayar, mesaj: mesaj, takvim: takvim, planlar: const [], yapilacaklar: const [], simdi: simdi, gunSayisi: 1)
        .any((p) => p.engel && !simdi.isBefore(p.bas) && simdi.isBefore(p.bit));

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
  if (!ayar.acik && !(ayar.odak && ayar.engelli.isNotEmpty)) return const [];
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

  // Odak saatleri: koçun sessiz saati ve susturması bunları etkilemez.
  final odak = <_Ara>[];
  if (ayar.odak) {
    for (var g = 0; g < gunSayisi; g++) {
      final gun = an(g, 0);
      final l = [
        // Geceyi geçen etüt dünden taşabilir.
        if (g == 0)
          for (final k in gununKalemleri(takvim, an(-1, 0)))
            if (k.geceyiGecer && OdakBolumu.kalemin(k) != null) (an(-1, k.baslangicDk), an(-1, k.baslangicDk + k.sureDk), k.baslik),
        for (final k in gununKalemleri(takvim, gun))
          if (OdakBolumu.kalemin(k) case final b?) (an(g, k.baslangicDk), an(g, k.baslangicDk + k.sureDk), k.baslik.trim().isEmpty ? b.ad : k.baslik.trim()),
        if (ayar.haftaSonu && gun.weekday >= 6) (an(g, haftaSonuBaslangici(ayar, takvim, mesaj, gun.weekday)), an(g, odakHaftaSonuBitisi), 'Hafta sonu sabahı'),
      ];
      for (final (bas, bit, ad) in l) {
        for (final (a, b) in _cikar([(bas, bit)], odak)) {
          if (!b.isAfter(a)) continue;
          odak.add((a, b));
          if (ayar.engelli.isEmpty || !b.isAfter(simdi)) continue;
          String s(DateTime t) => saatMetni(t.hour * 60 + t.minute);
          out.add(NobetPenceresi(bas: a, bit: b, baslik: 'Odak modu', metin: '$ad, ${s(a)}–${s(b)}', uyar: false, engel: true));
        }
      }
    }
  }

  void ekle(DateTime bas, DateTime bit, String baslik, String metin, {bool uyar = true, bool engel = false}) {
    if (!bit.isAfter(bas)) return;
    // Çalışma saati önce gelir: ödev penceresi onun üstüne binmez.
    for (final (a, b) in _cikar([(bas, bit)], [...yasak, ...odak, for (final p in out) (p.bas, p.bit)])) {
      if (b.isAfter(simdi) && b.difference(a).inMinutes >= 5) out.add(NobetPenceresi(bas: a, bit: b, baslik: baslik, metin: metin, uyar: uyar, engel: engel));
    }
  }

  final uyar = ayar.acik && ayar.calisma;
  final engel = ayar.odak && ayar.engelli.isNotEmpty;
  if (uyar || engel) {
    // Odak modu açıkken etütler yukarıda sayıldı; kalan, koçla kararlaştırılan tek seferlik saatlerdir.
    for (final s in calismaSaatleri(takvim, planlar, bugun, gunSayisi: gunSayisi)) {
      if (s.durum != PlanDurumu.tamam) ekle(s.bas, s.bit, 'Çalışma saatin', s.ne.isEmpty ? s.baslik : s.ne, uyar: uyar, engel: engel);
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
