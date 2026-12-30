/// Çalışma saatleri (saf Dart): takvimdeki etütlerin gün gün hâli ve tek seferlik çalışmalar. Her
/// birinde ne yapılacağı ([CalismaSaati.ne]) ve ne olduğu ([CalismaSaati.durum]) vardır.
library;

import 'takvim.dart';

enum PlanDurumu {
  planli('planli', 'planlı'),
  tamam('tamam', 'tamamladı'),
  yarim('yarim', 'yarım kaldı'),
  yapilmadi('yapilmadi', 'yapmadı');

  const PlanDurumu(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static PlanDurumu? coz(String? a) {
    for (final d in values) {
      if (d.anahtar == a) return d;
    }
    return null;
  }
}

/// `oturum_planlari` satırı. [takvimId] doluysa o etüdün [gun] günkü hâlidir.
class OturumPlani {
  const OturumPlani({
    required this.id,
    required this.gun,
    required this.baslangicDk,
    required this.bitisDk,
    this.takvimId,
    this.ne = '',
    this.ders,
    this.kitapId,
    this.durum = PlanDurumu.planli,
    this.sonuc,
    this.kaynak = 'ben',
  });
  final String id;

  /// YYYY-AA-GG.
  final String gun;
  final int baslangicDk;
  final int bitisDk;
  final String? takvimId;
  final String ne;
  final String? ders;
  final String? kitapId;
  final PlanDurumu durum;
  final String? sonuc;
  final String kaynak;
}

/// Bir çalışma saatinin belirli bir gündeki hâli.
class CalismaSaati {
  const CalismaSaati({required this.bas, required this.bit, required this.baslik, this.takvimId, this.plan});
  final DateTime bas;
  final DateTime bit;

  /// Etüdün adı ("Akşam etüdü 1"); tek seferlik çalışmada "Çalışma".
  final String baslik;
  final String? takvimId;
  final OturumPlani? plan;

  String get gun => gunAnahtariYaz(bas);
  String get ne => plan?.ne ?? '';
  PlanDurumu get durum => plan?.durum ?? PlanDurumu.planli;

  /// Aynı saat her hesapta aynı anahtarı alır (alarm ve soru tekrarını önler).
  String get anahtar => takvimId == null ? 'plan:${plan!.id}' : 'etut:$takvimId:$gun';

  String get saatler => '${saatMetni(bas.hour * 60 + bas.minute)}–${saatMetni(bit.hour * 60 + bit.minute)}';
}

String gunAnahtariYaz(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

DateTime _an(DateTime gun, int dk) => DateTime(gun.year, gun.month, gun.day, dk ~/ 60, dk % 60);

/// [bas] gününden başlayarak [gunSayisi] günün çalışma saatleri, zaman sırasıyla.
List<CalismaSaati> calismaSaatleri(Iterable<TakvimKalemi> takvim, Iterable<OturumPlani> planlar, DateTime bas, {int gunSayisi = 1}) {
  final out = <CalismaSaati>[];
  for (var i = 0; i < gunSayisi; i++) {
    final gun = DateTime(bas.year, bas.month, bas.day + i);
    final g = gunAnahtariYaz(gun);
    final gunun = [for (final p in planlar) if (p.gun == g) p];
    for (final k in takvim) {
      if (k.tur != TakvimTuru.etut || !k.gunde(gun.weekday)) continue;
      out.add(CalismaSaati(
        bas: _an(gun, k.baslangicDk),
        bit: _an(gun, k.baslangicDk + k.sureDk),
        baslik: k.baslik,
        takvimId: k.id,
        plan: gunun.where((p) => p.takvimId == k.id).firstOrNull,
      ));
    }
    for (final p in gunun) {
      if (p.takvimId != null) continue;
      out.add(CalismaSaati(bas: _an(gun, p.baslangicDk), bit: _an(gun, p.bitisDk <= p.baslangicDk ? p.bitisDk + 1440 : p.bitisDk), baslik: 'Çalışma', plan: p));
    }
  }
  return out..sort((a, b) => a.bas.compareTo(b.bas));
}

/// Okuldan çıkış: o günün ilk ders bloğunun sonu. Aradaki boşluk [ara] dakikayı geçerse (akşam
/// dershanesi) blok biter. Öğleden sonra başlayan ilk ders okul sayılmaz; yalnız DYK ya da kurs olan gün de
/// okul günü değildir. Ders yoksa null.
DateTime? okulCikisi(Iterable<TakvimKalemi> takvim, DateTime gun, {int ara = 100}) {
  final dersler = [for (final k in takvim) if (k.tur == TakvimTuru.ders && k.gunde(gun.weekday) && !k.geceyiGecer) k]..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk));
  if (dersler.every(kursMu) || dersler.first.baslangicDk >= 13 * 60) return null;
  var son = dersler.first.bitisDk;
  for (final k in dersler.skip(1)) {
    if (k.baslangicDk - son > ara) break;
    if (k.bitisDk > son) son = k.bitisDk;
  }
  return _an(gun, son);
}

