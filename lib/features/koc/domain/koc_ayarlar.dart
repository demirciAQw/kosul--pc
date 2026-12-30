/// Koç ayarları (saf Dart). `app_meta`'da `koc.ayarlar` anahtarında JSON; API anahtarı BURADA DEĞİL.
library;

import 'dart:convert';

import 'coach_model.dart';
import 'koc_kullanim.dart';
import 'koc_web.dart' show webGunlukSinir;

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
    this.gunlukSent = varsayilanGunlukSent,
    this.ikinciGorus = IkinciGorusKaynagi.claude,
    this.ollamaAdres = '',
    this.ollamaModel = 'llama3.1',
    this.hizli = false,
    this.web = true,
    this.webSinir = webGunlukSinir,
    this.hazir = false,
    this.yerel = true,
  });

  final KocModelSecimi model;

  /// Günlük harcama sınırı, sent (0: sınırsız).
  final int gunlukSent;
  final IkinciGorusKaynagi ikinciGorus;

  /// Yerel ağ adresi "192.168.1.20" ya da "192.168.1.20:11434".
  final String ollamaAdres;
  final String ollamaModel;

  /// Hızlı cevap: koç cevaplamadan önce daha az düşünür (`effort: low`). Varsayılan kapalı.
  final bool hizli;

  /// Koç gerektiğinde web'de arayabilir (günde en çok [webSinir] arama). Varsayılan açık.
  final bool web;
  final int webSinir;

  /// Aralarda hazır tut: önbellek sen yazmadığın saatlerde tazelenir (koc_sicak.dart). Varsayılan kapalı.
  final bool hazir;

  /// Basit işleri telefon yapar: alarm, ders ve ödev listesi, düz hatırlatmalar Claude'a gitmez. Varsayılan açık.
  final bool yerel;

  /// Claude'a giden düşünme düzeyi.
  String get effort => hizli ? 'low' : 'medium';

  KocAyarlari copyWith({KocModelSecimi? model, int? gunlukSent, IkinciGorusKaynagi? ikinciGorus, String? ollamaAdres, String? ollamaModel, bool? hizli, bool? web, int? webSinir, bool? hazir, bool? yerel}) =>
      KocAyarlari(
        model: model ?? this.model,
        gunlukSent: gunlukSent ?? this.gunlukSent,
        ikinciGorus: ikinciGorus ?? this.ikinciGorus,
        ollamaAdres: ollamaAdres ?? this.ollamaAdres,
        ollamaModel: ollamaModel ?? this.ollamaModel,
        hizli: hizli ?? this.hizli,
        web: web ?? this.web,
        webSinir: webSinir ?? this.webSinir,
        hazir: hazir ?? this.hazir,
        yerel: yerel ?? this.yerel,
      );

  String toJson() => jsonEncode({
        'model': model.anahtar,
        'gunluk_sent': gunlukSent,
        'ikinci_gorus': ikinciGorus.anahtar,
        'ollama_adres': ollamaAdres,
        'ollama_model': ollamaModel,
        'hizli': hizli,
        'web': web,
        'web_sinir': webSinir,
        'hazir': hazir,
        'yerel': yerel,
      });

  /// Bozuk/eksik JSON varsayılana düşer (hata fırlatmaz).
  static KocAyarlari ayristir(String? json) {
    if (json == null || json.isEmpty) return const KocAyarlari();
    try {
      final j = jsonDecode(json);
      if (j is! Map) return const KocAyarlari();
      final sent = j['gunluk_sent'], webSinir = j['web_sinir'];
      return KocAyarlari(
        model: KocModelSecimi.coz(j['model'] as String?),
        // 10.12'den önce sınır token sayısıydı; yalnız "sınırsız" seçimi taşınır.
        gunlukSent: sent is int && sent >= 0 ? sent : (sent == null && j['gunluk_sinir'] == 0 ? 0 : varsayilanGunlukSent),
        ikinciGorus: j['ikinci_gorus'] == 'ollama' ? IkinciGorusKaynagi.ollama : IkinciGorusKaynagi.claude,
        ollamaAdres: j['ollama_adres'] is String ? j['ollama_adres'] as String : '',
        ollamaModel: j['ollama_model'] is String && (j['ollama_model'] as String).isNotEmpty ? j['ollama_model'] as String : 'llama3.1',
        hizli: j['hizli'] == true,
        web: j['web'] != false,
        webSinir: webSinir is int && webSinir > 0 ? webSinir : webGunlukSinir,
        hazir: j['hazir'] == true,
        yerel: j['yerel'] != false,
      );
    } on FormatException {
      return const KocAyarlari();
    }
  }
}
