import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/ink/data/ink_latency_probe.dart';
import 'package:kocum/features/ink/data/ink_overlay_codec.dart';
import 'package:kocum/features/ink/domain/ink_latency_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('satır biçimi: KocumInk <yüzey> <ölçüt> ms=.. n=..', () {
    expect(InkLatencyLog.line('B', 'giris->vsync', 12.345, 3), 'KocumInk B giris->vsync ms=12.3 n=3');
  });

  test('kapalıyken hiçbir şey yazılmaz; açıkken (yüzey, ölçüt) başına örneklenir', () {
    var on = false;
    final out = <String>[];
    final log = InkLatencyLog(enabled: () => on, sink: out.add, every: 4);
    for (var i = 0; i < 10; i++) {
      log.frame('B', 'giris->vsync', 1, 1);
    }
    log.note('x');
    expect(out, isEmpty);
    on = true;
    for (var i = 0; i < 10; i++) {
      log.frame('B', 'giris->vsync', 1, 1);
      log.frame('B', 'giris->raster', 2, 1);
    }
    // 10 ölçümden 0., 4., 8. yazılır; iki ölçüt birbirinin sayacını yemez.
    expect(out.where((l) => l.contains('giris->vsync')), hasLength(3));
    expect(out.where((l) => l.contains('giris->raster')), hasLength(3));
    log.note('yuzey=yerel-ink');
    expect(out.last, 'KocumInk not yuzey=yerel-ink');
  });

  test('prob: giriş ile karenin vsync/raster zamanından en kötü gecikmeyi yazar; kapalıyken yazmaz', () {
    var on = true;
    final out = <String>[];
    final probe = InkLatencyProbe(
      enabled: () => on,
      log: InkLatencyLog(enabled: () => on, sink: out.add, every: 1),
    );
    // Karesiz ortamda zamanlama geri çağrısı kurulmasın diye yalnız izleyiciyi sürmek için
    // handleFrame doğrudan çağrılır; giriş izleyiciye onInput ile girer.
    probe.onInput(const Duration(microseconds: 1000));
    probe.onInput(const Duration(microseconds: 5000));
    probe.handleFrame(buildStartUs: 9000, rasterFinishUs: 20000, vsyncUs: 12000);
    expect(out, ['KocumInk B giris->vsync ms=11.0 n=2', 'KocumInk B giris->raster ms=19.0 n=2']);
    out.clear();
    on = false;
    probe.onInput(const Duration(microseconds: 30000));
    probe.handleFrame(buildStartUs: 31000, rasterFinishUs: 40000, vsyncUs: 32000);
    expect(out, isEmpty);
  });

  test('kanal sözleşmesi: setDiag {on}', () {
    expect(inkOverlaySetDiag, 'setDiag');
    expect(encodeSetDiag(true), {'on': true});
  });
}
