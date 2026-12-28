/// Haftalık takvim (arka plan planı): ders, uyku, etüt, yemek, yurt, çarşı izni ve
/// rutin yerler. Saf Dart. Bu PLANDIR; gerçekte ne olduğu (oturumlar, ekran süresi)
/// ayrı tutulur ve koçun gizli 24 saatlik çizelgesini besler.
library;

import '../../../core/text/turkish_text.dart';

/// Kalem türü. [sessiz]: bu saatlerde koç yazmaz (etütte telefon kullanımı uyarısı hariç).
enum TakvimTuru {
  ders('ders', 'Ders', true),
  etut('etut', 'Etüt', true),
  uyku('uyku', 'Uyku', true),
  yemek('yemek', 'Yemek', true),
  yurt('yurt', 'Yurt', false),
  carsi('carsi', 'Çarşı izni', false),
  yer('yer', 'Rutin yer', false),
  diger('diger', 'Diğer', false);

  const TakvimTuru(this.anahtar, this.ad, this.sessiz);
  final String anahtar;
  final String ad;
  final bool sessiz;

  static TakvimTuru coz(String? a) {
    for (final t in values) {
      if (t.anahtar == a) return t;
    }
    return TakvimTuru.diger;
  }
}

const gunAdlari = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const gunKisaAdlari = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

/// 1 = Pazartesi … 7 = Pazar (DateTime.weekday ile aynı).
int gunMaskesi(Iterable<int> gunler) {
  var m = 0;
  for (final g in gunler) {
    if (g >= 1 && g <= 7) m |= 1 << (g - 1);
  }
  return m;
}

List<int> maskeGunleri(int maske) => [for (var g = 1; g <= 7; g++) if (maske & (1 << (g - 1)) != 0) g];

const herGun = 0x7f;
const haftaIci = 0x1f;
const haftaSonu = 0x60;

String gunlerMetni(int maske) {
  final m = maske & herGun;
  if (m == herGun) return 'Her gün';
  if (m == haftaIci) return 'Hafta içi';
  if (m == haftaSonu) return 'Hafta sonu';
  return [for (final g in maskeGunleri(m)) gunKisaAdlari[g - 1]].join(', ');
}

String saatMetni(int dk) {
  final d = ((dk % 1440) + 1440) % 1440;
  return '${(d ~/ 60).toString().padLeft(2, '0')}:${(d % 60).toString().padLeft(2, '0')}';
}

/// "7:30", "07.30", "0730", "19" → dakika. Geçersizse null.
int? saatCoz(String metin) {
  final t = metin.trim().replaceAll('.', ':');
  final m = RegExp(r'^(\d{1,2})(?::?(\d{2}))?$').firstMatch(t);
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final mm = m.group(2) == null ? 0 : int.parse(m.group(2)!);
  if (h > 24 || mm > 59 || (h == 24 && mm > 0)) return null;
  return h * 60 + mm;
}

class TakvimKalemi {
  const TakvimKalemi({
    required this.id,
    required this.tur,
    required this.baslik,
    required this.gunler,
    required this.baslangicDk,
    required this.bitisDk,
    this.yer,
    this.kaynak = 'ben',
  });

  final String id;
  final TakvimTuru tur;
  final String baslik;
  final int gunler;
  final int baslangicDk;
  final int bitisDk;
  final String? yer;

  /// ben | koc | foto
  final String kaynak;

  /// Gece yarısını geçer mi (örn. uyku 23:00–07:00).
  bool get geceyiGecer => bitisDk <= baslangicDk;

  int get sureDk => geceyiGecer ? 1440 - baslangicDk + bitisDk : bitisDk - baslangicDk;

  bool gunde(int weekday) => gunler & (1 << (weekday - 1)) != 0;

  /// [t] anı bu kalemin içinde mi (gece yarısını geçen kalem dünden taşar).
  bool kapsar(DateTime t) {
    final dk = t.hour * 60 + t.minute;
    if (!geceyiGecer) return gunde(t.weekday) && dk >= baslangicDk && dk < bitisDk;
    if (gunde(t.weekday) && dk >= baslangicDk) return true;
    final dun = t.weekday == 1 ? 7 : t.weekday - 1;
    return gunde(dun) && dk < bitisDk;
  }

  String get saatAraligi => '${saatMetni(baslangicDk)}–${saatMetni(bitisDk)}';
}

