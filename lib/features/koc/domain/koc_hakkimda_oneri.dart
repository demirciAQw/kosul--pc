/// Koçun yanıtındaki "Hakkımda" önerilerini ayıklar (saf Dart). Öneri yalnız ÖNERİDİR:
/// Öğrenci onaylamadan hiçbir şey kaydedilmez.
library;

import 'koc_kayit.dart';
import 'koc_zaman.dart';

const hakkimdaTurleri = {'olgu', 'oruntu'};
const hakkimdaEnCokOneri = 3;
const hakkimdaEnCokUzunluk = 300;

class HakkimdaOneri {
  const HakkimdaOneri(this.tur, this.metin);
  final String tur;
  final String metin;

  @override
  bool operator ==(Object other) => other is HakkimdaOneri && other.tur == tur && other.metin == metin;

  @override
  int get hashCode => Object.hash(tur, metin);

  @override
  String toString() => 'HakkimdaOneri($tur, $metin)';
}

class AyiklananYanit {
  const AyiklananYanit(this.metin, this.oneriler);

  /// Etiketler çıkarılmış, kullanıcıya gösterilecek metin.
  final String metin;
  final List<HakkimdaOneri> oneriler;
}

final _etiket = RegExp(r'<hakkimda\s+tur\s*=\s*"([^"]*)"\s*>(.*?)</hakkimda\s*>', dotAll: true, caseSensitive: false);

/// Kapanmamış (akış yarıda) ya da bozuk etiketi de metinden çıkarır. En çok
/// [hakkimdaEnCokOneri] öneri; geçersiz tür, boş ve fazla uzun öneri atılır.
AyiklananYanit hakkimdaOnerileriniAyikla(String yanit) {
  final oneriler = <HakkimdaOneri>[];
  var metin = zamanSatirsiz(kayitsizMetin(yanit)).replaceAllMapped(_etiket, (m) {
    final tur = m.group(1)!.trim().toLowerCase();
    final govde = m.group(2)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (hakkimdaTurleri.contains(tur) && govde.isNotEmpty && govde.length <= hakkimdaEnCokUzunluk && oneriler.length < hakkimdaEnCokOneri) {
      final o = HakkimdaOneri(tur, govde);
      if (!oneriler.contains(o)) oneriler.add(o);
    }
    return '';
  });
  final acik = metin.toLowerCase().lastIndexOf('<hakkimda');
  if (acik >= 0) metin = metin.substring(0, acik);
  return AyiklananYanit(metin.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(), oneriler);
}

/// Kullanıcıya gösterilecek metin: `<kayit>` ve `<hakkimda>` bölümleri (kapanmamış olanlar dahil) çıkarılmış.
/// Yanıta sızan saat satırı da gösterilmez.
String onerisizMetin(String yanit) => hakkimdaOnerileriniAyikla(yanit).metin;
