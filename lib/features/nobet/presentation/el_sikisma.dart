import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../app/routes.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../domain/anlasma.dart';
import '../nobet_providers.dart';
import '../nobet_servisi.dart';

/// Anlaşma metni ve el sıkışma: telefon sallanınca [kabul] bir kez çağrılır. Sallanamıyorsa düğmesi
/// var.
class ElSikisma extends ConsumerStatefulWidget {
  const ElSikisma({super.key, required this.metin, required this.kabul});
  final String metin;
  final VoidCallback kabul;

  @override
  ConsumerState<ElSikisma> createState() => _ElSikismaState();
}

class _ElSikismaState extends ConsumerState<ElSikisma> {
  late final NobetServisi _servis = ref.read(nobetServisiProvider);
  bool _oldu = false;

  @override
  void initState() {
    super.initState();
    _bekle();
  }

  Future<void> _bekle() async {
    if (await _servis.sallamaBekle() == true) _kabul();
  }

  void _kabul() {
    if (_oldu || !mounted) return;
    setState(() => _oldu = true);
    widget.kabul();
  }

  @override
  void dispose() {
    _servis.sallamaBirak();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      CircleAvatar(
        radius: 36,
        backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.14),
        child: Icon(Icons.handshake_outlined, size: 36, color: theme.colorScheme.primary),
      ),
      const SizedBox(height: 16),
      Text(widget.metin, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
      const SizedBox(height: 16),
      Text(_oldu ? 'Anlaştık.' : 'El sıkışmak için telefonu salla.', key: const Key('el-sikisma-durum'), style: theme.textTheme.titleMedium),
      if (!_oldu) TextButton(key: const Key('el-sikisma-dokun'), onPressed: _kabul, child: const Text('Sallayamıyorum, dokunarak onayla')),
    ]);
  }
}

/// Koçun teklif ettiği anlaşma için alttan açılan pencere.
Future<void> elSikismaAc(BuildContext context, WidgetRef ref, Anlasma a) {
  final depo = ref.read(anlasmaDeposuProvider);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: ElSikisma(
          metin: a.metin,
          kabul: () async {
            await depo.elSikis(a.id);
            await Future<void>.delayed(const Duration(milliseconds: 600));
            if (c.mounted) sayfayiKapat(c);
          },
        ),
      ),
    ),
  );
}

/// Koç sekmesinde, sohbetin üstünde: el bekleyen teklif.
class AnlasmaSeridi extends ConsumerWidget {
  const AnlasmaSeridi({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = (ref.watch(anlasmalarProvider).value ?? const <Anlasma>[]).where((a) => a.durum == AnlasmaDurumu.teklif).firstOrNull;
    if (a == null) return const SizedBox.shrink();
    return Card(
      key: const Key('anlasma-seridi'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(children: [
          Expanded(child: Text('Anlaşma: ${a.metin}', maxLines: 4, overflow: TextOverflow.ellipsis)),
          TextButton(key: const Key('anlasma-el'), onPressed: () => elSikismaAc(context, ref, a), child: const Text('El sıkış')),
          IconButton(tooltip: 'Kabul etme', onPressed: () => ref.read(anlasmaDeposuProvider).reddet(a.id), icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
      ),
    );
  }
}

/// İlk anlaşma sayfası: hoş geldin ekranının sonu ve eski yedekten sonra tek başına.
class IlkAnlasmaSayfasi extends ConsumerWidget {
  const IlkAnlasmaSayfasi({super.key, this.sonra});

  /// Cevaptan sonra.
  final VoidCallback? sonra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    Future<void> cevap(bool kabul) async {
      final anlasma = ref.read(ilkAnlasmaProvider.notifier);
      // Nöbetin izinlerini yalnız öğrenci verebilir: eksikse o sayfa açılır.
      final izinler = kabul && ref.read(nobetAktifProvider) ? (servis: ref.read(nobetServisiProvider), router: ref.read(routerProvider)) : null;
      if (kabul) await Future<void>.delayed(const Duration(milliseconds: 600));
      await anlasma.cevapla(kabul);
      sonra?.call();
      if (izinler == null) return;
      final d = await izinler.servis.durum();
      if (!d.kullanim || !d.ustte) unawaited(izinler.router.push(AppRoutes.nobet));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(children: [
        Text('Koçunla anlaş', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        ElSikisma(metin: ilkAnlasmaMetni, kabul: () => cevap(true)),
        TextButton(key: const Key('anlasma-hayir'), onPressed: () => cevap(false), child: const Text('Şimdi değil')),
        Text('Ayarlar > Telefon nöbeti bölümünden değiştirirsin.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}
