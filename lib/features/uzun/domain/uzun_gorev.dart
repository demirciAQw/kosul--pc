/// Uzun vadeli görevler (saf Dart): haftalar, aylar süren iş. Her birinin durumu, sıradaki adımı, son
/// günü ve gelişme notları vardır; koç takip eder. Günlük ödev ve görevler `yapilacaklar`dadır.
library;

import '../../yapilacaklar/domain/yapilacak.dart';

enum UzunDurum {
  suruyor('suruyor', 'Sürüyor'),
  bekliyor('bekliyor', 'Bekliyor'),
  bitti('bitti', 'Bitti'),
  iptal('iptal', 'Kaldırıldı');

  const UzunDurum(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static UzunDurum? coz(String? a) => values.where((d) => d.anahtar == a).firstOrNull;
}

class UzunAdim {
  const UzunAdim(this.metin, {this.bitti});
  final String metin;

  /// Bittiği an; null: daha bitmedi.
  final DateTime? bitti;
}

class UzunGelisme {
  const UzunGelisme(this.zaman, this.metin);
  final DateTime zaman;
  final String metin;
}

class UzunGorev {
  const UzunGorev({
    required this.id,
    required this.baslik,
    required this.createdAt,
    this.ders,
    this.durum = UzunDurum.suruyor,
    this.bekledigi = '',
    this.sonTarih,
    this.adimlar = const [],
    this.gelismeler = const [],
    this.kaynak = 'ben',
    this.bittiAt,
  });
  final String id;
  final String baslik;
  final DateTime createdAt;
  final String? ders;
  final UzunDurum durum;

  /// [UzunDurum.bekliyor] iken neyi beklediği ("öğretmenden föy").
  final String bekledigi;
  final DateTime? sonTarih;
  final List<UzunAdim> adimlar;

  /// Eskiden yeniye.
  final List<UzunGelisme> gelismeler;
  final String kaynak;
  final DateTime? bittiAt;

  bool get acik => durum == UzunDurum.suruyor || durum == UzunDurum.bekliyor;

  /// İlk bitmemiş adımın sırası; hepsi bittiyse ya da adım yoksa null.
  int? get siradaki {
    final i = adimlar.indexWhere((a) => a.bitti == null);
    return i < 0 ? null : i;
  }

  int get biten => adimlar.where((a) => a.bitti != null).length;

  /// Son ilerleme: biten adım ya da gelişme notu; hiç yoksa eklendiği an.
  DateTime get sonHareket => [
        createdAt,
        for (final a in adimlar) if (a.bitti != null) a.bitti!,
        for (final g in gelismeler) g.zaman,
      ].reduce((a, b) => a.isAfter(b) ? a : b);

  int? kalanGun(DateTime simdi) {
    final s = sonTarih;
    return s == null ? null : DateTime.utc(s.year, s.month, s.day).difference(DateTime.utc(simdi.year, simdi.month, simdi.day)).inDays;
  }

  /// Kaç gündür ilerleme yok.
  int durgunGun(DateTime simdi) {
    final h = sonHareket;
    return DateTime.utc(simdi.year, simdi.month, simdi.day).difference(DateTime.utc(h.year, h.month, h.day)).inDays;
  }
}

/// Sürenler önce, sonra bekleyenler, sonra bitenler; içinde son günü yakın olan üstte.
List<UzunGorev> uzunSirala(Iterable<UzunGorev> l) => l.toList()
  ..sort((a, b) {
    final d = a.durum.index.compareTo(b.durum.index);
    if (d != 0) return d;
    final sa = a.sonTarih, sb = b.sonTarih;
    if (sa != null && sb != null && sa != sb) return sa.compareTo(sb);
    if ((sa == null) != (sb == null)) return sa == null ? 1 : -1;
    final c = a.createdAt.compareTo(b.createdAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

/// Bu kadar gün ilerleme olmazsa koç sorar: son günü iki haftadan yakınsa üç, değilse yedi.
int uzunSoruAraligi(UzunGorev g, DateTime simdi) {
  final k = g.kalanGun(simdi);
  return k != null && k <= 14 ? 3 : 7;
}

bool uzunSorulur(UzunGorev g, DateTime simdi) => g.acik && g.durgunGun(simdi) >= uzunSoruAraligi(g, simdi);

String _tarih(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _kes(String s, int n) => s.length > n ? '${s.substring(0, n - 1)}…' : s;

/// Koçun bir görev için sorusu (telefonda yazılır, Claude'a istek gitmez).
String uzunSoruMetni(UzunGorev g) {
  final b = '"${_kes(g.baslik, 50)}"';
  final i = g.siradaki;
  if (g.durum == UzunDurum.bekliyor) return '$b için ${g.bekledigi.isEmpty ? 'bir şey' : '"${_kes(g.bekledigi, 60)}"'} bekliyordun. Geldi mi?';
  if (i == null) return g.adimlar.isEmpty ? '$b için ilk küçük adımı seçelim: bu hafta neyle başlarsın?' : '$b için bütün adımlar bitmiş. Tamam mı, yoksa eksik kalan var mı?';
  return '$b için sıradaki adım "${_kes(g.adimlar[i].metin, 60)}". Ne kadarı oldu, takıldığın bir yer var mı?';
}

/// Koç bağlamı: açık görevler, en çok [sinir]. Hiç yoksa boş (bölüm isteğe girmez).
String uzunGorevOzeti(Iterable<UzunGorev> l, DateTime simdi, {int sinir = 8}) {
  final acik = uzunSirala(l.where((g) => g.acik));
  return [
    for (final g in acik.take(sinir))
      () {
        final i = g.siradaki, k = g.kalanGun(simdi), son = g.gelismeler.lastOrNull;
        return '- [${g.id}] ${g.baslik}${g.ders == null ? '' : ' (${g.ders})'}'
            '${k == null ? '' : ', son ${_tarih(g.sonTarih!)}${k < 0 ? ' GEÇTİ' : ' ($k gün)'}'}'
            '${g.durum == UzunDurum.bekliyor ? ', BEKLİYOR${g.bekledigi.isEmpty ? '' : ': ${g.bekledigi}'}' : ''}'
            '${g.adimlar.isEmpty ? ', ADIMI YOK' : ', ${g.biten}/${g.adimlar.length} adım${i == null ? '' : ', sıradaki ${i + 1}. ${g.adimlar[i].metin}'}'}'
            ', son ilerleme ${g.durgunGun(simdi)} gün önce${son == null ? '' : ': ${_kes(son.metin, 80)}'}';
      }(),
    if (acik.length > sinir) '(${acik.length - sinir} görev daha)',
  ].join('\n');
}

/// Son günü olan görevler ödevlerle aynı hatırlatma düzenine girer (haftada bir, 7, 3, 1 gün kala, son gün).
List<Yapilacak> uzunHatirlatilacaklar(Iterable<UzunGorev> l) => [
      for (final g in l)
        if (g.acik && g.sonTarih != null)
          Yapilacak(
            id: g.id,
            baslik: _kes(g.baslik, 60),
            tur: YapilacakTuru.gorev,
            durum: YapilacakDurumu.acik,
            createdAt: g.createdAt,
            sonTarih: g.sonTarih,
          ),
    ];
