import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../uzun/presentation/uzun_gorevler_karti.dart';
import '../domain/yapilacak.dart';
import '../yapilacak_providers.dart';
import 'yapilacak_duzenle.dart';
import 'yapilacak_satiri.dart';

/// Ödevler ve görevler: açıklar üstte (gecikenler önce), sonra ileride başlayacaklar, bitenler altta.
class YapilacaklarScreen extends ConsumerWidget {
  const YapilacaklarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hepsi = ref.watch(yapilacaklarProvider).value ?? const <Yapilacak>[];
    final simdi = ref.watch(clockProvider)();
    final acik = [for (final y in hepsi) if (y.acik && y.basladi(simdi)) y];
    final sonra = [for (final y in hepsi) if (y.acik && !y.basladi(simdi)) y]..sort((a, b) => a.baslangic!.compareTo(b.baslangic!));
    final biten = [for (final y in hepsi) if (y.durum == YapilacakDurumu.bitti) y];
    return Scaffold(
      appBar: AppBar(title: const Text('Ödevler ve görevler')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => yapilacakDuzenle(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ekle'),
      ),
      body: acik.isEmpty && sonra.isEmpty && biten.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Liste boş. Ödevlerini buraya ekle ya da koça yaz: "15 Ocak\'a kadar kimya projem var".', textAlign: TextAlign.center),
              ),
            )
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              for (final y in acik) YapilacakSatiri(yapilacak: y),
              if (sonra.isNotEmpty) ...[
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('İleride', style: Theme.of(context).textTheme.titleSmall)),
                for (final y in sonra) YapilacakSatiri(yapilacak: y),
              ],
              const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: UzunGorevlerKarti()),
              if (biten.isNotEmpty)
                ExpansionTile(
                  title: Text('Bitenler (${biten.length})'),
                  children: [for (final y in biten.take(50)) YapilacakSatiri(yapilacak: y)],
                ),
            ]),
    );
  }
}
