import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ses_motoru.dart';

/// Sesle yazma. [sahip]: hangi alan dinliyor (aynı anda tek alan); null: kapalı.
class DikteDurumu {
  const DikteDurumu({this.sahip, this.seviye = 0, this.hata});
  final Object? sahip;

  /// Sesin yüksekliği, 0–1.
  final double seviye;
  final SesHatasi? hata;
}

/// Konuşma parça parça yazıya çevrilir; öğrenci durdurana ya da uzun süre susana kadar dinleme yenilenir.
/// Hiçbir şey kendiliğinden gönderilmez: yazı alana düşer, öğrenci düzeltir.
class Dikte extends Notifier<DikteDurumu> {
  StreamSubscription<SesOlayi>? _abone;
  void Function(String metin)? _yaz;
  final _parcalar = <String>[];
  int _bos = 0;
  bool _bitiyor = false;

  /// Üst üste bu kadar sessiz dinlemeden sonra kapanır.
  static const enCokBos = 2;

  @override
  DikteDurumu build() {
    ref.onDispose(() => _abone?.cancel());
    return const DikteDurumu();
  }

  /// [yaz]: o ana kadar söylenenin tamamı, her değişiklikte. İzin verilmiş olmalı ([sesIzniAl]).
  Future<void> basla(Object sahip, void Function(String metin) yaz) async {
    await birak();
    final motor = ref.read(sesMotoruProvider);
    _parcalar.clear();
    _bos = 0;
    _bitiyor = false;
    _yaz = yaz;
    _abone = motor.olaylar.listen(_olay);
    state = DikteDurumu(sahip: sahip);
    await motor.dinle(sessizlikMs: 3000);
  }

  void _olay(SesOlayi o) {
    if (state.sahip == null) return;
    final motor = ref.read(sesMotoruProvider);
    switch (o) {
      case SesKismi(:final metin):
        if (metin.isNotEmpty) _yaz?.call([..._parcalar, metin].join(' '));
      case SesSon(:final metin):
        _bos = 0;
        _parcalar.add(metin);
        _yaz?.call(_parcalar.join(' '));
        _bitiyor ? unawaited(birak()) : unawaited(motor.dinle(sessizlikMs: 3000));
      case SesHata(:final hata):
        if (hata == SesHatasi.bos && !_bitiyor && ++_bos < enCokBos) {
          unawaited(motor.dinle(sessizlikMs: 3000));
        } else {
          unawaited(birak(hata: hata == SesHatasi.bos ? null : hata));
        }
      case SesSeviyesi(:final oran):
        state = DikteDurumu(sahip: state.sahip, seviye: oran);
      case SesHazir() || SesOkundu():
        break;
    }
  }

  /// Durdur: son söz de yazılır.
  Future<void> bitir() async {
    if (state.sahip == null || _bitiyor) return;
    _bitiyor = true;
    await ref.read(sesMotoruProvider).bitir();
    // Hizmet cevap vermezse açık kalmasın.
    final sahip = state.sahip;
    Timer(const Duration(seconds: 3), () {
      if (_bitiyor && identical(state.sahip, sahip) && sahip != null) unawaited(birak());
    });
  }

  /// Yalnız [sahip] dinliyorsa bırakır (alanı ekrandan kalktı).
  Future<void> birakirsa(Object sahip) async {
    if (ref.mounted && identical(state.sahip, sahip)) await birak();
  }

  /// Hemen kapanır (yazılan kalır).
  Future<void> birak({SesHatasi? hata}) async {
    final acikti = state.sahip != null;
    unawaited(_abone?.cancel());
    _abone = null;
    _yaz = null;
    _bitiyor = false;
    state = DikteDurumu(hata: hata);
    if (acikti) await ref.read(sesMotoruProvider).birak();
  }
}

final dikteProvider = NotifierProvider<Dikte, DikteDurumu>(Dikte.new);
