import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../core/di/core_providers.dart';
import '../../takvim/domain/takvim.dart' show gunAdlari;
import '../domain/koc_gunluk.dart';
import '../domain/koc_zaman.dart' show gunMetni;
import '../domain/konu_durumu.dart';
import '../koc_providers.dart';

/// Haftanın satırları; anahtar pazartesi günü.
final _haftaProvider = FutureProvider.autoDispose.family<Map<String, List<GunlukSatiri>>, DateTime>((ref, pzt) {
  ref.watch(kocMesajVeriDegisimiProvider);
  ref.watch(kocGunlukSurumProvider);
  return ref.watch(kocGunlukDeposuProvider).aralik(pzt, DateTime(pzt.year, pzt.month, pzt.day + 7));
});

final _konularProvider = FutureProvider.autoDispose<List<KonuDurumu>>((ref) {
  ref.watch(kocMesajVeriDegisimiProvider);
  ref.watch(kocGunlukSurumProvider);
  return ref.watch(kocGunlukDeposuProvider).konuDurumu(ref.watch(clockProvider)());
});

/// Koçun kendi takvimi (Araçlar): gün gün, ders ders kısa notlar ve konu durumu. Senin takviminden
/// ayrıdır; ana ekranda görünmez.
class KocTakvimiScreen extends ConsumerStatefulWidget {
  const KocTakvimiScreen({super.key});

  @override
  ConsumerState<KocTakvimiScreen> createState() => _KocTakvimiScreenState();
}

class _KocTakvimiScreenState extends ConsumerState<KocTakvimiScreen> {
  int _geri = 0;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Koçun takvimi'),
            bottom: const TabBar(tabs: [Tab(text: 'Günler'), Tab(text: 'Konular')]),
          ),
          body: TabBarView(children: [_gunler(context), _konular(context)]),
        ),
      );

  Widget _gunler(BuildContext context) {
    final theme = Theme.of(context);
    final simdi = ref.watch(clockProvider)();
    final pzt = DateTime(simdi.year, simdi.month, simdi.day - (simdi.weekday - 1) - 7 * _geri);
    final veri = ref.watch(_haftaProvider(pzt)).value ?? const {};
    final gunler = [for (var i = 6; i >= 0; i--) DateTime(pzt.year, pzt.month, pzt.day + i)].where((g) => !g.isAfter(simdi)).toList();
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(tooltip: 'Önceki hafta', onPressed: () => setState(() => _geri++), icon: const Icon(Icons.chevron_left_rounded)),
        Text(_geri == 0 ? 'Bu hafta' : '${pzt.day}.${pzt.month} haftası', style: theme.textTheme.titleSmall),
        IconButton(tooltip: 'Sonraki hafta', onPressed: _geri == 0 ? null : () => setState(() => _geri--), icon: const Icon(Icons.chevron_right_rounded)),
      ]),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          for (final g in gunler) _Gun(gun: g, satirlar: veri[gunMetni(g)] ?? const []),
        ]),
      ),
    ]);
  }

  Widget _konular(BuildContext context) {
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

class _Gun extends ConsumerWidget {
  const _Gun({required this.gun, required this.satirlar});
  final DateTime gun;
  final List<GunlukSatiri> satirlar;

  Future<void> _duzelt(BuildContext context, WidgetRef ref, GunlukSatiri s) async {
    final c = TextEditingController(text: s.metin);
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(s.baslik),
        content: TextField(controller: c, maxLength: gunlukEnUzun, minLines: 1, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'sil'), child: Text('Sil', style: TextStyle(color: Theme.of(d).colorScheme.error))),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(d, 'kaydet'), child: const Text('Kaydet')),
        ],
      ),
    );
    final metin = c.text;
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    final depo = ref.read(kocGunlukDeposuProvider);
    if (r == 'sil') await depo.sil(s.notId!);
    if (r == 'kaydet' && metin.trim().isNotEmpty) await depo.duzelt(s.notId!, metin);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dersler = <String, List<GunlukSatiri>>{};
    for (final s in satirlar) {
      dersler.putIfAbsent(s.ders, () => []).add(s);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${gunAdlari[gun.weekday - 1]} ${gun.day}.${gun.month}', style: theme.textTheme.titleMedium),
        if (satirlar.isEmpty) Text('Not yok', style: theme.textTheme.bodySmall),
        for (final e in dersler.entries) ...[
          if (e.key.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(e.key, style: theme.textTheme.labelLarge)),
          for (final s in e.value)
            InkWell(
              onTap: s.notId == null ? null : () => _duzelt(context, ref, s),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${s.baslik}${s.metin.isEmpty ? '' : ': '}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: s.metin),
                  TextSpan(text: '  ${s.kaynak.ad}', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ])),
              ),
            ),
        ],
      ]),
    );
  }
}
