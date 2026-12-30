import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../dikte.dart';
import '../ses_motoru.dart';
import 'ses_izni.dart';

/// Sesle yazma düğmesi. [alan] verilirse söylenen, alandaki yazının ardına eklenir; [soz] verilirse
/// söylenenin tamamı ona gider. Yazı hiçbir zaman kendiliğinden gönderilmez.
class DikteDugmesi extends ConsumerStatefulWidget {
  const DikteDugmesi({super.key, this.alan, this.soz, this.etiket}) : assert(alan != null || soz != null);
  final TextEditingController? alan;
  final void Function(String metin)? soz;

  /// Verilirse yazılı düğme olur.
  final String? etiket;

  @override
  ConsumerState<DikteDugmesi> createState() => _DikteDugmesiState();
}

class _DikteDugmesiState extends ConsumerState<DikteDugmesi> with WidgetsBindingObserver {
  final _sahip = Object();
  late final Dikte _dikte;

  @override
  void initState() {
    super.initState();
    _dikte = ref.read(dikteProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Ağaç kapanırken durum değiştirilemez: hemen ardından bırakılır.
    final d = _dikte, s = _sahip;
    scheduleMicrotask(() => d.birakirsa(s));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) unawaited(_dikte.birakirsa(_sahip));
  }

  Future<void> _bas() async {
    if (identical(ref.read(dikteProvider).sahip, _sahip)) return _dikte.bitir();
    if (!await sesIzniAl(context, ref) || !mounted) return;
    final alan = widget.alan;
    final once = alan?.text.trimRight() ?? '';
    await _dikte.basla(_sahip, (metin) {
      if (!mounted) return;
      if (alan != null) {
        final t = once.isEmpty ? metin : '$once $metin';
        alan.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
      }
      widget.soz?.call(metin);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(sesAktifProvider)) return const SizedBox.shrink();
    ref.listen(dikteProvider.select((d) => d.hata), (_, h) {
      if (h == null || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(h.metin)));
    });
    final acik = ref.watch(dikteProvider.select((d) => identical(d.sahip, _sahip)));
    final cs = Theme.of(context).colorScheme;
    if (widget.etiket case final e?) {
      return acik
          ? FilledButton.icon(onPressed: _bas, icon: const Icon(Icons.stop_rounded), label: const Text('Dinliyorum, bitince bas'))
          : FilledButton.tonalIcon(onPressed: _bas, icon: const Icon(Icons.mic_none_rounded), label: Text(e));
    }
    return IconButton(
      tooltip: acik ? 'Dinlemeyi bitir' : 'Sesle yaz',
      onPressed: _bas,
      style: acik ? IconButton.styleFrom(backgroundColor: cs.primary, foregroundColor: cs.onPrimary) : null,
      icon: Icon(acik ? Icons.stop_rounded : Icons.mic_none_rounded),
    );
  }
}
