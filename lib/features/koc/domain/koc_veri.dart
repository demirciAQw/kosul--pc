/// Koçun gördüğü veri (saf Dart). Okuyucu (`data/koc_veri_okuyucu.dart`) doldurur;
/// özet ve ilişki bu modelden hesaplanır. Gizli kayıtlar buraya HİÇ girmez.
library;

/// Tamamlanmış çalışma oturumu.
class OturumOzu {
  const OturumOzu({required this.basla, required this.dakika});
  final DateTime basla;
  final int dakika;
}

/// Soru kartı özeti: durum `wrong | blank | correct`.
class SoruOzu {
  const SoruOzu({required this.durum, required this.ders, this.konu, this.neden, required this.tarih});
  final String durum;
  final String ders;
  final String? konu;
  final String? neden;
  final DateTime tarih;
  bool get hata => durum != 'correct';
}

/// Deneme: net = doğru - yanlış / 4.
class DenemeOzu {
  const DenemeOzu({required this.baslik, required this.tarih, required this.dogru, required this.yanlis, required this.bos});
  final String baslik;
  final DateTime tarih;
  final int dogru;
  final int yanlis;
  final int bos;
  double get net => dogru - yanlis / 4;
}

/// Sürmekte olan plan.
class PlanOzu {
  const PlanOzu({required this.baslik, required this.bitis, required this.gorevToplam, required this.gorevBitti});
  final String baslik;
  final DateTime bitis;
  final int gorevToplam;
  final int gorevBitti;
}

/// Anlık not özeti: metin YOK, yalnız ruh hali (1..5) ve tarih.
class AnlikOzu {
  const AnlikOzu({required this.tarih, this.mood});
  final DateTime tarih;
  final int? mood;
}

/// Bir gecenin uykusu: [gun] uyanılan gün (saat 00:00).
class UykuGecesi {
  const UykuGecesi({required this.gun, required this.dakika});
  final DateTime gun;
  final int dakika;
}

class KocVeri {
  const KocVeri({
    required this.simdi,
    this.oturumlar = const [],
    this.sorular = const [],
    this.denemeler = const [],
    this.planlar = const [],
    this.anlikNotlar = const [],
    this.uyku,
  });

  final DateTime simdi;
  final List<OturumOzu> oturumlar;
  final List<SoruOzu> sorular;
  final List<DenemeOzu> denemeler;
  final List<PlanOzu> planlar;
  final List<AnlikOzu> anlikNotlar;

  /// null = uyku bu veriye dahil DEĞİL (ayar kapalı ya da CLI/MCP); özette hiç geçmez.
  final List<UykuGecesi>? uyku;
}

DateTime gunBasi(DateTime t) => DateTime(t.year, t.month, t.day);

/// 'YYYY-AA-GG' (yerel gün).
String gunAnahtari(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
