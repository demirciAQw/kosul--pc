import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';

/// Telefonun ses hizmetinin durumu. [hizmet]: konuşmayı yazıya çeviren uygulamanın adı ("Google").
typedef SesDurumu = ({bool tanima, bool izin, String? hizmet});

sealed class SesOlayi {
  const SesOlayi();
}

/// Mikrofon açıldı.
class SesHazir extends SesOlayi {
  const SesHazir();
}

/// Konuşma sürerken yazıya çevrilen kısım.
class SesKismi extends SesOlayi {
  const SesKismi(this.metin);
  final String metin;
}

/// Bir konuşma bitti (kısa sessizlikten sonra).
class SesSon extends SesOlayi {
  const SesSon(this.metin);
  final String metin;
}

/// Sesin yüksekliği, 0–1.
class SesSeviyesi extends SesOlayi {
  const SesSeviyesi(this.oran);
  final double oran;
}

enum SesHatasi {
  /// Konuşma duyulmadı: hata değildir, dinleme biter.
  bos(''),
  ag('Konuşman yazıya çevrilemedi: internet yok ya da çok yavaş.'),
  izin('Mikrofon izni kapalı.'),
  dil('Telefonundaki ses tanıma Türkçeyi desteklemiyor.'),
  diger('Ses tanıma şu an çalışmadı. Birazdan yeniden dene.');

  const SesHatasi(this.metin);
  final String metin;

  /// Android `SpeechRecognizer` hata kodları.
  static SesHatasi kod(int k) => switch (k) {
        6 || 7 => bos,
        1 || 2 || 4 => ag,
        9 => izin,
        12 || 13 => dil,
        _ => diger,
      };
}

class SesHata extends SesOlayi {
  const SesHata(this.hata);
  final SesHatasi hata;
}

/// [SesMotoru.oku] ile verilen parça bitti. [tamam] false: okunamadı; [dilYok]: telefonda Türkçe ses yok.
class SesOkundu extends SesOlayi {
  const SesOkundu(this.id, {this.tamam = true, this.dilYok = false});
  final String id;
  final bool tamam;
  final bool dilYok;
}

/// Konuşma tanıma ve okuma. Android'de telefonun kendi hizmetleri (tool/ses_patch.dart); testte sahtesi.
abstract class SesMotoru {
  Stream<SesOlayi> get olaylar;
  Future<SesDurumu> durum();
  Future<bool> izinIste();

  /// Tek bir konuşmayı dinler: sonunda [SesSon] ya da [SesHata] gelir. Önceki dinleme bırakılır.
  /// [sessizlikMs]: konuşma bitti sayılan sessizlik (telefonun hizmeti buna uymayabilir).
  Future<void> dinle({int sessizlikMs = 1500});

  /// Dinlemeyi bitirir; duyulan kısım [SesSon] ile gelir.
  Future<void> bitir();

  /// Dinlemeyi atar; olay gelmez.
  Future<void> birak();

  /// Parçayı okuma sırasına koyar; bitince [SesOkundu].
  Future<void> oku(String metin, String id);
  Future<void> sus();
  Future<void> ekranAcik(bool acik);

  /// [ses]: telefonun okuma sesi ayarları; değilse Koçum'un izin sayfası.
  Future<bool> ayarAc({required bool ses});
}

class TelefonSesi implements SesMotoru {
  TelefonSesi() {
    _kanal.setMethodCallHandler(_olay);
  }
  static const _kanal = MethodChannel('kocum/ses');
  final _olaylar = StreamController<SesOlayi>.broadcast();

  /// Süren dinlemenin sırası: bırakılanın geç gelen olayı yutulur.
  int? _no;

  /// Bazı telefonlarda hizmet hiç cevap vermeyebilir; mikrofon sonsuza kadar açık kalmasın.
  Timer? _nobetci;
  bool _hazir = false;
  String _kisim = '';
  static const cevapsizlik = Duration(seconds: 15);

  void _nobet() {
    _nobetci?.cancel();
    _nobetci = Timer(cevapsizlik, () {
      final (hazir, kisim) = (_hazir, _kisim);
      _no = -1;
      unawaited(birak());
      _olaylar.add(kisim.isNotEmpty ? SesSon(kisim) : SesHata(hazir ? SesHatasi.bos : SesHatasi.diger));
    });
  }

  @override
  Stream<SesOlayi> get olaylar => _olaylar.stream;

  Future<void> _olay(MethodCall c) async {
    if (c.method != 'olay') return;
    final a = (c.arguments as Map).cast<String, Object?>();
    if (a['no'] is int && _no != null && a['no'] != _no) return;
    final String metin = '${a['metin'] ?? ''}'.trim();
    final olay = switch (a['ad']) {
      'hazir' => const SesHazir(),
      'kismi' => SesKismi(metin),
      'son' => metin.isEmpty ? const SesHata(SesHatasi.bos) : SesSon(metin),
      // Android -2 ile 10 dB arası verir.
      'seviye' => SesSeviyesi((((a['db'] as num?) ?? 0).toDouble() + 2).clamp(0, 12) / 12),
      'hata' => SesHata(SesHatasi.kod(((a['kod'] as num?) ?? -1).toInt())),
      'okundu' => SesOkundu('${a['id']}'),
      'okunamadi' => SesOkundu('${a['id']}', tamam: false, dilYok: a['neden'] == 'dil'),
      _ => null,
    };
    switch (olay) {
      case SesHazir():
        _hazir = true;
      case SesKismi(:final metin) when metin != _kisim:
        _kisim = metin;
        if (_nobetci != null) _nobet();
      case SesSon() || SesHata():
        _nobetci?.cancel();
        _nobetci = null;
      default:
    }
    if (olay != null) _olaylar.add(olay);
  }

  Future<T?> _cagir<T>(String ad, [Object? a]) async {
    try {
      return await _kanal.invokeMethod<T>(ad, a);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<SesDurumu> durum() async {
    final m = await _cagir<Map<Object?, Object?>>('durum');
    return (tanima: m?['tanima'] == true, izin: m?['izin'] == true, hizmet: m?['hizmet'] as String?);
  }

  @override
  Future<bool> izinIste() async => await _cagir<bool>('izinIste') ?? false;
  @override
  Future<void> dinle({int sessizlikMs = 1500}) async {
    _no = null;
    _hazir = false;
    _kisim = '';
    _nobet();
    _no = await _cagir<int>('dinle', {'sessizlik': sessizlikMs});
  }

  @override
  Future<void> bitir() => _cagir<void>('bitir');
  @override
  Future<void> birak() {
    _nobetci?.cancel();
    _nobetci = null;
    return _cagir<void>('birak');
  }

  @override
  Future<void> oku(String metin, String id) => _cagir<void>('oku', {'metin': metin, 'id': id});
  @override
  Future<void> sus() => _cagir<void>('sus');
  @override
  Future<void> ekranAcik(bool acik) => _cagir<void>('ekran', acik);
  @override
  Future<bool> ayarAc({required bool ses}) async => await _cagir<bool>('ayar', ses ? 'ses' : 'uygulama') ?? false;
}

final sesMotoruProvider = Provider<SesMotoru>((ref) => TelefonSesi());

/// Mikrofon düğmeleri yalnız Android'de görünür. Testte geçersiz kılınabilir.
final sesAktifProvider = Provider<bool>((ref) => isAndroid);
