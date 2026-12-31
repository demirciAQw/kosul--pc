/// "Sırada muhtemelen hangi konu" (saf Dart): MEB kitabının konu sırası ile okulda işlendiği yazılanlar
/// karşılaştırılır. Tahmindir; Claude çağrısı yoktur.
library;

import 'konu_durumu.dart';

/// Sıradaki bir başlık ve altındakiler (eşleştirmede aynı konu sayılır).
class SiraliKonu {
  const SiraliKonu(this.ad, [this.altlar = const []]);
  final String ad;
  final List<String> altlar;
}

/// Bir dersin kitap sırası.
class DersSirasi {
  const DersSirasi(this.ders, this.konular);
  final String ders;
  final List<SiraliKonu> konular;
}

final _numara = RegExp(r'^\s*[0-9]+(?:\.[0-9]+)*\.?\s*(?:(?:Ünite|Tema)\s*:\s*)?');

String _sade(Object? baslik) => '$baslik'.replaceFirst(_numara, '').trim();

/// Konu olmayan başlıklar ("Ön Değerlendirme", "Tema Ölçme ve Değerlendirme Soruları") sıraya girmez.
final _konuDegil = RegExp(r'ölçme ve değerlendirme|ön değerlendirme', caseSensitive: false);
bool _konuMu(Map<String, dynamic> x) => !_konuDegil.hasMatch('${x['title']}');

/// Kitap şablonundan (JSON) ders sırası: ünitenin altındaki başlıklar, sırasıyla.
DersSirasi sablondanSira(Map<String, dynamic> j) {
  List<Map<String, dynamic>> altlar(Object? a) => [for (final x in (a as List? ?? const [])) x as Map<String, dynamic>];
  return DersSirasi('${(j['book'] as Map)['subject']}', [
    for (final u in altlar(j['units']))
      for (final k in altlar(u['children']).isEmpty ? [u] : altlar(u['children']))
        if (_konuMu(k)) SiraliKonu(_sade(k['title']), [for (final a in altlar(k['children'])) if (_konuMu(a)) _sade(a['title'])]),
  ]);
}

bool _ayniDers(String a, String b) {
  final x = dersKoku(a), y = dersKoku(b);
  return x == y || (x.contains('edebiyat') && y.contains('edebiyat'));
}

/// İşlenen konuların kitapta en ilerideki yerinden sonraki başlık. Eşleşme yoksa null (tahmin edilmez).
String? siradakiKonu(String ders, Iterable<String> islenen, List<DersSirasi> siralar) {
  final sira = siralar.where((s) => _ayniDers(s.ders, ders)).firstOrNull;
  if (sira == null) return null;
  var son = -1;
  for (final k in islenen) {
    // Her kayıt ilk eşleştiği başlığa sayılır: genel bir ad ileri atlatmasın.
    final i = sira.konular.indexWhere((s) => konuEslesir(s.ad, k) || s.altlar.any((a) => konuEslesir(a, k)));
    if (i > son) son = i;
  }
  return son < 0 || son + 1 >= sira.konular.length ? null : sira.konular[son + 1].ad;
}

/// Ders ders "sırada" tahmini; yalnız eşleşen dersler.
List<({String ders, String konu})> siradakiler(Iterable<KonuOlayi> olaylar, List<DersSirasi> siralar) {
  final islenen = <String, (String, List<String>)>{};
  for (final o in olaylar) {
    if (o.tur != KonuOlayTuru.islendi) continue;
    islenen.putIfAbsent(dersKoku(o.ders), () => (o.ders, [])).$2.add(o.konu);
  }
  return [
    for (final (ders, konular) in islenen.values)
      if (siradakiKonu(ders, konular, siralar) case final k?) (ders: ders, konu: k),
  ];
}
