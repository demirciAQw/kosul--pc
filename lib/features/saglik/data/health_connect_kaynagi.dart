import 'package:flutter/services.dart';

import '../domain/saglik.dart';
import '../domain/saglik_kaynagi.dart';

/// Android: `kocum/health` kanalı (tool/health_patch.dart). Salt okuma.
class HealthConnectKaynagi implements SaglikKaynagi {
  const HealthConnectKaynagi();
  static const _kanal = MethodChannel('kocum/health');
  static const _yok = SaglikKaynakDurumu(hazirlik: SaglikHazirlik.yok);

  @override
  bool get destekleniyor => true;

  Future<T?> _cagir<T>(String ad, [Map<String, Object?>? girdi]) async {
    try {
      return await _kanal.invokeMethod<T>(ad, girdi);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  SaglikKaynakDurumu _durum(Map<Object?, Object?>? m) {
    if (m == null) return _yok;
    final izinler = m['izinler'];
    return SaglikKaynakDurumu(
      hazirlik: switch (m['hazirlik']) {
        'hazir' => SaglikHazirlik.hazir,
        'kur' => SaglikHazirlik.kur,
        _ => SaglikHazirlik.yok,
      },
      izinler: {
        if (izinler is List)
          for (final t in SaglikTuru.values)
            if (izinler.contains(t.anahtar)) t,
      },
    );
  }

  @override
  Future<SaglikKaynakDurumu> durum() async => _durum(await _cagir<Map<Object?, Object?>>('durum'));

  @override
  Future<SaglikKaynakDurumu> izinIste(Set<SaglikTuru> turler) async {
    final m = await _cagir<Map<Object?, Object?>>('izinIste', {'turler': [for (final t in turler) t.anahtar]});
    return m == null ? durum() : _durum(m);
  }

  static DateTime _an(Object? ms) => DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());

  static List<Map<Object?, Object?>> _liste(Object? o) => o is List ? o.whereType<Map<Object?, Object?>>().toList() : const [];

  @override
  Future<SaglikOkuma?> oku(DateTime bas, DateTime bit, Set<SaglikTuru> turler) async {
    final m = await _cagir<Map<Object?, Object?>>('oku', {
      'bas': bas.millisecondsSinceEpoch,
      'bit': bit.millisecondsSinceEpoch,
      'turler': [for (final t in turler) t.anahtar],
    });
    if (m == null) return null;
    return SaglikOkuma(
      uyku: [
        for (final x in _liste(m['uyku']))
          HamUyku(bas: _an(x['bas']), bit: _an(x['bit']), dk: (x['dk'] as num).toInt(), paket: x['paket'] as String? ?? ''),
      ],
      adim: [for (final x in _liste(m['adim'])) (x['gun'] as String, (x['n'] as num).toInt())],
      egzersiz: [for (final x in _liste(m['egzersiz'])) HamEgzersiz(bas: _an(x['bas']), bit: _an(x['bit']), tur: x['tur'] as String? ?? 'egzersiz')],
    );
  }

  @override
  Future<bool> izinAyariAc() async => await _cagir<bool>('izinAyari') ?? false;
  @override
  Future<bool> magazaAc() async => await _cagir<bool>('magaza') ?? false;
  @override
  Future<bool> saatUygulamasiAc() async => await _cagir<bool>('saatUygulamasi') ?? false;
}
