/// Koç modeli arayüzü ve ortak türler (saf Dart).
library;

import '../../claude_api/domain/claude_request.dart';

/// Ayarlardan seçilen Claude modeli. Varsayılan Sonnet.
enum KocModelSecimi {
  sonnet('sonnet', claudeSonnetModel, 'Sonnet'),
  opus('opus', claudeOpusModel, 'Opus'),
  fable('fable', claudeFableModel, 'Fable');

  const KocModelSecimi(this.anahtar, this.modelKimligi, this.ad);
  final String anahtar;
  final String modelKimligi;
  final String ad;

  static KocModelSecimi coz(String? anahtar) {
    for (final m in values) {
      if (m.anahtar == anahtar) return m;
    }
    return KocModelSecimi.sonnet;
  }
}

/// İkinci görüşte FARKLI kademe: Sonnet → Opus; Opus ve Fable → Sonnet.
KocModelSecimi ikinciGorusKademesi(KocModelSecimi ana) => ana == KocModelSecimi.sonnet ? KocModelSecimi.opus : KocModelSecimi.sonnet;

/// Bir modele giden istek: sabit kurallar (önbelleğe girer) + her istekte değişen blok + mesajlar.
class KocIstek {
  const KocIstek({required this.kurallar, required this.degisken, required this.mesajlar});

  /// Değişmeyen sistem istemi (cache_control buraya konur).
  final String kurallar;

  /// Hakkımda + özet + ek bağlam.
  final String degisken;
  final List<KocTur> mesajlar;
}

/// Bir konuşma turu: [rol] `user` | `assistant`.
class KocTur {
  const KocTur(this.rol, this.metin);
  final String rol;
  final String metin;
}

class KocToken {
  const KocToken({this.input = 0, this.output = 0, this.cacheRead = 0, this.cacheCreation = 0});
  final int input;
  final int output;
  final int cacheRead;
  final int cacheCreation;
}

class KocYanit {
  const KocYanit({required this.metin, required this.model, required this.kaynak, this.token = const KocToken(), this.reddedildi = false, this.kesildi = false});
  final String metin;
  final String model;

  /// `claude` | `ollama`.
  final String kaynak;
  final KocToken token;
  final bool reddedildi;
  final bool kesildi;
}

abstract class CoachModel {
  String get kaynak;
  Future<KocYanit> yanitla(KocIstek istek, {void Function(String parca)? onText});
}
