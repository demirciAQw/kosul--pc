import 'dart:convert';
import 'dart:io';

import '../domain/coach_model.dart';

/// Cevabı henüz tamamlanmamış tur: uygulama kapanırsa kaldığı yerden sürsün diye saklanır.
/// İstek AYNEN saklanır (düşünme blokları yalnız değişmeyen bir konuşmada geçerlidir); fotoğrafların
/// kendisi değil yolu yazılır. API anahtarı BURADA YOK.
class KocBekleyen {
  const KocBekleyen({
    required this.surum,
    required this.model,
    required this.zaman,
    required this.kanal,
    required this.mesajId,
    required this.islemId,
    required this.cevapId,
    required this.kurallar,
    required this.degisken,
    required this.turlar,
    required this.gizli,
    required this.devam,
    this.proje,
    this.yavas = '',
    this.birSaat = false,
    this.silinecek = const {},
    this.paylasim = const {},
    this.web = false,
    this.kucuk = false,
    this.devredilir = false,
  });

  /// Uygulama sürümü: kurallar ve araçlar sürümle değişir, eski sürümün turu sürdürülmez.
  final String surum;
  final String model;
  final DateTime zaman;
  final String kanal;
  final String mesajId;
  final String islemId;

  /// Koç cevabının mesaj kimliği önceden bellidir: cevap iki kez yazılamaz.
  final String cevapId;
  final String kurallar;
  final String degisken;

  /// Görselsiz turlar (ek yolları durur; görseller açılışta dosyadan yeniden yüklenir).
  final List<KocTur> turlar;

  /// O anki gizli kayıtlar: sonradan bir şey gizlendiyse saklanan istek bir daha GİTMEZ.
  final Set<String> gizli;
  final KocDevam devam;

  /// İsteğin proje bölümü (varsa).
  final String? proje;

  /// [KocIstek.yavas] ve [KocIstek.birSaat].
  final String yavas;
  final bool birSaat;

  /// Cevap yeniden yazılıyorsa, yenisi gelince silinecek eski cevap.
  final Set<String> silinecek;

  /// İstek kurulurken paylaşımı açık olan sağlık türleri: biri sonradan kapatıldıysa istek GİTMEZ.
  final Set<String> paylasim;

  /// Araç listesinde web araması var mıydı (sürdürülen istekte liste aynı kalmalı).
  final bool web;

  /// [KocIstek.kucuk] ve [KocIstek.devredilir].
  final bool kucuk;
  final bool devredilir;

  Map<String, Object?> toJson() => {
        'surum': surum,
        'model': model,
        'zaman': zaman.millisecondsSinceEpoch,
        'kanal': kanal,
        'mesaj': mesajId,
        'islem': islemId,
        'cevap': cevapId,
        'kurallar': kurallar,
        'degisken': degisken,
        'turlar': [for (final t in turlar) {'rol': t.rol, 'metin': t.metin, 'ekler': t.ekler}],
        'gizli': [...gizli],
        'devam': devam.toJson(),
        if (proje != null) 'proje': proje,
        if (yavas.isNotEmpty) 'yavas': yavas,
        if (birSaat) 'birSaat': true,
        if (silinecek.isNotEmpty) 'silinecek': [...silinecek],
        if (paylasim.isNotEmpty) 'paylasim': [...paylasim],
        if (web) 'web': true,
        if (kucuk) 'kucuk': true,
        if (devredilir) 'devredilir': true,
      };

  factory KocBekleyen.fromJson(Map<String, Object?> j) => KocBekleyen(
        surum: j['surum'] as String,
        model: j['model'] as String,
        zaman: DateTime.fromMillisecondsSinceEpoch(j['zaman'] as int),
        kanal: j['kanal'] as String,
        mesajId: j['mesaj'] as String,
        islemId: j['islem'] as String,
        cevapId: j['cevap'] as String,
        kurallar: j['kurallar'] as String,
        degisken: j['degisken'] as String,
        turlar: [
          for (final t in (j['turlar'] as List).cast<Map<String, Object?>>())
            KocTur(t['rol'] as String, t['metin'] as String, ekler: (t['ekler'] as List).cast<String>()),
        ],
        gizli: {...(j['gizli'] as List).cast<String>()},
        devam: KocDevam.fromJson(j['devam'] as Map<String, Object?>),
        proje: j['proje'] as String?,
        yavas: j['yavas'] as String? ?? '',
        birSaat: j['birSaat'] == true,
        silinecek: {...(j['silinecek'] as List? ?? const []).cast<String>()},
        paylasim: {...(j['paylasim'] as List? ?? const []).cast<String>()},
        web: j['web'] == true,
        kucuk: j['kucuk'] == true,
        devredilir: j['devredilir'] == true,
      );
}

/// Tek dosya (uygulamanın önbellek klasörü: Google yedeğine ve yedek ZIP'ine girmez).
/// Depo hatası sohbeti ASLA bozmaz: saklanamazsa yalnız kaldığı yerden sürme olmaz.
class KocBekleyenDeposu {
  KocBekleyenDeposu(this._dosya);
  final File _dosya;
  Future<void> _sira = Future.value();

  /// Yazma ve silmeler sırayla çalışır.
  Future<void> _sirala(Future<void> Function() is_) => _sira = _sira.then((_) async {
        try {
          await is_();
        } catch (_) {}
      });

  Future<void> yaz(KocBekleyen b) {
    final metin = jsonEncode(b.toJson());
    return _sirala(() async {
      final gecici = File('${_dosya.path}.tmp');
      await gecici.writeAsString(metin, flush: true);
      await gecici.rename(_dosya.path);
    });
  }

  Future<void> sil() => _sirala(() async {
        if (await _dosya.exists()) await _dosya.delete();
      });

  Future<KocBekleyen?> oku() async {
    await _sira;
    try {
      if (!await _dosya.exists()) return null;
      return KocBekleyen.fromJson(jsonDecode(await _dosya.readAsString()) as Map<String, Object?>);
    } catch (_) {
      await sil(); // bozuk ya da eski biçim
      return null;
    }
  }
}
