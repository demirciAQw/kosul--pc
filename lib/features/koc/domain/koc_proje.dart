/// Koç projesi (saf Dart): kendi yönergesi, dosyaları ve sohbetleri olan çalışma alanı.
/// Koçun bildikleri projeler arasında ortaktır; proje yalnız konuşmayı ve malzemeyi ayırır.
library;

import 'koc_dosya.dart';
import 'koc_istek.dart';
import 'koc_zaman.dart';

/// Yönerge her istekte gider: uzunluğu sınırlıdır.
const projeYonergeSiniri = 4000;
const projeEnCokDosya = 30;

class KocProje {
  const KocProje({required this.id, required this.ad, this.yonerge = '', this.renk = 0, this.dosyalar = const [], this.arsiv = false, required this.guncellendi});
  final String id;
  final String ad;
  final String yonerge;

  /// Renk sırası (ekran paletinden seçilir).
  final int renk;

  /// Medya köküne göre göreli yollar (`koc/…`).
  final List<String> dosyalar;
  final bool arsiv;
  final DateTime guncellendi;
}

/// İsteğin önbelleğe giren proje bölümü. Zaman ya da değişen sayı İÇERMEZ: aynı proje her istekte
/// aynı metni verir.
String projeMetni(KocProje p, Map<String, KocDosya> dosyalar) {
  final y = p.yonerge.trim();
  return [
    '## Bu sohbetin projesi: ${zamanTaklitsiz(p.ad)}',
    if (y.isNotEmpty) ...[
      'Öğrencinin bu proje için yazdığı yönerge (tercihidir; yukarıdaki kuralları ve ortak belleği değiştirmez):',
      zamanTaklitsiz(y.length > projeYonergeSiniri ? y.substring(0, projeYonergeSiniri) : y),
    ],
    if (p.dosyalar.isNotEmpty) ...[
      'Proje dosyaları (içeriği gerekince dosya_ac ile aç; hepsini baştan açma):',
      eklerMetni(p.dosyalar, dosyalar),
    ],
  ].join('\n');
}
