import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_sorular.dart';
import '../koc_providers.dart';

/// Koçun sorusu ve cevap kutusu: Bugün'de kart, işaretlenen işte alttan açılan pencere. Cevap ana
/// sohbete senin mesajın olarak gider; koç oradan okur ve değerlendirir. "Şimdi değil" konuyu kapatır.
class KocSoruyor extends ConsumerStatefulWidget {
  const KocSoruyor({super.key, required this.soru, this.kapat});
  final KocSoru soru;

  /// Alttan pencerede: pencereyi kapatır.
  final VoidCallback? kapat;

  @override
  ConsumerState<KocSoruyor> createState() => _KocSoruyorState();
}

class _KocSoruyorState extends ConsumerState<KocSoruyor> {
  final _yazi = TextEditingController();

  @override
  void dispose() {
    _yazi.dispose();
    super.dispose();
  }

  void _gonder(String metin) {
    final t = metin.trim();
    if (t.isEmpty || ref.read(kocSohbetDenetleyiciProvider).gonderiyor) return;
    final router = GoRouter.of(context);
    ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t, kanal: anaKanal);
    widget.kapat?.call();
    router.go(AppRoutes.koc);
  }

  Future<void> _gec() async {
    await ref.read(kocSoruServisiProvider).gec(widget.soru.id);
    widget.kapat?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hizli = hizliCevaplar(widget.soru);
    final gonderiyor = ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.gonderiyor));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Koç soruyor', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary))),
        TextButton(key: const Key('koc-soru-gec'), onPressed: _gec, child: const Text('Şimdi değil')),
      ]),
      Text(widget.soru.metin, key: const Key('koc-soru-metni'), style: theme.textTheme.bodyLarge),
      if (hizli.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, children: [for (final h in hizli) ActionChip(label: Text(h), onPressed: gonderiyor ? null : () => _gonder(h))]),
        ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('koc-soru-cevap'),
            controller: _yazi,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            onSubmitted: _gonder,
            decoration: const InputDecoration(hintText: 'Kısaca anlat', isDense: true, border: OutlineInputBorder()),
          ),
        ),
        IconButton(tooltip: 'Fotoğrafla cevapla', onPressed: () {
          widget.kapat?.call();
          ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
          GoRouter.of(context).go(AppRoutes.koc);
        }, icon: const Icon(Icons.add_a_photo_outlined)),
        IconButton.filled(tooltip: 'Cevabı gönder', onPressed: gonderiyor ? null : () => _gonder(_yazi.text), icon: const Icon(Icons.send_rounded)),
      ]),
    ]);
  }
}

/// Bugün'deki kart: cevap bekleyen soru varsa.
class KocSoruyorKarti extends ConsumerWidget {
  const KocSoruyorKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(kocBekleyenSoruProvider).value;
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(key: const Key('koc-soruyor'), child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 12), child: KocSoruyor(key: ValueKey(s.id), soru: s))),
    );
  }
}

/// Soruyu hemen alttan açar ([sor] null dönerse, yani daha önce sorulduysa, açılmaz).
Future<void> kocSoruyuAc(BuildContext context, KocSoru soru) async {
  final s = await ProviderScope.containerOf(context, listen: false).read(kocSoruServisiProvider).sor(soru);
  if (s == null || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 12, 16 + altBosluk(c)),
      child: KocSoruyor(soru: s, kapat: () => Navigator.of(c).pop()),
    ),
  );
}
