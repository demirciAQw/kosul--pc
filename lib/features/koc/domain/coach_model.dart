/// Koç modeli arayüzü ve ortak türler (saf Dart).
library;

import 'dart:async';

import '../../claude_api/domain/claude_request.dart';
import '../../claude_api/domain/sse.dart';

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
  const KocIstek({required this.kurallar, required this.degisken, required this.mesajlar, this.yavas = '', this.birSaat = false, this.araclar = const [], this.aracCalistir, this.proje, this.tekSefer = false, this.pencereIlk, this.onbelleksiz = false, this.kucuk = false, this.devredilir = false});

  /// Değişmeyen sistem istemi (cache_control buraya konur).
  final String kurallar;

  /// Seyrek değişen bağlam (Hakkımda, hedef, takvim, kitaplar, bilgiler, eski özetler): konuşmadan
  /// ÖNCE gider ve önbelleğe girer.
  final String yavas;

  /// Önbellek bir saat tutulsun (mesaj araları 5 dakikayı aşan öğrencide ucuz olan budur).
  final bool birSaat;

  /// Şu an + özet + işler + ek bağlam. Her istekte değişir; modele son öğrenci mesajından SONRA gider ki
  /// önündeki konuşma önbellekte kalsın.
  final String degisken;

  /// Sohbetin bağlı olduğu projenin yönergesi ve dosyaları (sohbet boyunca sabit, önbelleğe girer).
  final String? proje;

  /// Geçmişsiz tek istek (ikinci görüş): konuşma önbelleğe yazılmaz.
  final bool tekSefer;
  final List<KocTur> mesajlar;

  /// Olduğu gibi giden ilk mesajın kimliği (istek gövdesine girmez).
  final String? pencereIlk;

  /// Bu istek önbelleğe yazmaz: ardından yakında mesaj beklenmiyor (yazma ücreti geri dönmez).
  final bool onbelleksiz;

  /// Küçük model (Haiku) cevaplar; [devredilir]: zor bulursa hiçbir şey yazmadan güçlü modele bırakır.
  final bool kucuk;
  final bool devredilir;

  /// Koçun araçları (boşsa araçsız istek, örn. ikinci görüş).
  final List<ClaudeToolDef> araclar;

  /// Araç çağrısını çalıştırır. Null ise araç çağrıları hata sonucu döner.
  final Future<KocAracCevabi> Function(String ad, Map<String, Object?> girdi)? aracCalistir;
}

/// Araç çağrısının Claude'a dönecek sonucu ve (yazan araçta) sohbet satırı.
class KocAracCevabi {
  const KocAracCevabi(this.metin, {this.hata = false, this.ozet, this.gorseller = const [], this.bilsin = false});
  final String metin;
  final bool hata;

  /// Kayıt yazıldı ama sonucu koçun söylediğinden farklı ([metin]): alarm kuruldu ama çalmayacak gibi.
  final bool bilsin;
  final String? ozet;

  /// `soru_ac` gibi araçların döndürdüğü fotoğraflar (tool_result içine görsel blok olarak girer).
  final List<KocGorsel> gorseller;
}

/// Claude'a giden bir ek: görsel (image/jpeg, image/png, image/webp, image/gif), PDF
/// (application/pdf, base64) ya da düz metin belgesi (text/plain, [metin] ile).
class KocGorsel {
  const KocGorsel({required this.mediaType, this.base64 = '', this.metin, this.etiket, this.baslik});
  final String mediaType;
  final String base64;

  /// Yalnız text/plain belgede: belgenin metni.
  final String? metin;

  /// Görselden önce giden kısa metin (örn. "soru 0193…: soru fotoğrafı").
  final String? etiket;

  /// Belgenin başlığı (dosya adı).
  final String? baslik;

  bool get belge => !mediaType.startsWith('image/');

