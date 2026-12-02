/// Kalem gecikme günlüğü satırları (saf Dart). Yalnız "Kalem giriş tanısı" açıkken
/// (`PenDiag.enabled`) ve örneklenerek yazılır: kapalıyken dize bile kurulmaz.
///
/// Biçim (logcat: `adb logcat | grep KocumInk`):
/// `KocumInk <yüzey> <ölçüt> ms=<en kötü gecikme> n=<karedeki giriş sayısı>`
/// Yüzeyler: `B` (saf Flutter yolu), `yerel` (Kotlin Ink katmanı, etiket `KocumInk`),
/// ölçütler: `giris->vsync`, `giris->raster`. Not satırları: `KocumInk not <metin>`.
library;

class InkLatencyLog {
  InkLatencyLog({required this.enabled, required this.sink, this.every = 8});

  /// Günlük açık mı (her çağrıda okunur; ayar değişince hemen etkili olur).
  final bool Function() enabled;
  final void Function(String line) sink;

  /// Her kaçıncı ölçüm satırı yazılır (akıcılığı bozmamak için).
  final int every;

  final Map<String, int> _n = {};

  static String line(String surface, String metric, double ms, int n) =>
      'KocumInk $surface $metric ms=${ms.toStringAsFixed(1)} n=$n';

  /// Bir kare ölçümü; (yüzey, ölçüt) başına örneklenir.
  void frame(String surface, String metric, double ms, int n) {
    if (!enabled()) return;
    final key = '$surface $metric';
    final c = _n[key] ?? 0;
    _n[key] = c + 1;
    if ((c % every) != 0) return;
    sink(line(surface, metric, ms, n));
  }

  /// Serbest not (hangi yüzey etkin, vb.); örneklenmez.
  void note(String text) {
    if (!enabled()) return;
    sink('KocumInk not $text');
  }
}
