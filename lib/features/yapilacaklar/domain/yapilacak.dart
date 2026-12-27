/// Yapılacaklar ve ödevler. Saf Dart. Satır silinmez: durum `bitti` ya da `iptal` olur.
library;

enum YapilacakTuru {
  odev('odev', 'Ödev'),
  eksikBilgi('eksik_bilgi', 'Bilgi eksik'),
  gorev('gorev', 'Görev');

  const YapilacakTuru(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static YapilacakTuru coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return YapilacakTuru.gorev;
  }
}

enum YapilacakDurumu {
  acik('acik'),
  bitti('bitti'),
  iptal('iptal');

  const YapilacakDurumu(this.anahtar);
  final String anahtar;

  static YapilacakDurumu coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return YapilacakDurumu.acik;
  }
}

class Yapilacak {
  const Yapilacak({
    required this.id,
    required this.baslik,
    required this.tur,
    required this.durum,
    required this.createdAt,
    this.ders,
    this.sonTarih,
    this.hatirlat,
    this.kaynak = 'ben',
    this.notMetni,
    this.bagliTablo,
    this.bagliId,
    this.bittiAt,
    this.baslangic,
    this.herGun = false,
    this.bitenGunler = const {},
    this.otomatikHatirlat = true,
  });

  final String id;
  final String baslik;
  final YapilacakTuru tur;
  final YapilacakDurumu durum;
  final DateTime createdAt;
  final String? ders;
  final DateTime? sonTarih;
  final DateTime? hatirlat;
  final String kaynak;
  final String? notMetni;
  final String? bagliTablo;
  final String? bagliId;
  final DateTime? bittiAt;

  /// Ne zaman başlanacak (uzun ödev, proje). Null: hemen.
  final DateTime? baslangic;

  /// Bitişe kadar her gün yapılacak iş ("her gün 20 paragraf"). Kutusu o günü işaretler.
  final bool herGun;

  /// [herGun] işte yapılan günler (YYYY-AA-GG).
  final Set<String> bitenGunler;

  /// Hatırlatmalar tarihlere göre kendiliğinden kurulur ([yapilacakHatirlatmalari]).
  final bool otomatikHatirlat;

  bool get acik => durum == YapilacakDurumu.acik;

  /// Başlangıcı gelmemiş iş "bugünün işi" değildir.
  bool basladi(DateTime simdi) {
    final b = baslangic;
    return b == null || !DateTime(simdi.year, simdi.month, simdi.day).isBefore(DateTime(b.year, b.month, b.day));
  }

  /// Kutusu bugün dolu mu: her günkü işte bugünün işareti, öbüründe işin bitmesi.
  bool isaretli(DateTime simdi) => herGun ? bitenGunler.contains(_tarih(simdi)) || durum == YapilacakDurumu.bitti : durum == YapilacakDurumu.bitti;

  /// Bitişe kalan gün (bugün bitiyorsa 0, geçtiyse eksi). Bitiş yoksa null.
  int? kalanGun(DateTime simdi) {
    final s = sonTarih;
    return s == null ? null : DateTime.utc(s.year, s.month, s.day).difference(DateTime.utc(simdi.year, simdi.month, simdi.day)).inDays;
  }

  /// Son tarih geçti mi (günün sonuna kadar geçmiş sayılmaz).
  bool gecikmis(DateTime simdi) {
    final s = sonTarih;
    if (!acik || s == null) return false;
    return !simdi.isBefore(DateTime(s.year, s.month, s.day + 1));
  }
}

/// Açıklar önce; gecikenler en üstte; sonra son tarihe göre (tarihsizler sonda); sonra eklenme.
List<Yapilacak> yapilacakSirala(Iterable<Yapilacak> l, DateTime simdi) {
  int puan(Yapilacak y) => !y.acik ? 3 : (y.gecikmis(simdi) ? 0 : (y.sonTarih == null ? 2 : 1));
  return l.toList()
    ..sort((a, b) {
      final p = puan(a).compareTo(puan(b));
      if (p != 0) return p;
      final sa = a.sonTarih, sb = b.sonTarih;
      if (sa != null && sb != null && sa != sb) return sa.compareTo(sb);
      return a.createdAt.compareTo(b.createdAt);
    });
}