  Map<String, Object?> blok() {
    if (mediaType == 'application/pdf') {
      return {
        'type': 'document',
        'source': {'type': 'base64', 'media_type': mediaType, 'data': base64},
        if (baslik != null) 'title': baslik,
      };
    }
    if (mediaType == 'text/plain') {
      return {
        'type': 'document',
        'source': {'type': 'text', 'media_type': 'text/plain', 'data': metin ?? ''},
        if (baslik != null) 'title': baslik,
      };
    }
    return {
      'type': 'image',
      'source': {'type': 'base64', 'media_type': mediaType, 'data': base64},
    };
  }
}

/// Sohbet ekinin görsel türü (uzantıdan); desteklenmiyorsa null.
String? sohbetEkTuru(String yol) => switch (yol.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => null,
    };

/// Görselin GERÇEK türü (ilk baytlardan); tanınmıyorsa null. Seçici küçülttüğü PNG'yi JPEG olarak
/// yazıp adını .png bırakabilir; tür uymazsa Claude isteği 400 ile reddeder.
String? gorselTuruBayttan(List<int> b) {
  bool bas(List<int> imza, [int kayma = 0]) {
    if (b.length < kayma + imza.length) return false;
    for (var i = 0; i < imza.length; i++) {
      if (b[kayma + i] != imza[i]) return false;
    }
    return true;
  }

  if (bas(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (bas(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (bas(const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (bas(const [0x52, 0x49, 0x46, 0x46]) && bas(const [0x57, 0x45, 0x42, 0x50], 8)) return 'image/webp';
  return null;
}

/// Görsel blokları ve metni tek içerik listesinde birleştirir (etiket görselden önce).
List<Map<String, Object?>> gorselliIcerik(String metin, List<KocGorsel> gorseller) => [
      for (final g in gorseller) ...[
        if (g.etiket != null) {'type': 'text', 'text': g.etiket},
        g.blok(),
      ],
      if (metin.isNotEmpty) {'type': 'text', 'text': metin},
    ];

/// Bir konuşma turu: [rol] `user` | `assistant`. [gorseller] yalnız SON kullanıcı turunda
/// (bu mesajla eklenen fotoğraflar) dolu olur; eski turlarda ek yolları metinde yazar.
class KocTur {
  const KocTur(this.rol, this.metin, {this.gorseller = const [], this.ekler = const []});
  final String rol;
  final String metin;
  final List<KocGorsel> gorseller;

  /// Bu turdaki öğrenci mesajlarının ek yolları (görsel yüklemek için; istek gövdesine girmez).
  final List<String> ekler;

  KocTur gorselli(List<KocGorsel> g) => KocTur(rol, metin, gorseller: g, ekler: ekler);
}

class KocToken {
  const KocToken({this.input = 0, this.output = 0, this.cacheRead = 0, this.cacheCreation = 0, this.cacheSaat});
  final int input;
  final int output;
  final int cacheRead;
  final int cacheCreation;

  /// [cacheCreation]'ın bir saat tutulan kısmı; bilinmiyorsa null.
  final int? cacheSaat;
}

class KocYanit {
  const KocYanit({
    required this.metin,
    required this.model,
    required this.kaynak,
    this.token = const KocToken(),
    this.reddedildi = false,
    this.kesildi = false,
    this.islemler = const [],
    this.istek = 1,
    this.devret = false,
  });
  final String metin;
  final String model;

  /// `claude` | `ollama`.
  final String kaynak;
  final KocToken token;
  final bool reddedildi;
  final bool kesildi;

  /// Küçük model cevaplamadı: mesaj güçlü modele gitmeli.
  final bool devret;

  /// Bu yanıt için giden istek sayısı.
  final int istek;

  /// Bu yanıtta koçun yaptığı değişiklikler (kısa Türkçe satırlar).
  final List<String> islemler;
}

/// Yarıda kalan bir turun o ana kadarki hali: tamamlanmış araç döngüleri (asistan turu + araç
/// sonuçları), yazılan metin parçaları ve yapılan işlemler. Aynı [KocIstek] ile `yanitla(devam:)`
/// çağrılınca KALDIĞI DÖNGÜDEN sürer; çalışmış araçlar yeniden çalışmaz.
class KocDevam {
  KocDevam();
  final List<ClaudeChatMessage> ek = [];
  final List<String> metinler = [];
  final List<String> islemler = [];
  int dongu = 0;

  /// Bu tur için Claude'a giden istek sayısı (yeniden denemeler dahil).
  int istek = 0;

  /// Yarıda kalan araç adımı: asistan turu geldi, araçlar sırayla çalışıyor. Biten aracın sonucu
  /// [aracSonuclari]'na yazılır; uygulama kapansa da biten araç YENİDEN çalışmaz.
  List<Map<String, Object?>>? asistanBloklari;
  List<ClaudeToolUse> bekleyenAraclar = const [];
  final Map<String, Map<String, Object?>> aracSonuclari = {};

  /// Her tamamlanan adımdan sonra çağrılır (turu saklayan taraf verir).
  Future<void> Function()? kaydet;

  int input = 0, output = 0, cacheRead = 0, cacheCreation = 0, cacheSaat = 0;

  KocToken get token => KocToken(input: input, output: output, cacheRead: cacheRead, cacheCreation: cacheCreation, cacheSaat: cacheSaat);

  /// Son cevap geldi: uygulama kayıtları işlerken kapanırsa istek YENİDEN gitmez, buradan sürer.
  ({String model, bool reddedildi, bool kesildi})? bitti;

  /// Son cevabın blokları: kayıtlardan biri yazılamadıysa konuşma buradan sürer ([duzelt]).
  List<Map<String, Object?>>? sonBloklar;

  /// Düzeltme istendiyse ondan önceki yazıların sayısı ([metinler]); turda bir kez istenir.
  int? duzeltme;

  /// Bu turda web'e kaç kez soruldu ve cevabın dayandığı sayfalar.
  int webSorusu = 0;
  final List<String> kaynaklar = [];

  /// Son cevaptaki kayıtların sonucu koçun sandığı gibi olmadı: aynı turda bir kez düzelttirilir.
  /// false: düzeltme zaten istendi ya da cevap yarım.
  bool duzelt(String sorunlar) {
    final son = sonBloklar, b = bitti;
    if (duzeltme != null || son == null || son.isEmpty || b == null || b.kesildi || b.reddedildi) return false;
    ek
      ..add(ClaudeChatMessage('assistant', son))
      ..add(ClaudeChatMessage('user', '[Uygulama] $sorunlar'));
    duzeltme = metinler.length;
    sonBloklar = null;
    bitti = null;
    return true;
  }

  /// Ekranda şimdiye kadar akmış (tamamlanmış döngülerin) metni.
  String get yazilan => metinler.join('\n\n');

  Map<String, Object?> toJson() => {
        'ek': [for (final m in ek) {'rol': m.role, 'icerik': m.content}],
        'metinler': metinler,
        'islemler': islemler,
        'dongu': dongu,
        'istek': istek,
        'token': [input, output, cacheRead, cacheCreation, cacheSaat],
        if (bitti case final b?) 'bitti': [b.model, b.reddedildi, b.kesildi],
        if (sonBloklar != null) 'son': sonBloklar,
        if (duzeltme != null) 'duzeltme': duzeltme,
        if (webSorusu > 0) 'web': webSorusu,
        if (kaynaklar.isNotEmpty) 'kaynaklar': kaynaklar,
        if (aracSonuclari.isNotEmpty) 'sonuclar': aracSonuclari,
        if (asistanBloklari != null) ...{
          'asistan': asistanBloklari,
          'araclar': [for (final t in bekleyenAraclar) {'id': t.id, 'ad': t.name, 'girdi': t.input, 'hata': t.inputError}],
        },
      };

  factory KocDevam.fromJson(Map<String, Object?> j) {
    final d = KocDevam();
    for (final m in (j['ek'] as List).cast<Map<String, Object?>>()) {
      d.ek.add(ClaudeChatMessage(m['rol'] as String, m['icerik'] as Object));
    }
    d.metinler.addAll((j['metinler'] as List).cast<String>());
    d.islemler.addAll((j['islemler'] as List).cast<String>());
    d.dongu = j['dongu'] as int;
    d.istek = j['istek'] as int;
    final t = (j['token'] as List).cast<int>();
    d.input = t[0];
    d.output = t[1];
    d.cacheRead = t[2];
    d.cacheCreation = t[3];
    d.cacheSaat = t.length > 4 ? t[4] : 0;
    if (j['asistan'] is List) {
      d.asistanBloklari = (j['asistan'] as List).cast<Map<String, Object?>>();
      d.bekleyenAraclar = [
        for (final a in (j['araclar'] as List).cast<Map<String, Object?>>())
          ClaudeToolUse(id: a['id'] as String, name: a['ad'] as String, input: a['girdi'] as Map<String, Object?>, inputError: a['hata'] == true),
      ];
    }
    (j['sonuclar'] as Map<String, Object?>? ?? const {}).forEach((k, v) => d.aracSonuclari[k] = v as Map<String, Object?>);
    if (j['bitti'] case final List b) d.bitti = (model: b[0] as String, reddedildi: b[1] as bool, kesildi: b[2] as bool);
    d.sonBloklar = (j['son'] as List?)?.cast<Map<String, Object?>>();
    d.duzeltme = j['duzeltme'] as int?;
    d.webSorusu = j['web'] as int? ?? 0;
    d.kaynaklar.addAll((j['kaynaklar'] as List? ?? const []).cast<String>());
    return d;
  }
}

/// Öğrenci "Durdur" dedi. Bir kez istenir, geri alınmaz.
class KocIptal {
  final _c = Completer<void>();
  bool get istendi => _c.isCompleted;
  Future<void> get olunca => _c.future;
  void iste() {
    if (!_c.isCompleted) _c.complete();
  }
}

/// Yanıt öğrencinin isteğiyle durdu; [devam]'daki işlemler yapılmıştır.
class KocDurduruldu implements Exception {
  const KocDurduruldu(this.devam);
  final KocDevam devam;
}

/// Akış birkaç denemeye rağmen koptu. [neden] kullanıcıya gösterilen hata, [devam] sürdürme durumu.
class KocYarimKaldi implements Exception {
  const KocYarimKaldi(this.neden, this.devam);
  final Object neden;
  final KocDevam devam;

  @override
  String toString() => 'KocYarimKaldi($neden, döngü ${devam.dongu}, işlem ${devam.islemler.length})';
}

/// Koç çalışırken ekranda gösterilen kısa adım (araç adından). Gizli kayıtlar (çizelge, takip,
/// okul) ve okuma araçları "düşünüyor" olarak görünür: ne kaydettiği ekrana dökülmez.
String kocAdimEtiketi(String aracAdi) => switch (aracAdi) {
      'takvim_ekle' || 'takvim_toplu_ekle' || 'takvim_guncelle' => 'Takvimi düzenliyor…',
      'kitap_ekle' => 'Kitap ekliyor…',
      'yapilacak_ekle' || 'yapilacak_guncelle' => 'Yapılacakları düzenliyor…',
      'not_ekle' || 'not_duzenle' => 'Not alıyor…',
      'soru_ac' => 'Fotoğrafa bakıyor…',
      'dosya_ac' => 'Dosyaya bakıyor…',
      'sohbet_oku' => 'Eski konuşmalara bakıyor…',
      'web_ara' => 'Web\'de arıyor…',
      'oturum_hazirla' => 'Oturumu hazırlıyor…',
      _ => 'Düşünüyor…',
    };

abstract class CoachModel {
  String get kaynak;

  /// [onText]: yeni metin parçası. [onSifirla]: yarıda kalan döngü yeniden denendi; ekrandaki akan
  /// metin verilen metne dönmeli. [onAdim]: kısa durum satırı (null: metin akıyor).
  /// [devam]: [KocYarimKaldi] ile dönen durumdan sürdür. [iptal] istenince [KocDurduruldu] atılır.
  Future<KocYanit> yanitla(KocIstek istek,
      {void Function(String parca)? onText, void Function(String metin)? onSifirla, void Function(String? adim)? onAdim, KocDevam? devam, KocIptal? iptal});
}
