/// Koç ayarları (saf Dart). `app_meta`'da `koc.ayarlar` anahtarında JSON; API anahtarı BURADA DEĞİL.
library;

import 'dart:convert';

import 'coach_model.dart';
import 'koc_kullanim.dart';

const kocAyarAnahtari = 'koc.ayarlar';

/// İkinci görüşün gideceği yer.
enum IkinciGorusKaynagi {
  claude('claude'),
  ollama('ollama');

  const IkinciGorusKaynagi(this.anahtar);
  final String anahtar;
}

class KocAyarlari {
  const KocAyarlari({
    this.model = KocModelSecimi.sonnet,
    this.gunlukSinir = varsayilanGunlukSinir,
    this.ikinciGorus = IkinciGorusKaynagi.claude,
    this.ollamaAdres = '',
    this.ollamaModel = 'llama3.1',
    this.hizli = false,
    this.web = true,
  });

  final KocModelSecimi model;
  final int gunlukSinir;
  final IkinciGorusKaynagi ikinciGorus;

  /// Yerel ağ adresi "192.168.1.20" ya da "192.168.1.20:11434".
  final String ollamaAdres;
  final String ollamaModel;

  /// Hızlı cevap: koç cevaplamadan önce daha az düşünür (`effort: low`). Varsayılan kapalı.
  final bool hizli;

  /// Koç gerektiğinde web'de arayabilir (günlük sınır `webGunlukSinir`). Varsayılan açık.
  final bool web;

  /// Claude'a giden düşünme düzeyi.
  String get effort => hizli ? 'low' : 'medium';

  KocAyarlari copyWith({KocModelSecimi? model, int? gunlukSinir, IkinciGorusKaynagi? ikinciGorus, String? ollamaAdres, String? ollamaModel, bool? hizli, bool? web}) =>
      KocAyarlari(
        model: model ?? this.model,
        gunlukSinir: gunlukSinir ?? this.gunlukSinir,
        ikinciGorus: ikinciGorus ?? this.ikinciGorus,
        ollamaAdres: ollamaAdres ?? this.ollamaAdres,
        ollamaModel: ollamaModel ?? this.ollamaModel,
        hizli: hizli ?? this.hizli,
        web: web ?? this.web,
      );

  String toJson() => jsonEncode({
        'model': model.anahtar,
        'gunluk_sinir': gunlukSinir,
        'ikinci_gorus': ikinciGorus.anahtar,
        'ollama_adres': ollamaAdres,
        'ollama_model': ollamaModel,
        'hizli': hizli,
        'web': web,
      });

  /// Bozuk/eksik JSON varsayılana düşer (hata fırlatmaz).
  static KocAyarlari ayristir(String? json) {
    if (json == null || json.isEmpty) return const KocAyarlari();
    try {
      final j = jsonDecode(json);
      if (j is! Map) return const KocAyarlari();
      final sinir = j['gunluk_sinir'];
      return KocAyarlari(
        model: KocModelSecimi.coz(j['model'] as String?),
        gunlukSinir: sinir is int && sinir >= 0 ? sinir : varsayilanGunlukSinir,
        ikinciGorus: j['ikinci_gorus'] == 'ollama' ? IkinciGorusKaynagi.ollama : IkinciGorusKaynagi.claude,
        ollamaAdres: j['ollama_adres'] is String ? j['ollama_adres'] as String : '',
        ollamaModel: j['ollama_model'] is String && (j['ollama_model'] as String).isNotEmpty ? j['ollama_model'] as String : 'llama3.1',
        hizli: j['hizli'] == true,
        web: j['web'] != false,
      );
    } on FormatException {
      return const KocAyarlari();
    }
  }
}
