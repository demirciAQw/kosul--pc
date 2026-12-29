import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../core/di/core_providers.dart';
import '../domain/konu_durumu.dart';
import '../koc_providers.dart';
import 'gunluk_cizelge.dart';
import 'koc_dosyalar_screen.dart' show kocTakipEtsin, kocaDosyaVer;
import 'koc_ek_secici.dart' show kocEkKaynagiSec;

final _konularProvider = FutureProvider.autoDispose<List<KonuDurumu>>((ref) {
  ref.watch(kocMesajVeriDegisimiProvider);
  ref.watch(kocGunlukSurumProvider);
  return ref.watch(kocGunlukDeposuProvider).konuDurumu(ref.watch(clockProvider)());
});

/// Günlük çizelge (Araçlar): gün gün ne yapıldığı, koçun kısa notları ve konu durumu. Haftalık takviminden
/// ayrıdır; ana ekranda görünmez.
class KocTakvimiScreen extends ConsumerWidget {
  const KocTakvimiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Günlük çizelge'),
            actions: [
              IconButton(
                key: const Key('cizelge-dosya'),
                tooltip: 'Koçun takip edeceği dosyayı ekle',
                onPressed: () => _dosyaEkle(context, ref),
                icon: const Icon(Icons.attach_file_rounded),
              ),
            ],
            bottom: const TabBar(tabs: [Tab(text: 'Gün'), Tab(text: 'Konular')]),
          ),
          body: TabBarView(children: [const GunlukCizelge(), _konular(context, ref)]),
        ),
      );

  Future<void> _dosyaEkle(BuildContext context, WidgetRef ref) async {
    final kaynak = await kocEkKaynagiSec(context);
    if (kaynak == null || !context.mounted) return;
    final eklenen = await kocaDosyaVer(context, ref, kaynak);
    if (eklenen.isNotEmpty && context.mounted) kocTakipEtsin(context, ref, eklenen);
  }

  Widget _konular(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l = ref.watch(_konularProvider).value;
    if (l == null) return const Center(child: CircularProgressIndicator());
    if (l.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Daha veri yok. Koça okulda ne işlediğinizi anlattıkça, soru ve test ekledikçe konular burada toplanır.', textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      Text('Kayıtlarından hesaplanır. "Tahmin" yazanları koç sana sorar.', style: theme.textTheme.bodySmall),
      for (final h in KonuHali.values)
        if ([for (final k in l) if (k.hal == h) k] case final grup when grup.isNotEmpty)
          ExpansionTile(
            initiallyExpanded: h.index <= KonuHali.calisilmadi.index,
            tilePadding: EdgeInsets.zero,
            leading: Icon(Icons.circle, size: 12, color: KocumColors.adaptive(_renk(h), theme.brightness)),
            title: Text('${h.ad} (${grup.length})'),
            children: [
              for (final k in grup.take(60))
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 12),
                  title: Text('${k.ders} · ${k.konu}'),
                  subtitle: Text('${k.gerekce}${k.siradakiTest == null || h == KonuHali.yolunda || h == KonuHali.toparladi ? '' : '\nÇözülmemiş test: ${k.siradakiTest!.kitap}, ${k.siradakiTest!.siradaki}'}'),
                ),
            ],
          ),
    ]);
  }

  static Color _renk(KonuHali h) => switch (h) {
        KonuHali.hataSuruyor || KonuHali.yanlisBirikti => KocumColors.red,
        KonuHali.calisilmadi || KonuHali.soruYok => KocumColors.amber,
        KonuHali.toparladi || KonuHali.yolunda => KocumColors.green,
      };
}