final _kursAdi = RegExp(r'\b(dyk|kurs|kursu|dershane|destekleme|yetistirme)\b');

/// DYK, kurs ya da dershane dersi mi (adından ya da yerinden anlaşılır).
bool kursMu(TakvimKalemi k) => k.tur == TakvimTuru.ders && _kursAdi.hasMatch(normalizeTr('${k.baslik} ${k.yer ?? ''}'));

/// "DYK Matematik" → "Matematik". Geriye bir şey kalmıyorsa boş.
String kursDersi(String baslik) => baslik.replaceAll(RegExp(r'(dyk|kursu|kurs|dershane|destekleme|yetiştirme|dersi)', caseSensitive: false), '').replaceAll(RegExp(r'[\s:()·-]+'), ' ').trim();

/// O günün kalemleri, başlangıç saatine göre.
List<TakvimKalemi> gununKalemleri(Iterable<TakvimKalemi> kalemler, DateTime gun) =>
    [for (final k in kalemler) if (k.gunde(gun.weekday)) k]..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk));

/// Şu an süren kalemler (sessiz türler önce).
List<TakvimKalemi> suAnkiKalemler(Iterable<TakvimKalemi> kalemler, DateTime t) =>
    [for (final k in kalemler) if (k.kapsar(t)) k]..sort((a, b) => (b.tur.sessiz ? 1 : 0) - (a.tur.sessiz ? 1 : 0));

/// Koç bu an yazmasın mı (ders, etüt, uyku, yemek).
bool kocSessizMi(Iterable<TakvimKalemi> kalemler, DateTime t) => kalemler.any((k) => k.tur.sessiz && k.kapsar(t));

bool etutteMi(Iterable<TakvimKalemi> kalemler, DateTime t) => kalemler.any((k) => k.tur == TakvimTuru.etut && k.kapsar(t));

/// O günün [bas]–[son] arasındaki boş aralıkları (dakika). Yurt, çarşı ve yer kalemleri
/// boş sayılır (yer bilgisidir, meşguliyet değil).
List<(int, int)> bosAraliklar(Iterable<TakvimKalemi> kalemler, DateTime gun, {int bas = 7 * 60, int son = 23 * 60, int enAz = 20}) {
  final dolu = <(int, int)>[];
  final dun = gun.weekday == 1 ? 7 : gun.weekday - 1;
  for (final k in kalemler) {
    if (!k.tur.sessiz) continue;
    if (k.gunde(gun.weekday)) dolu.add((k.baslangicDk, k.geceyiGecer ? 1440 : k.bitisDk));
    if (k.geceyiGecer && k.gunde(dun)) dolu.add((0, k.bitisDk));
  }
  dolu.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(int, int)>[];
  var imlec = bas;
  for (final (s, e) in dolu) {
    if (e <= imlec) continue;
    if (s > imlec) {
      final b = s < son ? s : son;
      if (b - imlec >= enAz) out.add((imlec, b));
    }
    if (e > imlec) imlec = e;
    if (imlec >= son) break;
  }
  if (son - imlec >= enAz) out.add((imlec, son));
  return out;
}

/// Koç bağlamı için kısa haftalık özet (yalnız öğrencinin girdiği kalemler).
String takvimOzeti(Iterable<TakvimKalemi> kalemler) {
  final l = kalemler.toList()..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk));
  if (l.isEmpty) return 'Takvim boş (saatleri öğrenci henüz girmedi; uydurma).';
  // Aynı ders haftada birkaç saatte olur: ad bir kez, saatler yanına.
  final gruplar = <String, List<TakvimKalemi>>{};
  for (final k in l) {
    gruplar.putIfAbsent('${k.tur.ad}: ${k.baslik.trim()}${k.yer == null ? '' : ' (${k.yer})'}', () => []).add(k);
  }
  int gun(TakvimKalemi k) => maskeGunleri(k.gunler).firstOrNull ?? 8;
  return [
    for (final e in gruplar.entries)
      '- ${e.key}, ${(e.value..sort((a, b) => gun(a) != gun(b) ? gun(a).compareTo(gun(b)) : a.baslangicDk.compareTo(b.baslangicDk))).map((k) => '${gunlerMetni(k.gunler)} ${k.saatAraligi} [${k.id}]').join('; ')}',
  ].join('\n');
}
