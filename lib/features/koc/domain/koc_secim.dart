/// Bir mesajla koça ne gideceğini TELEFON seçer (saf Dart): hangi raporlar tam metin, hangi kural
/// rehberleri. Gerisi tek satırlık başlıktır; koç gerekirse `oku` ile açar.
///
/// Seçim kelime kökleriyle yapılır ve cömerttir: gereksiz bir rapor yaklaşık 0,1 sent, eksik kalan ise
/// bir istek daha (yaklaşık 0,6 sent) demektir.
library;

import 'koc_rehber.dart';

/// Telefonun hazırladığı raporlar. [baslik]: tam metnin başlığı.
enum KocRaporu {
  olcumler('olcumler', 'ÖZET (n = örnek sayısı)'),
  konular('konular', 'Konu durumu'),
  yapilacaklar('yapilacaklar', 'Yapılacaklar'),
  calisma('calisma', 'Çalışma saatleri (bugün ve yarın)'),
  uzun('uzun', 'Uzun vadeli görevler'),
  takvim('takvim', 'Takvim (haftalık)'),
  cizelge('cizelge', 'Günlük çizelge (son 24 saat; eskisi gunluk_oku ile)'),
  gunluk('gunluk', 'Koçun takvimi (son günler)'),
  ekran('ekran', 'Ekran süresi (telefonun kendi ölçümü)'),
  uyku('uyku', 'Uyku, stres ve hareket (kaynağı köşeli parantezde)'),
  alarmlar('alarmlar', 'Alarmlar'),
  takipler('takipler', 'Takip soruları (gizli)'),
  gorevler('gorevler', 'Görevlerin (hazır olanları telefon sorar)'),
  anlasmalar('anlasmalar', 'Anlaşmalarınız'),
  kitaplar('kitaplar', 'Kitaplar'),
  tablolar('tablolar', 'Tabloların (içleri tablo_oku ile)'),
  dosyalar('dosyalar', 'Koçun dosyaları (öğrencinin sana verdikleri; dosya_ac ile)'),
  sohbetler('sohbetler', 'Öbür sohbetler ve son bildirimlerin');

  const KocRaporu(this.anahtar, this.baslik);
  final String anahtar;
  final String baslik;

  static KocRaporu? coz(Object? a) => values.where((r) => r.anahtar == a).firstOrNull;
}

typedef KocSecimi = ({Set<KocRehberi> rehber, Set<KocRaporu> rapor});

/// Küçük harf, Türkçe harfsiz: "Çözünürlüğü" ve "cozunurlugu" aynı köke düşer.
String sadeHarf(String s) {
  final b = StringBuffer();
  for (final c in s.split('')) {
    b.write(switch (c) {
      'I' || 'ı' || 'İ' || 'î' => 'i',
      'Ş' || 'ş' => 's',
      'Ç' || 'ç' => 'c',
      'Ğ' || 'ğ' => 'g',
      'Ö' || 'ö' => 'o',
      'Ü' || 'ü' || 'û' => 'u',
      'â' => 'a',
      _ => c.toLowerCase(),
    });
  }
  return b.toString();
}

/// Kelime başında aranan kökler (sade harfle).
RegExp _kok(String l) => RegExp('(?:^|[^a-z0-9])(?:$l)');

final _kurallar = <(RegExp, Set<KocRehberi>, Set<KocRaporu>)>[
  (
    _kok('plan|program|ne yapa|napa|ne calis|nasil calis|hafta ?son|yetis|sirala|bos vak|vaktim|onceli|nereden basla|nerden basla|hangisi'),
    {KocRehberi.plan},
    {KocRaporu.yapilacaklar, KocRaporu.calisma, KocRaporu.konular, KocRaporu.olcumler, KocRaporu.takvim},
  ),
  (_kok('calisa|calisiy|calisma|etut|oturum|basliyorum|basla'), {KocRehberi.plan}, {KocRaporu.calisma}),
  (_kok('alarm|uyandir|hatirlat'), {KocRehberi.plan}, {KocRaporu.alarmlar}),
  (_kok('hedef|proje|uzun vade|anlas|soz ver'), {KocRehberi.plan}, {KocRaporu.uzun, KocRaporu.anlasmalar}),
  (_kok('kitap|yayin'), {KocRehberi.plan}, {KocRaporu.kitaplar}),
  (_kok('ders program|hangi ders|dersler|takvim|dershane|kurs|dyk'), {KocRehberi.plan}, {KocRaporu.takvim}),
  (_kok('soru|coz|cevab|sik |anlamad|anlat|yapamad|nasil bul|neden boyle|formul|bunu|bi de bu'), {KocRehberi.soru}, {}),
  (_kok('yanlis|eksi[kg]|zayif|konu|net|deneme|ilerl|gelis|durumum|basari'), {}, {KocRaporu.konular, KocRaporu.olcumler}),
  (_kok('odev|yapilacak|gorev|teslim|kald|bitir|bitti|bitmedi|yaptim|yapmadim'), {}, {KocRaporu.yapilacaklar}),
  (_kok('dun |bugun ne|gunum|gecen|hafta|ne yaptim|gorusme|cizelge|unut'), {}, {KocRaporu.cizelge, KocRaporu.gunluk}),
  (_kok('telefon|ekran|instagram|insta|tiktok|youtube|reels|oyun'), {KocRehberi.uyku}, {KocRaporu.ekran}),
  (_kok('uyku|uyu|yat|kalk|yorgun|uykusuz|stres|saatim|adim'), {KocRehberi.uyku}, {KocRaporu.uyku}),
  (_kok('tablo|takip et|kaydet|cizelge|listele'), {KocRehberi.tablo}, {KocRaporu.tablolar, KocRaporu.cizelge}),
  (_kok('dosya|pdf|belge|not al|notum|notlar|defter|sil'), {KocRehberi.dosya}, {KocRaporu.dosyalar}),
  (_kok('oteki sohbet|obur sohbet|diger sohbet|baska sohbet|sen yazmis|bildirim'), {}, {KocRaporu.sohbetler}),
];

