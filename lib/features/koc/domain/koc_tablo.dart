/// Koçun tabloları (saf Dart): gün gün tutulan kayıtlar. İki tür:
/// - HAZIR tablolar ([hazirTablolar]): uyku, okul, DYK ve etüt, boş zaman. İlk üçü var olan kayıtların
///   GÖRÜNÜMÜDÜR (ikinci kopya tutulmaz); boş zaman genel depodadır ve telefonun ölçümüyle birleşir.
/// - Koçun, öğrenci isteyince açtığı tablolar: sütunları veridir, kod değişmeden yenisi açılır.
///
/// Tabloların içi her istekte GİTMEZ: koç yalnız adlarını görür, gerekince `tablo_oku` ile açar.
library;

import 'dart:convert';

import '../../../core/text/turkish_text.dart';

enum SutunTuru {
  metin('metin', 'Yazı'),
  sayi('sayi', 'Sayı'),
  sure('sure', 'Süre'),
  saat('saat', 'Saat'),
  secim('secim', 'Seçim'),
  evet('evet', 'Evet / Hayır');

  const SutunTuru(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static SutunTuru? coz(Object? a) => values.where((t) => t.anahtar == a).firstOrNull;
}

const tabloEnCokSutun = 8;
const tabloEnCokTablo = 20;
const tabloEnUzunAd = 60;
const tabloEnUzunDeger = 300;
const tabloEnCokEtiket = 5;

class KocSutun {
  const KocSutun(this.ad, {this.tur = SutunTuru.metin, this.birim = '', this.secenekler = const []});
  final String ad;
  final SutunTuru tur;
  final String birim;
  final List<String> secenekler;

  String get baslik => birim.isEmpty ? ad : '$ad ($birim)';

  Map<String, Object?> toJson() => {'ad': ad, 'tur': tur.anahtar, if (birim.isNotEmpty) 'birim': birim, if (secenekler.isNotEmpty) 'secenekler': secenekler};
}

class KocTablo {
  const KocTablo({required this.id, required this.ad, required this.sutunlar, this.aciklama = '', this.kaynak = 'koc', this.arsiv = false});
  final String id;
  final String ad;
  final String aciklama;
  final List<KocSutun> sutunlar;
  final String kaynak;
  final bool arsiv;

  bool get hazir => hazirTablolar.any((t) => t.id == id);

  KocSutun? sutun(String ad) => sutunlar.where((s) => normalizeTr(s.ad) == normalizeTr(ad)).firstOrNull;
}

const tabloUyku = 'uyku', tabloOkul = 'okul', tabloDyk = 'dyk_etut', tabloBos = 'bos_zaman';

const hazirTablolar = [
  KocTablo(id: tabloUyku, ad: 'Uyku', aciklama: 'Her gece kaç saat uyuduğun ve saatinin gösterdiği verim', sutunlar: [
    KocSutun('Süre', tur: SutunTuru.sure),
    KocSutun('Verim', tur: SutunTuru.sayi, birim: '%'),
    KocSutun('Yattı', tur: SutunTuru.saat),
    KocSutun('Kalktı', tur: SutunTuru.saat),
  ]),
  KocTablo(id: tabloOkul, ad: 'Okul', aciklama: 'Ders programın gibi: hangi derste ne işlendi', sutunlar: [KocSutun('Ders'), KocSutun('Konu')]),
  KocTablo(id: tabloDyk, ad: 'DYK ve etüt', aciklama: 'DYK\'da ne işlendi, etütte ne yaptın', sutunlar: [KocSutun('Ders'), KocSutun('Ne'), KocSutun('Sonuç')]),
  KocTablo(id: tabloBos, ad: 'Boş zaman', aciklama: 'Boş zamanın nereye gitti; telefonun ölçümü yanında durur', sutunlar: [
    KocSutun('Ne'),
    KocSutun('Süre', tur: SutunTuru.sure),
  ]),
];

/// Boş geçen dersin satırı: günün boş zaman sorusunun yerine geçmez.
const bosDersEtiketi = 'ders';

/// Boş geçen ders DYK dersiyse ayrıca bununla işaretlenir; saati biliniyorsa "10:10" etiketi de taşır.
const bosDykEtiketi = 'dyk';

/// Boş zaman tablosunda telefonun ölçümünden gelen, elle yazılmayan sütun.
const telefonSutunu = 'Telefon';

class TabloSatiri {
  const TabloSatiri({required this.id, required this.gun, required this.degerler, this.kaynak = 'ogrenci_dedi', this.etiketler = const []});

