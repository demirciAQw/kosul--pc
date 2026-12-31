/// Koç mesaj ayarları (saf Dart). `app_meta` `koc.mesaj` anahtarında JSON; CİHAZA ÖZEL
/// (`app_meta` deftere/eşitlemeye girmez). Varsayılan açık/kapalı cihaza göre verilir:
/// telefonda açık, tablette kapalı ([varsayilanAcikMi]).
library;

import 'dart:convert';

const kocMesajAnahtari = 'koc.mesaj';

/// Sıklık: günde en çok kaç soru bildirim olarak gider. Sorular olaydan doğar; bu yalnız tavandır.
enum MesajSikligi {
  az('az', 2),
  normal('normal', 5),
  sik('sik', 10);

  const MesajSikligi(this.anahtar, this.gunlukTavan);
  final String anahtar;
  final int gunlukTavan;

  static MesajSikligi coz(Object? a) => values.firstWhere((s) => s.anahtar == a, orElse: () => normal);
}

const varsayilanEvVaris = 30;
const varsayilanPlanDk = 17 * 60 + 30;
const evVarisSecenekleri = [10, 20, 30, 45, 60, 90];

/// Kısa kenarı 600 dp ve üstü = tablet (ilk değerlendirmede varsayılan kapalı).
bool varsayilanAcikMi(double kisaKenarDp) => kisaKenarDp < 600;

int saatDk(int saat, int dakika) => saat * 60 + dakika;

/// "07:05" biçimi.
String dkMetni(int dk) {
  final d = ((dk % 1440) + 1440) % 1440;
  return '${(d ~/ 60).toString().padLeft(2, '0')}:${(d % 60).toString().padLeft(2, '0')}';
}

class KocMesajAyarlari {
  const KocMesajAyarlari({
    this.acik = true,
    this.rapor = true,
    this.siklik = MesajSikligi.normal,
    this.sessizBasla = 23 * 60 + 30,
    this.sessizBit = 7 * 60,
    this.yatma,
    this.susBitis,
    this.kontrol = true,
    this.evVarisDk = varsayilanEvVaris,
    this.planDk = varsayilanPlanDk,
  });

  /// Günlük plan bildiriminin saati (gün içi dakika); null = gönderilmez.
  final int? planDk;

  final bool acik;

  /// Uygulama kapalıyken düzenli kontrol (koc_kontrol.dart).
  final bool kontrol;

  /// Son dersten eve varış süresi: "okuldan geldin" mesajı bu kadar sonra yazılır.
  final int evVarisDk;

  /// Günün raporu (ilk açılış ve okul dönüşü).
  final bool rapor;
  final MesajSikligi siklik;

  /// Gün içi dakika (0..1439). Başlangıç bitişten büyükse gece yarısını aşar (23:30–07:00).
  final int sessizBasla;
  final int sessizBit;

  /// Yatma saati (gün içi dakika); null = yatma hatırlatması yok.
  final int? yatma;

  /// "3 gün sus": bu ana kadar hiçbir mesaj yok.
  final DateTime? susBitis;

  KocMesajAyarlari copyWith({
    bool? acik,
    bool? rapor,
    MesajSikligi? siklik,
    int? sessizBasla,
    int? sessizBit,
    int? Function()? yatma,
    DateTime? Function()? susBitis,
    bool? kontrol,
    int? evVarisDk,
    int? Function()? planDk,
  }) =>
      KocMesajAyarlari(
        acik: acik ?? this.acik,
        rapor: rapor ?? this.rapor,
        siklik: siklik ?? this.siklik,
        sessizBasla: sessizBasla ?? this.sessizBasla,
        sessizBit: sessizBit ?? this.sessizBit,
        yatma: yatma != null ? yatma() : this.yatma,
        susBitis: susBitis != null ? susBitis() : this.susBitis,
        kontrol: kontrol ?? this.kontrol,
        evVarisDk: evVarisDk ?? this.evVarisDk,
        planDk: planDk != null ? planDk() : this.planDk,
      );

  /// "3 gün sus": şimdi + 72 saat.
  KocMesajAyarlari ucGunSus(DateTime simdi) => copyWith(susBitis: () => simdi.add(const Duration(hours: 72)));

  bool susuyor(DateTime simdi) => susBitis != null && simdi.isBefore(susBitis!);

  String toJson() => jsonEncode({
        'acik': acik,
        'rapor': rapor,
        'siklik': siklik.anahtar,
        'sessiz_basla': sessizBasla,
        'sessiz_bit': sessizBit,
        'yatma': yatma,
        'sus_bitis': susBitis?.millisecondsSinceEpoch,
        'kontrol': kontrol,
        'ev_varis': evVarisDk,
        // -1: kapalı (kayıtta alan yoksa varsayılan saat geçerlidir).
        'plan': planDk ?? -1,
      });

  /// Bozuk/eksik JSON varsayılana düşer. [varsayilanAcik]: kayıt yoksa ya da `acik` yoksa kullanılır.
  static KocMesajAyarlari ayristir(String? json, {bool varsayilanAcik = true}) {
    final taban = KocMesajAyarlari(acik: varsayilanAcik);
    if (json == null || json.isEmpty) return taban;
    try {
      final j = jsonDecode(json);
      if (j is! Map) return taban;
      int? dk(Object? v) => v is int && v >= 0 && v < 1440 ? v : null;
      final sus = j['sus_bitis'];
      return KocMesajAyarlari(
        acik: j['acik'] is bool ? j['acik'] as bool : varsayilanAcik,
        rapor: j['rapor'] != false,
        siklik: MesajSikligi.coz(j['siklik']),
        sessizBasla: dk(j['sessiz_basla']) ?? taban.sessizBasla,
        sessizBit: dk(j['sessiz_bit']) ?? taban.sessizBit,
        yatma: dk(j['yatma']),
        susBitis: sus is int ? DateTime.fromMillisecondsSinceEpoch(sus) : null,
        kontrol: j['kontrol'] != false,
        evVarisDk: evVarisSecenekleri.contains(j['ev_varis']) ? j['ev_varis'] as int : varsayilanEvVaris,
        planDk: j['plan'] == -1 ? null : dk(j['plan']) ?? varsayilanPlanDk,
      );
    } on FormatException {
      return taban;
    }
  }
}