/// Bir önceki turun rehberi bu süre daha sürer: "uyar" gibi kısa cevaplar neye cevap olduğunu söylemez.
const rehberSurer = Duration(minutes: 30);

/// [mesaj] için gerekenler. [sonKoc]: koçun son sözü (soru sorduysa cevabın konusu odur). [onceki]: önceki
/// turun rehberleri ([rehberSurer] içindeyse). [ekler]: bu mesajla gelen dosyaların yolları.
KocSecimi gerekenler(String mesaj, {String sonKoc = '', List<String> ekler = const [], Set<KocRehberi> onceki = const {}}) {
  final m = sadeHarf(mesaj);
  final rehber = <KocRehberi>{}, rapor = <KocRaporu>{};
  for (final (k, h, r) in _kurallar) {
    if (!k.hasMatch(m)) continue;
    rehber.addAll(h);
    rapor.addAll(r);
  }
  if (ekler.isNotEmpty) {
    final gorsel = ekler.any((e) => RegExp(r'\.(jpe?g|png|webp|gif)$', caseSensitive: false).hasMatch(e));
    rehber.addAll(gorsel ? {KocRehberi.soru} : {KocRehberi.dosya});
    if (ekler.any((e) => !RegExp(r'\.(jpe?g|png|webp|gif)$', caseSensitive: false).hasMatch(e))) rehber.add(KocRehberi.dosya);
  }
  // Kısa cevap: konu koçun sorusundadır. Yalnız rehber (raporu koç zaten okumuştu).
  if (mesaj.trim().length <= 60) {
    if (sonKoc.contains('?')) {
      final s = sadeHarf(sonKoc);
      for (final (k, h, _) in _kurallar) {
        if (k.hasMatch(s)) rehber.addAll(h);
      }
    }
    rehber.addAll(onceki);
  }
  return (rehber: rehber, rapor: rapor);
}

/// Bir raporun tek satırlık başlığı: satır sayısı ve ilk satırı.
String raporBasligi(KocRaporu r, String metin) {
  final l = [for (final s in metin.split('\n')) if (s.trim().isNotEmpty) s.trim().replaceFirst(RegExp(r'^[-•]\s*'), '')];
  final ilk = l.firstWhere((s) => !s.endsWith(':'), orElse: () => l.isEmpty ? '' : l.first);
  return '- ${r.anahtar} (${l.length} satır): ${ilk.length > 90 ? '${ilk.substring(0, 90)}…' : ilk}';
}

/// Önbelleğin ne kadar tutulacağı.
enum KocOnbellek { yok, bes, saat }

/// Konuşmayı kapatan söz: ardından mesaj beklenmez, önbelleğe yazmak boşunadır.
bool vedaMi(String mesaj) => mesaj.length < 80 && _kok('yatiyorum|iyi gece|gorusuruz|bay bay|hosca ?kal|kapatiyorum|ciktim|bugunluk bu kadar|sonra yaza').hasMatch(sadeHarf(mesaj));

/// Bu öğrencinin son mesaj aralarına göre en ucuz önbellek. Token başına göreli tutar: düz okuma 2; beş
/// dakikalık yazma 2,5, bir saatlik 4, önbellekten okuma 0,1. [zamanlar]: son mesajların anları, sırayla.
KocOnbellek onbellekSec(List<DateTime> zamanlar, {String mesaj = ''}) {
  if (vedaMi(mesaj)) return KocOnbellek.yok;
  if (zamanlar.length < 6) return KocOnbellek.bes;
  // Her dört cevaptan yaklaşık biri bir okuma adımı daha ister; o adım önbellekten okunur.
  const adim = 0.25;
  var yok = 0.0, bes = 0.0, saat = 0.0;
  for (var i = 1; i < zamanlar.length; i++) {
    final a = zamanlar[i].difference(zamanlar[i - 1]);
    yok += 2 * (1 + adim);
    bes += (a < const Duration(minutes: 5) ? 0.1 : 2.5) + adim * 0.1;
    saat += (a < const Duration(minutes: 60) ? 0.1 : 4) + adim * 0.1;
  }
  return yok <= bes && yok <= saat ? KocOnbellek.yok : saat < bes ? KocOnbellek.saat : KocOnbellek.bes;
}