String _tarih(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Koç bağlamı: açık yapılacaklar (en çok [sinir]). [kimlik]: kısa kimlik yazımı.
String yapilacakOzeti(Iterable<Yapilacak> l, DateTime simdi, {int sinir = 30, String Function(String)? kimlik}) {
  final acik = yapilacakSirala(l.where((y) => y.acik), simdi).take(sinir).toList();
  if (acik.isEmpty) return 'Açık yapılacak yok.';
  final k = kimlik ?? (s) => s;
  return [
    for (final y in acik)
      '- [${k(y.id)}] ${y.tur.ad}: ${y.baslik}${y.ders == null ? '' : ' (${y.ders})'}'
          '${y.herGun ? ', her gün${y.isaretli(simdi) ? ' (bugün yaptı)' : ' (bugün yapmadı)'}, ${y.bitenGunler.length} gün yapıldı' : ''}'
          '${y.baslangic == null ? '' : ', başlangıç ${_tarih(y.baslangic!)}${y.basladi(simdi) ? '' : ' (daha başlamadı)'}'}'
          '${y.sonTarih == null ? '' : ', son ${_tarih(y.sonTarih!)}'}${y.gecikmis(simdi) ? ' GECİKTİ' : ''}',
  ].join('\n');
}

/// Bir iş hatırlatması: günü ve metni.
class YapilacakHatirlatma {
  const YapilacakHatirlatma(this.zaman, this.id, this.metin);
  final DateTime zaman;
  final String id;
  final String metin;
}

/// Bitişine bu kadar gün kala hatırlatılır (uzun ödevde ayrıca haftada bir).
const hatirlatmaGunleri = {0, 1, 3, 7};

/// Önümüzdeki [gun] günün hatırlatmaları: başlangıç günü, bitişe 7, 3, 1 ve 0 gün kala, uzun ödevde
/// haftada bir, geciktiyse ertesi gün; her günkü işte her gün. Öğrencinin elle seçtiği tek saat
/// ([Yapilacak.hatirlat]) olduğu gibi kurulur. [saatDk]: gün içi saat.
List<YapilacakHatirlatma> yapilacakHatirlatmalari(Iterable<Yapilacak> l, DateTime simdi, {required int saatDk, int gun = 30}) {
  final out = <YapilacakHatirlatma>[];
  for (final y in l) {
    if (!y.acik) continue;
    final elle = y.hatirlat;
    if (elle != null && elle.isAfter(simdi)) out.add(YapilacakHatirlatma(elle, y.id, y.baslik));
    if (!y.otomatikHatirlat || y.tur == YapilacakTuru.eksikBilgi) continue;
    final bas = y.baslangic, son = y.sonTarih;
    if (son == null && bas == null && !y.herGun) continue;
    for (var i = 0; i <= gun; i++) {
      final g = DateTime(simdi.year, simdi.month, simdi.day + i);
      final zaman = DateTime(g.year, g.month, g.day, saatDk ~/ 60, saatDk % 60);
      if (!zaman.isAfter(simdi) || !y.basladi(g)) continue;
      final kalan = y.kalanGun(g);
      final basla = bas != null && bas.year == g.year && bas.month == g.month && bas.day == g.day;
      final String? ek;
      if (y.herGun) {
        ek = kalan != null && kalan < 0 || y.isaretli(g) ? null : kalan == null ? 'bugünkü kısmı' : kalan == 0 ? 'son gün' : 'bugünkü kısmı, bitişe $kalan gün';
      } else if (basla && kalan != 0) {
        ek = kalan == null ? 'bugün başlıyor' : 'bugün başlıyor, bitişe $kalan gün';
      } else if (kalan == null) {
        ek = null;
      } else if (hatirlatmaGunleri.contains(kalan)) {
        ek = kalan == 0 ? 'bugün son gün' : kalan == 1 ? 'yarın son gün' : 'bitişe $kalan gün';
      } else if (kalan > 7 && kalan % 7 == 0) {
        ek = 'bitişe $kalan gün';
      } else if (kalan == -1) {
        ek = 'süresi dün doldu';
      } else {
        ek = null;
      }
      if (ek != null) out.add(YapilacakHatirlatma(zaman, y.id, '${y.baslik}: $ek'));
    }
  }
  return out..sort((a, b) => a.zaman.compareTo(b.zaman));
}

/// Aynı ana düşen hatırlatmalar tek bildirimde toplanır: (zaman, başlık, metin).
List<(DateTime, String, String)> hatirlatmaBildirimleri(List<YapilacakHatirlatma> l) {
  final gruplar = <DateTime, List<YapilacakHatirlatma>>{};
  for (final h in l) {
    gruplar.putIfAbsent(h.zaman, () => []).add(h);
  }
  return [
    for (final e in gruplar.entries)
      (
        e.key,
        e.value.length == 1 ? 'Ödev ve görev' : 'Ödev ve görev (${e.value.length})',
        e.value.take(5).map((h) => h.metin).join(e.value.length == 1 ? '' : '\n'),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}
