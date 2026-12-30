import 'dart:convert';
import 'dart:io';

import '../domain/koc_sicak.dart';

/// Son isteğin başı ve tazelemenin durumu. Tek dosya, uygulamanın önbellek klasöründe: yedeğe ve
/// eşitlemeye girmez, API anahtarı içermez. Kaybolursa yalnız bir sonraki mesaj baştan yüklenir.
class KocSicakDeposu {
  KocSicakDeposu(this._dosya);

  /// Null: yalnız bellekte (test ve dosya verilmeyen ortam).
  final File? _dosya;
  Map<String, Object?> _bellek = const {};
  Future<void> _sira = Future.value();

  Future<Map<String, Object?>> _oku() async {
    final f = _dosya;
    if (f == null) return _bellek;
    try {
      return await f.exists() ? jsonDecode(await f.readAsString()) as Map<String, Object?> : const {};
    } catch (_) {
      return const {};
    }
  }

  Future<void> _degistir(Map<String, Object?> Function(Map<String, Object?>) f) => _sira = _sira.then((_) async {
        try {
          final yeni = f({...await _oku()});
          final d = _dosya;
          if (d == null) {
            _bellek = yeni;
            return;
          }
          final gecici = File('${d.path}.tmp');
          await gecici.writeAsString(jsonEncode(yeni), flush: true);
          await gecici.rename(d.path);
        } catch (_) {}
      });

  Future<KocSicak?> oku() async {
    await _sira;
    try {
      final j = (await _oku())['istek'];
      return j is Map<String, Object?> ? KocSicak.fromJson(j) : null;
    } catch (_) {
      await sil(); // bozuk ya da eski biçim
      return null;
    }
  }

  Future<void> yaz(KocSicak s) => _degistir((j) => j..['istek'] = s.toJson());
  Future<void> sil() => _degistir((j) => j..remove('istek'));

  Future<SicakDurum> durum() async {
    await _sira;
    try {
      final j = (await _oku())['durum'];
      return j is Map<String, Object?> ? SicakDurum.fromJson(j) : const SicakDurum();
    } catch (_) {
      return const SicakDurum();
    }
  }

  Future<void> durumYaz(SicakDurum d) => _degistir((j) => j..['durum'] = d.toJson());
}
