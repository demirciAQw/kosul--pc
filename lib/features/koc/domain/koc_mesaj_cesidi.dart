/// Bildirim metinlerinin çeşitlendirilmesi (saf Dart): Haiku'ya giden istem, yanıtın
/// ayrıştırılması ve saklama biçimi. Haiku yalnız İFADEYİ değiştirir; yeni bilgi, sayı,
/// soru ya da öneri ekleyemez. Ayrıştırılamayan ya da kuralları bozan çeşit atılır ve
/// şablon metni gider.
library;

import 'dart:convert';

const kocMesajCesitAnahtari = 'koc.mesaj_cesitleri';

/// Yeniden üretim aralığı (günde iki kez).
const kocMesajCesitAraligi = Duration(hours: 12);

const kocMesajCesitIstemi = '''Sen bir YKS öğrencisinin koçunun bildirim metinlerini yeniden yazıyorsun.
Kurallar:
- Her cümleyi AYNI anlamda, kısa (en çok 90 karakter), sıcak ama pohpohlamadan, suçlamasız yeniden yaz.
- Yeni bilgi, sayı, saat, ders adı ya da öneri EKLEME; cümlede olan sayıları aynen koru.
- Son gönderilen mesajlara benzemesin; her seferinde farklı bir giriş kullan.
- Soru cümlesiyse soru olarak kalsın.
- Yalnız JSON döndür: {"1": "...", "2": "..."} (anahtarlar verilen numaralar).''';

String kocMesajCesitKullaniciMetni(List<String> metinler, List<String> sonGonderilenler) => [
      'Yeniden yazılacak cümleler:',
      for (var i = 0; i < metinler.length; i++) '${i + 1}. ${metinler[i]}',
      if (sonGonderilenler.isNotEmpty) ...['', 'Son gönderilen mesajlar (bunlara benzemesin):', for (final m in sonGonderilenler) '- $m'],
    ].join('\n');

final _sayi = RegExp(r'\d+');

/// Yanıttan {asıl metin → çeşit}. Kural dışı (sayıları değişmiş, çok uzun, boş) çeşit atılır.
Map<String, String> kocMesajCesitAyristir(String yanit, List<String> metinler) {
  final bas = yanit.indexOf('{');
  final son = yanit.lastIndexOf('}');
  if (bas < 0 || son <= bas) return const {};
  final Object? j;
  try {
    j = jsonDecode(yanit.substring(bas, son + 1));
  } on FormatException {
    return const {};
  }
  if (j is! Map) return const {};
  final out = <String, String>{};
  for (var i = 0; i < metinler.length; i++) {
    final v = j['${i + 1}'];
    if (v is! String) continue;
    final t = v.trim();
    final asil = metinler[i];
    if (t.isEmpty || t.length > 120 || t.contains('\n')) continue;
    final s1 = [for (final m in _sayi.allMatches(asil)) m[0]]..sort();
    final s2 = [for (final m in _sayi.allMatches(t)) m[0]]..sort();
    if (s1.join(',') != s2.join(',')) continue;
    if (asil.trim().endsWith('?') != t.endsWith('?')) continue;
    out[asil] = t;
  }
  return out;
}

/// Saklama: `{"zaman": epoch_sn, "cesit": {...}}`.
String kocMesajCesitYaz(DateTime zaman, Map<String, String> cesit) =>
    jsonEncode({'zaman': zaman.millisecondsSinceEpoch ~/ 1000, 'cesit': cesit});

({DateTime? zaman, Map<String, String> cesit}) kocMesajCesitOku(String? s) {
  if (s == null || s.isEmpty) return (zaman: null, cesit: const {});
  try {
    final j = jsonDecode(s);
    if (j is! Map) return (zaman: null, cesit: const {});
    final z = j['zaman'];
    final c = j['cesit'];
    return (
      zaman: z is int ? DateTime.fromMillisecondsSinceEpoch(z * 1000) : null,
      cesit: c is Map ? {for (final e in c.entries) if (e.key is String && e.value is String) e.key as String: e.value as String} : const {},
    );
  } on FormatException {
    return (zaman: null, cesit: const {});
  }
}
