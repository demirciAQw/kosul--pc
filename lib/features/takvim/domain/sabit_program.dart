/// Eski "Haftalık sabit programım" metnini takvime taşır (saf Dart). Metin serbest yazıldığı için
/// yalnız günü ve saati AÇIK olan satır taşınır; okunamayan satır kaybolmaz, öğrenciye gösterilir.
library;

import 'takvim.dart';

class SabitProgramKalemi {
  const SabitProgramKalemi({required this.tur, required this.baslik, required this.gunler, required this.bas, required this.bit});
  final TakvimTuru tur;
  final String baslik;
  final int gunler;
  final int bas;
  final int bit;
}

typedef SabitProgram = ({List<SabitProgramKalemi> kalemler, List<String> okunamayan});

String _kucuk(String s) => s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

const _gunler = <String, int>{
  'pazartesi': 1, 'pzt': 1, 'pts': 1,
  'salı': 2, 'sali': 2, 'sal': 2,
  'çarşamba': 3, 'carsamba': 3, 'çarş': 3, 'çar': 3, 'car': 3,
  'perşembe': 4, 'persembe': 4, 'perş': 4, 'per': 4,
  'cumartesi': 6, 'cmt': 6, 'cts': 6,
  'cuma': 5, 'cum': 5,
  'pazar': 7, 'paz': 7,
};

final _kelime = RegExp(r'[a-zçğıöşü]+');
/// İki saat ayrı ayrı yazılmış olmalı: tek saat ("23:00") ikiye bölünüp uydurma aralık olmaz.
final _saatler = RegExp(r"(?<!\d[:.]?)(\d{1,2})(?:[:.](\d{2}))?\s*(?:'|’)?\s*(?:den|dan|ten|tan)?\s*(?:-|ile|arası|→)?\s*(?<!\d[:.]?)(\d{1,2})(?:[:.](\d{2}))?(?!\d|[:.]\d)(?:\s*(?:'|’)?\s*(?:e|a|ye|ya)\b)?(?:\s*(?:kadar|arası))?");

/// Satırdaki günler; yoksa 0. "pzt-cum" aralık, "salı ve perşembe" liste.
int _satirGunleri(String s, void Function(int bas, int son) kullan) {
  for (final (k, m) in const [('hafta içi', haftaIci), ('haftaiçi', haftaIci), ('hafta sonu', haftaSonu), ('haftasonu', haftaSonu), ('her gün', herGun), ('hergün', herGun)]) {
    final i = s.indexOf(k);
    if (i >= 0) {
      kullan(i, i + k.length);
      return m;
    }
  }
  var maske = 0;
  int? onceki;
  var oncekiSon = 0;
  for (final m in _kelime.allMatches(s)) {
    final g = _gunler[m[0]!];
    if (g == null) continue;
    if (onceki != null && RegExp(r'^\s*-\s*$').hasMatch(s.substring(oncekiSon, m.start))) {
      for (var x = onceki; x != g; x = x % 7 + 1) {
        maske |= 1 << (x - 1);
      }
    }
    maske |= 1 << (g - 1);
    onceki = g;
    oncekiSon = m.end;
    kullan(m.start, m.end);
  }
  return maske;
}

TakvimTuru _tur(String s) {
  if (s.contains('etüt') || s.contains('etüd')) return TakvimTuru.etut;
  if (s.contains('uyku') || s.contains('uyu')) return TakvimTuru.uyku;
  if (s.contains('yemek') || s.contains('kahvaltı')) return TakvimTuru.yemek;
  if (s.contains('yurt')) return TakvimTuru.yurt;
  if (s.contains('çarşı')) return TakvimTuru.carsi;
  if (RegExp('okul|ders|kurs|matematik|fizik|kimya|biyoloji|türkçe|geometri|tarih|edebiyat').hasMatch(s)) return TakvimTuru.ders;
  return TakvimTuru.diger;
}

