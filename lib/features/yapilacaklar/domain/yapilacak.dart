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

  bool get acik => durum == YapilacakDurumu.acik;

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

/// Koç bağlamı: açık yapılacaklar (en çok [sinir]).
String yapilacakOzeti(Iterable<Yapilacak> l, DateTime simdi, {int sinir = 30}) {
  final acik = yapilacakSirala(l.where((y) => y.acik), simdi).take(sinir).toList();
  if (acik.isEmpty) return 'Açık yapılacak yok.';
  return [
    for (final y in acik)
      '- [${y.id}] ${y.tur.ad}: ${y.baslik}${y.ders == null ? '' : ' (${y.ders})'}'
          '${y.sonTarih == null ? '' : ', son ${_tarih(y.sonTarih!)}'}${y.gecikmis(simdi) ? ' GECİKTİ' : ''}',
  ].join('\n');
}