/// Programda okul dersi varsa [okulCikisi]; hiç yoksa hafta içi için varsayılan çıkış: koç program
/// girilmeden de sorabilsin.
const varsayilanOkulCikisi = 16 * 60;
DateTime? okulBitisi(Iterable<TakvimKalemi> takvim, DateTime gun) {
  final c = okulCikisi(takvim, gun);
  if (c != null || gun.weekday > 5) return c;
  return takvim.any((k) => k.tur == TakvimTuru.ders && !kursMu(k)) ? null : _an(gun, varsayilanOkulCikisi);
}

/// Aradaki en çok bu kadar dakika boşluk meşguliyeti bölmez: dersler ve DYK arasında (öğle arası dahil)
/// ve öbür sessiz kalemler (etüt, yemek) arasında.
const dersArasi = 100;
const kisaAra = 20;

/// [t] anını kapsayan kesintisiz meşguliyetin (ders, DYK, etüt, yemek, uyku; aradaki teneffüsler dahil)
/// bitişi; boşsa null. [varsayilanOkul]: program girilmemiş hafta içi günde okul 08:00'den [varsayilanOkulCikisi]na
/// kadar sayılır.
/// Koçtan hiçbir mesaj bu aralığa düşmez.
DateTime? mesgulBitisi(Iterable<TakvimKalemi> takvim, DateTime t, {bool varsayilanOkul = true}) {
  final l = <({DateTime bas, DateTime bit, bool ders})>[
    for (var g = -1; g <= 1; g++)
      if (DateTime(t.year, t.month, t.day + g) case final gun)
        for (final k in takvim)
          if (k.tur.sessiz && k.gunde(gun.weekday)) (bas: _an(gun, k.baslangicDk), bit: _an(gun, k.baslangicDk + k.sureDk), ders: k.tur == TakvimTuru.ders),
    if (varsayilanOkul && t.weekday <= 5 && !takvim.any((k) => k.tur == TakvimTuru.ders && !kursMu(k))) (bas: _an(t, 8 * 60), bit: _an(t, varsayilanOkulCikisi), ders: true),
  ]..sort((a, b) => a.bas.compareTo(b.bas));
  DateTime? bas, bit;
  var ders = false;
  for (final k in l) {
    final surer = bit != null && k.bas.difference(bit).inMinutes <= (ders && k.ders ? dersArasi : kisaAra);
    if (!surer) {
      if (bit != null && !t.isBefore(bas!) && t.isBefore(bit)) return bit;
      if (k.bas.isAfter(t)) return null;
      bas = k.bas;
      bit = k.bit;
      ders = k.ders;
    } else if (k.bit.isAfter(bit)) {
      bit = k.bit;
      ders = k.ders;
    }
  }
  return bit != null && !t.isBefore(bas!) && t.isBefore(bit) ? bit : null;
}

/// Ders ya da DYK sürüyor mu.
bool dersteMi(Iterable<TakvimKalemi> takvim, DateTime t) => takvim.any((k) => k.tur == TakvimTuru.ders && k.kapsar(t));

/// Etütten çıkışlar: ardından [kisaAra] içinde yenisi başlamayan çalışma saatleri. Art arda etütlerin
/// sorusu yalnız sonuncusunda sorulur.
List<CalismaSaati> etutCikislari(List<CalismaSaati> l) => [
      for (final c in l)
        if (!l.any((x) => !identical(x, c) && x.bit.isAfter(c.bit) && x.bas.difference(c.bit).inMinutes <= kisaAra)) c,
    ];

