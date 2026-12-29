import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';

/// Koç cevap yazarken uygulamadan çıkılınca süreci kısa süre ayakta tutar
/// (Android kısa ön plan servisi, tool/cevap_servisi_patch.dart). Android izin vermezse sessizce
/// geçilir: yarıda kalan cevap uygulama açılınca sürer.
abstract class KocArkaPlan {
  void basla();
  void bitir();
}

class KocArkaPlanYok implements KocArkaPlan {
  const KocArkaPlanYok();
  @override
  void basla() {}
  @override
  void bitir() {}
}

class AndroidKocArkaPlan implements KocArkaPlan {
  static const _ch = MethodChannel('kocum/cevap');
  bool _acik = false;

  Future<void> _cagir(String ad) async {
    try {
      await _ch.invokeMethod<Object?>(ad);
    } catch (_) {}
  }

  @override
  void basla() {
    if (_acik) return;
    _acik = true;
    unawaited(_cagir('basla'));
  }

  @override
  void bitir() {
    if (!_acik) return;
    _acik = false;
    unawaited(_cagir('bitir'));
  }
}

/// Web adresini telefonun tarayıcısında açar. Yalnız öğrenci "Aç"a basınca çağrılır.
Future<bool> baglantiAc(String adres) async {
  try {
    return await const MethodChannel('kocum/cevap').invokeMethod<bool>('baglanti', adres) ?? false;
  } catch (_) {
    return false;
  }
}

final kocArkaPlanProvider = Provider<KocArkaPlan>((ref) => isAndroid ? AndroidKocArkaPlan() : const KocArkaPlanYok());
