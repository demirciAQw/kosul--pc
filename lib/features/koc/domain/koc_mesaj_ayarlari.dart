/// Koç mesaj ayarları (saf Dart). `app_meta` `koc.mesaj` anahtarında JSON; CİHAZA ÖZEL
/// (`app_meta` deftere/eşitlemeye girmez). Varsayılan açık/kapalı cihaza göre verilir:
/// telefonda açık, tablette kapalı ([varsayilanAcikMi]).
library;

import 'dart:convert';

const kocMesajAnahtari = 'koc.mesaj';

/// Sıklık: günlük aday zaman sayısı (az 1, normal 2, sık 3). Günlük tavan = min(3, değer + 1).
enum MesajSikligi {
  az('az', 1),
  normal('normal', 2),
  sik('sik', 3);

  const MesajSikligi(this.anahtar, this.deger);
  final String anahtar;
  final int deger;

  static MesajSikligi coz(Object? a) => values.firstWhere((s) => s.anahtar == a, orElse: () => normal);
}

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
    this.siklik = MesajSikligi.normal,
    this.sessizBasla = 23 * 60 + 30,
    this.sessizBit = 7 * 60,
    this.yatma,
    this.susBitis,
    this.gunlukHedefDk = 120,
  });

  final bool acik;
  final MesajSikligi siklik;

  /// Gün içi dakika (0..1439). Başlangıç bitişten büyükse gece yarısını aşar (23:30–07:00).
  final int sessizBasla;
  final int sessizBit;

  /// Yatma saati (gün içi dakika); null = yatma hatırlatması yok.
  final int? yatma;

  /// "3 gün sus": bu ana kadar hiçbir mesaj yok.
  final DateTime? susBitis;
  final int gunlukHedefDk;

  KocMesajAyarlari copyWith({
    bool? acik,
    MesajSikligi? siklik,
    int? sessizBasla,
    int? sessizBit,
    int? Function()? yatma,
    DateTime? Function()? susBitis,
    int? gunlukHedefDk,
  }) =>
      KocMesajAyarlari(
        acik: acik ?? this.acik,
        siklik: siklik ?? this.siklik,
        sessizBasla: sessizBasla ?? this.sessizBasla,
        sessizBit: sessizBit ?? this.sessizBit,
        yatma: yatma != null ? yatma() : this.yatma,
        susBitis: susBitis != null ? susBitis() : this.susBitis,
        gunlukHedefDk: gunlukHedefDk ?? this.gunlukHedefDk,
      );

  /// "3 gün sus": şimdi + 72 saat.
  KocMesajAyarlari ucGunSus(DateTime simdi) => copyWith(susBitis: () => simdi.add(const Duration(hours: 72)));

  bool susuyor(DateTime simdi) => susBitis != null && simdi.isBefore(susBitis!);

  String toJson() => jsonEncode({
        'acik': acik,
        'siklik': siklik.anahtar,
        'sessiz_basla': sessizBasla,
        'sessiz_bit': sessizBit,
        'yatma': yatma,
        'sus_bitis': susBitis?.millisecondsSinceEpoch,
        'gunluk_hedef_dk': gunlukHedefDk,
      });

  /// Bozuk/eksik JSON varsayılana düşer. [varsayilanAcik]: kayıt yoksa ya da `acik` yoksa kullanılır.
  static KocMesajAyarlari ayristir(String? json, {bool varsayilanAcik = true}) {
    final taban = KocMesajAyarlari(acik: varsayilanAcik);
    if (json == null || json.isEmpty) return taban;
    try {
      final j = jsonDecode(json);
      if (j is! Map) return taban;
      int? dk(Object? v) => v is int && v >= 0 && v < 1440 ? v : null;
      final hedef = j['gunluk_hedef_dk'];
      final sus = j['sus_bitis'];
      return KocMesajAyarlari(
        acik: j['acik'] is bool ? j['acik'] as bool : varsayilanAcik,
        siklik: MesajSikligi.coz(j['siklik']),
        sessizBasla: dk(j['sessiz_basla']) ?? taban.sessizBasla,
        sessizBit: dk(j['sessiz_bit']) ?? taban.sessizBit,
        yatma: dk(j['yatma']),
        susBitis: sus is int ? DateTime.fromMillisecondsSinceEpoch(sus) : null,
        gunlukHedefDk: hedef is int && hedef > 0 && hedef <= 1440 ? hedef : taban.gunlukHedefDk,
      );
    } on FormatException {
      return taban;
    }
  }
}