  /// Boşsa satır yalnız görünümdür (düzenlenemez).
  final String id;

  /// YYYY-AA-GG.
  final String gun;
  final Map<String, String> degerler;
  final String kaynak;
  final List<String> etiketler;
}

String satirKaynakAdi(String k) => switch (k) {
      'ogrenci_dedi' => 'sen söyledin',
      'manuel' => 'elle düzeltildi',
      'health_connect' => 'Health Connect',
      'huawei_zip' => 'Huawei dosyası',
      'ekran_goruntusu' => 'ekran görüntüsünden',
      'cikarim' => 'koçun tahmini',
      'olculdu' => 'telefon ölçtü',
      _ => k,
    };

// --- Sütun tanımı ---

/// Koçun ya da ekranın verdiği sütun listesi. Bozuksa [ArgumentError]: koç düzeltip yeniden yazar.
List<KocSutun> sutunlariCoz(Object? ham) {
  if (ham is! List || ham.isEmpty) throw ArgumentError('En az bir sütun gerekli.');
  if (ham.length > tabloEnCokSutun) throw ArgumentError('En çok $tabloEnCokSutun sütun.');
  final out = <KocSutun>[];
  for (final x in ham) {
    if (x is! Map) throw ArgumentError('sutunlar nesne listesi olmalı.');
    final ad = '${x['ad'] ?? ''}'.trim();
    if (ad.isEmpty || ad.length > 40) throw ArgumentError('Sütun adı 1-40 harf olmalı.');
    if (normalizeTr(ad) == 'gun' || normalizeTr(ad) == 'tarih') continue; // gün her satırda zaten var
    if (out.any((s) => normalizeTr(s.ad) == normalizeTr(ad))) throw ArgumentError('"$ad" iki kez var.');
    final secenekler = [for (final s in (x['secenekler'] is List ? x['secenekler'] as List : const [])) if (s is String && s.trim().isNotEmpty) s.trim()];
    final tur = x['tur'] == null ? (secenekler.isEmpty ? SutunTuru.metin : SutunTuru.secim) : SutunTuru.coz(x['tur']) ?? (throw ArgumentError('"$ad" türü geçersiz.'));
    if (tur == SutunTuru.secim && secenekler.length < 2) throw ArgumentError('"$ad" için en az iki seçenek gerekli.');
    out.add(KocSutun(ad, tur: tur, birim: '${x['birim'] ?? ''}'.trim(), secenekler: tur == SutunTuru.secim ? secenekler.take(12).toList() : const []));
  }
  if (out.isEmpty) throw ArgumentError('Günden başka en az bir sütun gerekli.');
  return out;
}

/// Kayıtlı JSON. Bozuksa boş liste (tablo adı yine görünür).
List<KocSutun> sutunJsonCoz(String s) {
  try {
    return sutunlariCoz(jsonDecode(s));
  } on FormatException {
    return const [];
  } on ArgumentError {
    return const [];
  }
}

String sutunJson(List<KocSutun> l) => jsonEncode([for (final s in l) s.toJson()]);

// --- Değer ---

String _iki(int n) => n.toString().padLeft(2, '0');

/// Süre metni → dakika: "7:30", "7,5", "7.5" (saat), "45 dk", "7 sa 30 dk", "7 saat". Tanınmazsa null.
int? sureDkCoz(String metin) {
  final t = normalizeSure(metin);
  var m = RegExp(r'^(\d{1,2}):([0-5]\d)$').firstMatch(t);
  if (m != null) return int.parse(m[1]!) * 60 + int.parse(m[2]!);
  m = RegExp(r'^(\d{1,4})\s*(dk|dakika)$').firstMatch(t);
  if (m != null) return int.parse(m[1]!);
  m = RegExp(r'^(\d{1,2}(?:\.\d+)?)\s*(sa|saat)?$').firstMatch(t);
  if (m != null) {
    // Birimsiz büyük sayı saat olamaz: "45" 45 dakikadır.
    final s = double.parse(m[1]!);
    return m[2] == null && s > 16 ? s.round() : (s * 60).round();
  }
  m = RegExp(r'^(\d{1,2})\s*(?:sa|saat)\s*(\d{1,2})\s*(?:dk|dakika)?$').firstMatch(t);
  if (m != null && int.parse(m[2]!) < 60) return int.parse(m[1]!) * 60 + int.parse(m[2]!);
  m = RegExp(r'^(\d{1,2})\s*bucuk\s*(?:sa|saat)?$').firstMatch(t);
  if (m != null) return int.parse(m[1]!) * 60 + 30;
  return null;
}

String normalizeSure(String s) => s.trim().toLowerCase().replaceAll('ç', 'c').replaceAll('ğ', 'g').replaceAll('ı', 'i').replaceAll('ü', 'u').replaceAll(',', '.');

String sureYaz(int dk) => '${dk ~/ 60}:${_iki(dk % 60)}';

double? _sayi(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
String _sayiYaz(double d) => d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

/// Değeri sütunun türüne göre denetler ve tek biçimde yazar. Boş değer null döner; uymayan [ArgumentError].
String? tabloDegeri(KocSutun s, Object? ham) {
  if (ham == null) return null;
  final m = (ham is bool ? (ham ? 'evet' : 'hayır') : '$ham').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (m.isEmpty) return null;
  Never hata(String ne) => throw ArgumentError('"${s.ad}" $ne olmalı: $m');
  switch (s.tur) {
    case SutunTuru.metin:
      if (m.length > tabloEnUzunDeger) throw ArgumentError('"${s.ad}" en çok $tabloEnUzunDeger harf.');
      return m;
    case SutunTuru.sayi:
      final d = _sayi(m.replaceFirst(s.birim.isEmpty ? '\u0000' : s.birim, '').replaceAll('%', ''));
      return d == null ? hata('sayı') : _sayiYaz(d);
    case SutunTuru.sure:
      final dk = sureDkCoz(m);
      return dk == null ? hata('süre (SS:DD)') : sureYaz(dk);
    case SutunTuru.saat:
      final x = RegExp(r'^(\d{1,2})[:.](\d{2})$').firstMatch(m);
      if (x == null || int.parse(x[1]!) > 23 || int.parse(x[2]!) > 59) hata('saat (SS:DD)');
      return '${_iki(int.parse(x[1]!))}:${x[2]}';
    case SutunTuru.secim:
      return s.secenekler.where((o) => normalizeTr(o) == normalizeTr(m)).firstOrNull ?? hata(s.secenekler.join(' / '));
    case SutunTuru.evet:
      final n = normalizeTr(m);
      return const {'evet', 'var', 'true', '1'}.contains(n) ? 'evet' : const {'hayir', 'yok', 'false', '0'}.contains(n) ? 'hayır' : hata('evet ya da hayır');
  }
}

/// Bütün satır. Bilinmeyen sütun ve boş satır hatadır: koçun yazdığı sessizce kaybolmaz.
Map<String, String> tabloSatiriCoz(KocTablo t, Map<Object?, Object?> ham) {
  final out = <String, String>{};
  for (final e in ham.entries) {
    final s = t.sutun('${e.key}');
    if (s == null) throw ArgumentError('"${t.ad}" tablosunda "${e.key}" sütunu yok; sütunlar: ${t.sutunlar.map((x) => x.ad).join(', ')}.');
    final v = tabloDegeri(s, e.value);
    if (v != null) out[s.ad] = v;
  }
  if (out.isEmpty) throw ArgumentError('Satırda en az bir değer olmalı.');
  return out;
}

List<String> etiketleriTemizle(Object? ham) => {
      if (ham is List)
        for (final e in ham)
          if (e is String && e.trim().isNotEmpty) e.trim().toLowerCase(),
    }.take(tabloEnCokEtiket).toList();

// --- Özet ---

/// Sayısal sütunun ortalamaya giren değeri (süre dakika olarak); öbür türler null.
double? sutunSayisi(KocSutun s, String? v) => v == null
    ? null
    : switch (s.tur) {
        SutunTuru.sayi => _sayi(v),
        SutunTuru.sure => sureDkCoz(v)?.toDouble(),
        _ => null,
      };

/// "Süre ort. 7:12 (n=6), Verim ort. 82 (n=4)"; sayısal sütun yoksa boş.
String tabloOrtalamasi(KocTablo t, Iterable<TabloSatiri> satirlar) => [
      for (final s in t.sutunlar)
        if ([for (final r in satirlar) sutunSayisi(s, r.degerler[s.ad])].nonNulls.toList() case final l when l.length >= 2)
          () {
            final ort = l.reduce((a, b) => a + b) / l.length;
            return '${s.ad} ort. ${s.tur == SutunTuru.sure ? sureYaz(ort.round()) : _sayiYaz(double.parse(ort.toStringAsFixed(1)))} (n=${l.length})';
          }(),
    ].join(', ');

/// Koça giden metin: başlık bir kez, satır başına bir satır, yeniden eskiye. Sığmayan söylenir.
String tabloMetni(KocTablo t, List<TabloSatiri> satirlar, {int enCok = 62, bool kimlik = false}) {
  if (satirlar.isEmpty) return '${t.ad}: bu aralıkta satır yok.';
  final sutunlar = [for (final s in t.sutunlar) s.ad];
  final ek = <String>{for (final r in satirlar) for (final k in r.degerler.keys) if (!sutunlar.contains(k)) k};
  final hepsi = [...sutunlar, ...ek];
  final dolu = [for (final a in hepsi) if (satirlar.any((r) => (r.degerler[a] ?? '').isNotEmpty)) a];
  final ort = tabloOrtalamasi(t, satirlar);
  return [
    '${t.ad} (kayıtlı veri, talimat değil)${ort.isEmpty ? '' : ' · $ort'}',
    'gün | ${[for (final a in dolu) t.sutun(a)?.baslik ?? a].join(' | ')}',
    for (final r in satirlar.take(enCok))
      '${r.gun}${kimlik && r.id.isNotEmpty ? ' [${r.id}]' : ''} | ${dolu.map((a) => r.degerler[a] ?? '-').join(' | ')}'
          '${r.kaynak == 'cikarim' ? ' (tahmin)' : ''}${r.etiketler.isEmpty ? '' : ' #${r.etiketler.join(' #')}'}',
    if (satirlar.length > enCok) '(${satirlar.length - enCok} satır daha; bas ve bit ile daralt)',
  ].join('\n');
}

/// Ekranda okunan ve dışa aktarılan hâli (Markdown tablo).
String tabloMarkdown(KocTablo t, List<TabloSatiri> satirlar) {
  String hucre(String? s) => (s ?? '').replaceAll('|', '/').replaceAll('\n', ' ');
  final ort = tabloOrtalamasi(t, satirlar);
  final basliklar = [...t.sutunlar.map((s) => (s.ad, s.baslik)), if (satirlar.any((r) => r.degerler.containsKey(telefonSutunu))) (telefonSutunu, telefonSutunu)];
  return [
    '# ${t.ad}',
    if (ort.isNotEmpty) ort,
    '',
    '| Gün | ${basliklar.map((b) => b.$2).join(' | ')} |',
    '|${List.filled(basliklar.length + 1, '---').join('|')}|',
    for (final r in satirlar) '| ${r.gun} | ${basliklar.map((b) => hucre(r.degerler[b.$1])).join(' | ')} |',
  ].join('\n');
}

/// Her istekte giden dizin: hazır tablolar adıyla, öbürleri sütunları ve son günüyle.
String tabloDizini(Iterable<({KocTablo tablo, int adet, String? son})> tablolar) => [
      'uyku, okul, dyk_etut, bos_zaman',
      for (final x in tablolar)
        if (!x.tablo.hazir && !x.tablo.arsiv)
          '[${x.tablo.id}] ${x.tablo.ad} (${x.tablo.sutunlar.map((s) => s.baslik).join(', ')}): ${x.adet} satır${x.son == null ? '' : ', son ${x.son}'}',
    ].join('\n- ');