/// [son] ile biten etüt sırası, baştan sona ([son] dahil).
List<CalismaSaati> etutBlogu(List<CalismaSaati> l, CalismaSaati son) {
  final blok = [son];
  for (final c in l.reversed) {
    if (c.bas.isBefore(blok.first.bas) && blok.first.bas.difference(c.bit).inMinutes <= kisaAra) blok.insert(0, c);
  }
  return blok;
}

/// Günün ders programı satırı.
class DersSatiri {
  const DersSatiri({required this.ders, required this.saatler, required this.bitisDk, required this.kurs});
  final String ders;

  /// "08:30, 09:20": aynı ders bir gün içinde bir satırdır.
  final String saatler;
  final int bitisDk;
  final bool kurs;
}

final _genelDers = RegExp(r'^\s*(okul|ders|dersler|okul saatleri|)\s*$', caseSensitive: false);

/// O günün dersleri program sırasıyla: önce okul, sonra DYK ve kurs. "Okul" gibi genel kalemler girmez.
List<DersSatiri> gununDersleri(Iterable<TakvimKalemi> takvim, DateTime gun) {
  final out = <(String, bool), DersSatiri>{};
  for (final k in gununKalemleri(takvim, gun)) {
    if (k.tur != TakvimTuru.ders) continue;
    final kurs = kursMu(k);
    final ad = kurs ? kursDersi(k.baslik) : k.baslik.trim();
    if (_genelDers.hasMatch(ad)) continue;
    final eski = out[(ad, kurs)];
    out[(ad, kurs)] = DersSatiri(ders: ad, saatler: [if (eski != null) eski.saatler, saatMetni(k.baslangicDk)].join(', '), bitisDk: k.bitisDk, kurs: kurs);
  }
  final l = out.values.toList();
  return [...l.where((d) => !d.kurs), ...l.where((d) => d.kurs)];
}

/// Son DYK ya da kurs dersinin bitişi. O gün yoksa null.
DateTime? kursBitisi(Iterable<TakvimKalemi> takvim, DateTime gun) {
  final l = [for (final k in gununKalemleri(takvim, gun)) if (kursMu(k) && !k.geceyiGecer) k.bitisDk]..sort();
  return l.isEmpty ? null : _an(gun, l.last);
}

/// O gün okulda olan derslerin adları (yinelenenler bir kez), saat sırasıyla.
List<String> okulDersleri(Iterable<TakvimKalemi> takvim, DateTime gun) {
  final son = okulCikisi(takvim, gun);
  if (son == null) return const [];
  final sonDk = son.hour * 60 + son.minute;
  final genel = RegExp(r'^\s*(okul|ders|dersler|okul saatleri)\s*$', caseSensitive: false);
  return {
    for (final k in gununKalemleri(takvim, gun))
      if (k.tur == TakvimTuru.ders && k.bitisDk <= sonDk && !genel.hasMatch(k.baslik)) k.baslik,
  }.toList();
}

/// Koç bağlamı: bugünün geçmiş ve gelecek, yarının çalışma saatleri. [kimlik]: kısa kimlik yazımı.
String calismaSaatiOzeti(List<CalismaSaati> l, DateTime simdi, {String Function(String)? kimlik}) {
  if (l.isEmpty) return '';
  final k = kimlik ?? (s) => s;
  return [
    for (final c in l)
      '- [${k(c.takvimId ?? c.plan!.id)}] ${gunKisaAdlari[c.bas.weekday - 1]} ${c.gun} ${c.saatler} ${c.baslik}: '
          '${c.ne.isEmpty ? 'NE YAPILACAĞI BELLİ DEĞİL' : c.ne}${c.plan?.ders == null ? '' : ' (${c.plan!.ders})'}'
          '${!c.bit.isAfter(simdi) ? (c.durum == PlanDurumu.planli ? ' · SONUCU BELLİ DEĞİL' : ' · öğrenci: ${c.durum.ad}${c.plan?.sonuc == null ? '' : ', ${c.plan!.sonuc}'}') : ''}',
  ].join('\n');
}
