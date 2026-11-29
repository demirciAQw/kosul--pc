import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart';

import '../../../core/pen_diag.dart';
import '../domain/ink_latency.dart';
import '../domain/ink_latency_log.dart';

/// Sayfa/defter kalem katmanında (saf Flutter yolu) giriş -> kare gecikmesini ölçer.
///
/// YALNIZ "Kalem giriş tanısı" açıkken çalışır ([PenDiag.enabled]); kapalıyken [onInput] ilk
/// satırda döner (kare geri çağrısı bile kurulmaz). Açıkken her [InkLatencyLog.every]'inci
/// ölçüm `KocumInk B giris->vsync ms=.. n=..` olarak yazılır. `PointerEvent.timeStamp` ile
/// `FrameTiming` aynı saati (Android'de CLOCK_MONOTONIC) kullanır.
class InkLatencyProbe {
  InkLatencyProbe({InkLatencyLog? log, bool Function()? enabled})
    : _enabled = enabled ?? (() => PenDiag.enabled),
      log = log ?? InkLatencyLog(enabled: enabled ?? (() => PenDiag.enabled), sink: (s) => PenDiag.sink(s));

  static final InkLatencyProbe instance = InkLatencyProbe();

  final bool Function() _enabled;
  final InkLatencyLog log;
  final _tracker = InkLatencyTracker();
  bool _hooked = false;

  /// Bir kalem girişi geldi ([PointerEvent.timeStamp]).
  void onInput(Duration timeStamp) {
    if (!_enabled()) return;
    if (!_hooked) {
      _hooked = true;
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    }
    _tracker.onInput(timeStamp.inMicroseconds);
  }

  void _onTimings(List<ui.FrameTiming> timings) {
    for (final t in timings) {
      handleFrame(
        buildStartUs: t.timestampInMicroseconds(ui.FramePhase.buildStart),
        rasterFinishUs: t.timestampInMicroseconds(ui.FramePhase.rasterFinish),
        vsyncUs: t.timestampInMicroseconds(ui.FramePhase.vsyncStart),
      );
    }
  }

  /// Bir kare ölçümü işlenir (testte doğrudan çağrılır).
  @visibleForTesting
  void handleFrame({required int buildStartUs, required int rasterFinishUs, required int vsyncUs}) {
    if (_tracker.pendingCount == 0) return;
    final r = _tracker.onFrameDetailed(buildStartUs: buildStartUs, rasterFinishUs: rasterFinishUs, vsyncUs: vsyncUs);
    if (r.raster.isEmpty) return;
    log.frame('B', 'giris->vsync', r.vsync.reduce(math.max), r.vsync.length);
    log.frame('B', 'giris->raster', r.raster.reduce(math.max), r.raster.length);
  }
}