SabitProgram sabitProgramCoz(String metin) {
  final kalemler = <SabitProgramKalemi>[];
  final okunamayan = <String>[];
  var baslikGunleri = 0; // "Pazartesi:" gibi başlık satırından kalan günler
  for (final ham in metin.split(RegExp(r'[\n;]'))) {
    final satir = ham.trim();
    if (satir.isEmpty) continue;
    final s = _kucuk(satir).replaceAll(RegExp('[–—]'), '-');
    final silinen = <(int, int)>[];
    var gunler = _satirGunleri(s, (b, e) => silinen.add((b, e)));
    final araliklar = <(int, int)>[];
    var bozuk = false;
    int? oncekiSon;
    for (final m in _saatler.allMatches(s)) {
      // İki çıplak sayı ("2 3") saat değildir: en az birinde dakika ya da arada tire olmalı.
      if (m[2] == null && m[4] == null && !m[0]!.contains('-')) {
        bozuk = true;
        continue;
      }
      final b = saatCoz('${m[1]}${m[2] == null ? '' : ':${m[2]}'}'), e = saatCoz('${m[3]}${m[4] == null ? '' : ':${m[4]}'}');
      if (b == null || e == null || b >= 1440 || b == e) {
        bozuk = true;
        continue;
      }
      // "Pzt 2-3" gece ikiyi mi öğleden sonrayı mı anlatıyor belli değil.
      if (m[2] == null && m[4] == null && b < 6 * 60) bozuk = true;
      // Aralıkların arasında başka söz varsa ("08:30-15:10 okul 17:00-19:00 etüt") satır iki ayrı iştir.
      if (oncekiSon != null && !RegExp(r'^[\s,.&+/]*(?:ve)?[\s,.&+/]*$').hasMatch(s.substring(oncekiSon, m.start))) bozuk = true;
      oncekiSon = m.end;
      araliklar.add((b, e));
      silinen.add((m.start, m.end));
    }
    var kalan = s;
    for (final (b, e) in silinen) {
      kalan = kalan.replaceRange(b, e, ' ' * (e - b));
    }
    final artik = kalan.replaceAll(RegExp(r'\b(ve|ile|arası|günleri|günü|saat|saatleri)\b'), ' ');
    final adVar = _kelime.hasMatch(artik);
    if (araliklar.isEmpty) {
      if (gunler != 0 && !adVar && !bozuk && !RegExp(r'\d').hasMatch(artik)) {
        baslikGunleri = gunler;
      } else {
        okunamayan.add(satir);
      }
      continue;
    }
    if (gunler == 0) gunler = baslikGunleri;
    if (gunler == 0 || bozuk || RegExp(r'\d').hasMatch(kalan)) {
      okunamayan.add(satir);
      continue;
    }
    final tur = _tur(kalan);
    // Başlık özgün yazımdan alınır (büyük harfler kalsın).
    var baslik = satir.length == s.length ? satir : s;
    for (final (b, e) in silinen) {
      baslik = baslik.replaceRange(b, e, ' ' * (e - b));
    }
    baslik = baslik.replaceAll(RegExp(r'\b(ve|günleri|günü|saatleri)\b'), ' ').replaceAll(RegExp(r'[:\-–—,.()]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (baslik.isEmpty) baslik = tur.ad;
    baslik = baslik[0] == 'i' ? 'İ${baslik.substring(1)}' : '${baslik[0].toUpperCase()}${baslik.substring(1)}';
    for (final (b, e) in araliklar) {
      kalemler.add(SabitProgramKalemi(tur: tur, baslik: baslik, gunler: gunler, bas: b, bit: e));
    }
  }
  return (kalemler: kalemler, okunamayan: okunamayan);
}

/// Takvimde o gün aynı türden, saati çakışan bir kalem varsa o gün düşer (takvim daha ayrıntılı ve
/// daha yeni). [eklenecek] null: bütün günleri düştü. [kalan]: çakıştığı için eklenmeyen ama
/// takvimde AYNISI da olmayan günler; bunlar öğrenciye gösterilir.
({SabitProgramKalemi? eklenecek, SabitProgramKalemi? kalan}) cakismaAyir(SabitProgramKalemi k, List<TakvimKalemi> takvim) {
  var gunler = 0, kalan = 0;
  final son = k.bit <= k.bas ? k.bit + 1440 : k.bit;
  for (final g in maskeGunleri(k.gunler)) {
    int tSon(TakvimKalemi t) => t.geceyiGecer ? t.bitisDk + 1440 : t.bitisDk;
    final cakisan = [for (final t in takvim) if (t.tur == k.tur && t.gunde(g) && t.baslangicDk < son && k.bas < tSon(t)) t];
    if (cakisan.isEmpty) {
      gunler |= 1 << (g - 1);
    } else if (k.tur != TakvimTuru.ders &&
        !cakisan.any((t) => t.baslangicDk <= k.bas && tSon(t) >= son && (k.tur != TakvimTuru.diger || _kucuk(t.baslik) == _kucuk(k.baslik)))) {
      // Okul bloğu takvimdeki tek tek derslerin özetidir; öbür türlerde fark kaybolmasın.
      kalan |= 1 << (g - 1);
    }
  }
  SabitProgramKalemi? kalem(int m) => m == 0 ? null : SabitProgramKalemi(tur: k.tur, baslik: k.baslik, gunler: m, bas: k.bas, bit: k.bit);
  return (eklenecek: kalem(gunler), kalan: kalem(kalan));
}

/// Yapay zekâ raporuna giren haftalık program: takvimden, her zaman güncel.
String takvimRaporMetni(Iterable<TakvimKalemi> kalemler) => ([
      for (final k in kalemler)
        if (k.tur == TakvimTuru.ders || k.tur == TakvimTuru.etut || k.tur == TakvimTuru.uyku || k.tur == TakvimTuru.yer) k,
    ]..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk)))
        .map((k) => '- ${gunlerMetni(k.gunler)} ${k.saatAraligi} ${k.baslik}')
        .join('\n');
