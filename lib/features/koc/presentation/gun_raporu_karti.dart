import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/di/core_providers.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../takvim/takvim_providers.dart';
import '../../uzun/domain/uzun_gorev.dart';
import '../../uzun/uzun_providers.dart';
import '../../yapilacaklar/domain/yapilacak.dart';
import '../../yapilacaklar/yapilacak_providers.dart';
import '../domain/gun_raporu.dart';
import '../koc_providers.dart';

/// Bugün'ün en üstünde günün raporu. Güncel kayıtlardan çizilir: biten iş rapordan da düşer.
class GunRaporuKarti extends ConsumerWidget {
  const GunRaporuKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(bugunProvider);
    final k = ref.watch(kocRaporKaydiProvider).value;
    final simdi = ref.watch(clockProvider)();
    if (k == null || k.kapali || k.gun != gunAnahtariYaz(simdi)) return const SizedBox.shrink();
    final r = gunRaporu(
      tur: k.tur,
      simdi: simdi,
      takvim: ref.watch(takvimProvider).value ?? const <TakvimKalemi>[],
      planlar: ref.watch(oturumPlanlariProvider).value ?? const <OturumPlani>[],
      yapilacaklar: ref.watch(yapilacaklarProvider).value ?? const <Yapilacak>[],
      uzun: ref.watch(uzunGorevlerProvider).value ?? const <UzunGorev>[],
    );
    if (r.bos) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        key: const Key('gun-raporu'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const ToneIcon(Icons.wb_sunny_outlined, color: KocumColors.amber),
              const SizedBox(width: 10),
              Expanded(child: Text(k.tur == RaporTuru.okul ? 'Okul bitti' : 'Günün raporu', style: theme.textTheme.titleMedium)),
              IconButton(
                key: const Key('gun-raporu-kapat'),
                tooltip: 'Raporu kapat',
                onPressed: () => ref.read(kocSoruServisiProvider).raporKapat(),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
            Text(r.giris, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            for (final b in r.bolumler) ...[
              const SizedBox(height: 8),
              Text(b.baslik, style: theme.textTheme.labelLarge),
              for (final (i, s) in b.satirlar.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Text('• $s', style: theme.textTheme.bodyMedium?.copyWith(color: b.acil.contains(i) ? theme.colorScheme.error : null)),
                ),
            ],
          ]),
        ),
      ),
    );
  }
}
