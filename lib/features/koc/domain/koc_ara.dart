/// Koç araması (saf Dart): Türkçe duyarlı eşleşme ve kısa parça çıkarma.
library;

import '../../../core/text/turkish_text.dart';

enum AraTur {
  anlik('anlik'),
  soru('soru'),
  sayfa('sayfa'),
  sohbet('sohbet'),
  not('not');

  const AraTur(this.anahtar);
  final String anahtar;

  static AraTur? coz(String s) {
    for (final t in values) {
      if (t.anahtar == s) return t;
    }
    return null;
  }
}

const araVarsayilanSinir = 5;
const araEnCokSinir = 20;
const araParcaUzunluk = 160;

int araSinir(int? istenen) => (istenen ?? araVarsayilanSinir).clamp(1, araEnCokSinir);

/// Sorgudaki kelimeler (normalizeTr); boşsa arama yapılmaz.
List<String> araKelimeleri(String sorgu) => [for (final w in normalizeTr(sorgu).split(' ')) if (w.isNotEmpty) w];

/// Hepsi geçmeli ("ve" mantığı), İ/ı ve büyük/küçük harf duyarsız.
bool araEslesir(String metin, List<String> kelimeler) {
  if (kelimeler.isEmpty) return false;
  final n = normalizeTr(metin);
  return kelimeler.every(n.contains);
}

class AraParcasi {
  const AraParcasi({required this.tur, required this.id, required this.tarih, required this.parca, this.baslik});
  final AraTur tur;
  final String id;
  final DateTime tarih;
  final String parca;
  final String? baslik;

  Map<String, Object?> toJson() => {
        'tur': tur.anahtar,
        'id': id,
        'tarih': tarih.toIso8601String(),
        if (baslik != null) 'baslik': baslik,
        'parca': parca,
      };
}

/// Uzunluğu koruyan katlama (İ/I/ı ve Türkçe harfler tek karakterde kalır): eşleşme
/// konumu özgün metinde doğru bulunur.
String _katla(String s) {
  const fold = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', 'â': 'a', 'î': 'i', 'û': 'u'};
  final b = StringBuffer();
  for (final r in s.split('')) {
    final c = r == 'İ' ? 'i' : (r == 'I' ? 'ı' : r.toLowerCase());
    b.write(c.length == 1 ? (fold[c] ?? c) : r);
  }
  return b.toString();
}

/// İlk eşleşmenin çevresinden en çok [uzunluk] karakterlik parça; eşleşme yoksa başı.
String araParcasi(String metin, String sorgu, {int uzunluk = araParcaUzunluk}) {
  final t = metin.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length <= uzunluk) return t;
  final katli = _katla(t);
  var konum = -1;
  for (final w in araKelimeleri(sorgu)) {
    final i = katli.indexOf(w);
    if (i >= 0 && (konum < 0 || i < konum)) konum = i;
  }
  if (konum < 0) return '${t.substring(0, uzunluk)}…';
  var bas = konum - uzunluk ~/ 3;
  if (bas < 0) bas = 0;
  var son = bas + uzunluk;
  if (son > t.length) {
    son = t.length;
    bas = (son - uzunluk).clamp(0, son);
  }
  return '${bas > 0 ? '…' : ''}${t.substring(bas, son)}${son < t.length ? '…' : ''}';
}
