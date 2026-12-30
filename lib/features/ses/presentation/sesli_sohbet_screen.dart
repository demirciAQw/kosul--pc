import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ses_motoru.dart';
import '../sesli_sohbet.dart';
import 'ses_izni.dart';

/// Sesli sohbeti açık sohbetin üstünde açar; izin yoksa önce ister.
Future<void> sesliSohbetAc(BuildContext context, WidgetRef ref) async {
  if (!await sesIzniAl(context, ref) || !context.mounted) return;
  FocusManager.instance.primaryFocus?.unfocus();
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const SesliSohbetScreen()));
}

/// Tam ekran konuşma: ortadaki düğme durumu gösterir ve ona dokununca söz kesilir.
class SesliSohbetScreen extends ConsumerStatefulWidget {
  const SesliSohbetScreen({super.key});

  @override
  ConsumerState<SesliSohbetScreen> createState() => _SesliSohbetScreenState();
}

class _SesliSohbetScreenState extends ConsumerState<SesliSohbetScreen> with WidgetsBindingObserver {
  late final _sohbet = ref.read(sesliSohbetProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scheduleMicrotask(_sohbet.ac);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final s = _sohbet;
    scheduleMicrotask(s.kapat);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) unawaited(_sohbet.durakla());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final d = ref.watch(sesliSohbetProvider);
    final (ad, alt, simge) = switch (d.adim) {
      SesliAdim.kapali => ('Hazırlanıyor', '', Icons.mic_none_rounded),
      SesliAdim.dinliyor => ('Dinliyorum', 'Bitirince sus ya da dokun', Icons.mic_rounded),
      SesliAdim.dusunuyor => ('Düşünüyor', 'Vazgeçmek için dokun', Icons.more_horiz_rounded),
      SesliAdim.konusuyor => ('Konuşuyor', 'Sözünü kesmek için dokun', Icons.graphic_eq_rounded),
      SesliAdim.durakladi => ('Mikrofon kapalı', 'Konuşmak için dokun', Icons.mic_off_rounded),
    };
    final dolu = d.adim == SesliAdim.dinliyor || d.adim == SesliAdim.konusuyor;
    final buyuk = d.adim == SesliAdim.dinliyor ? 1 + d.seviye * 0.25 : 1.0;
    final metin = d.adim == SesliAdim.konusuyor || (d.adim == SesliAdim.durakladi && d.okunan.isNotEmpty) ? d.okunan : d.duyulan;
    return Scaffold(
      key: const Key('sesli-sohbet'),
      appBar: AppBar(
        leading: IconButton(tooltip: 'Kapat', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).maybePop()),
        title: const Text('Sesli sohbet'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  reverse: true,
                  child: Text(metin, key: const Key('sesli-metin'), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(color: d.adim == SesliAdim.dusunuyor ? cs.onSurfaceVariant : null)),
                ),
              ),
            ),
            if (d.hata != null) ...[
              Text(d.hata!, key: const Key('sesli-hata'), textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
              if (d.sesYok) TextButton(onPressed: () => ref.read(sesMotoruProvider).ayarAc(ses: true), child: const Text('Türkçe sesi indir')),
              const SizedBox(height: 12),
            ],
            Semantics(
              button: true,
              label: '$ad. $alt',
              excludeSemantics: true,
              child: AnimatedScale(
                scale: buyuk,
                duration: const Duration(milliseconds: 120),
                child: Material(
                  color: dolu ? cs.primary : cs.surfaceContainerHighest,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const Key('sesli-dugme'),
                    onTap: _sohbet.dokun,
                    child: SizedBox.square(dimension: 128, child: Icon(simge, size: 52, color: dolu ? cs.onPrimary : cs.onSurfaceVariant)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(ad, key: const Key('sesli-durum'), style: theme.textTheme.titleMedium),
            Text(alt, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}
