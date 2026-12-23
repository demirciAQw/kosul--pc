import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/yapilacak.dart';
import '../yapilacak_providers.dart';
import 'yapilacak_satiri.dart';

/// Yapılacaklar ve ödevler: açıklar üstte (gecikenler önce), bitenler altta.
class YapilacaklarScreen extends ConsumerWidget {
  const YapilacaklarScreen({super.key});

  Future<void> _ekle(BuildContext context, WidgetRef ref) async {
    final baslik = TextEditingController();
    final ders = TextEditingController();
    var tur = YapilacakTuru.odev;
    DateTime? son;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Yeni madde'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: baslik,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Ne yapılacak?'),
            ),
            const SizedBox(height: 8),
            TextField(controller: ders, decoration: const InputDecoration(labelText: 'Ders (isteğe bağlı)')),
            const SizedBox(height: 12),
            SegmentedButton<YapilacakTuru>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: YapilacakTuru.odev, label: Text('Ödev')),
                ButtonSegment(value: YapilacakTuru.gorev, label: Text('Görev')),
              ],
              selected: {tur},
              onSelectionChanged: (s) => set(() => tur = s.first),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(son == null ? 'Son tarih (isteğe bağlı)' : '${son!.day}.${son!.month}.${son!.year}'),
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(context: c, firstDate: now.subtract(const Duration(days: 30)), lastDate: now.add(const Duration(days: 365)), initialDate: son ?? now);
                if (d != null) set(() => son = d);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ekle')),
          ],
        ),
      ),
    );
    if (ok == true && baslik.text.trim().isNotEmpty) {
      await ref.read(yapilacakDeposuProvider).ekle(
            baslik: baslik.text,
            tur: tur,
            ders: ders.text.trim().isEmpty ? null : ders.text.trim(),
            sonTarih: son,
          );
    }
    baslik.dispose();
    ders.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hepsi = ref.watch(yapilacaklarProvider).value ?? const <Yapilacak>[];
    final acik = [for (final y in hepsi) if (y.acik) y];
    final biten = [for (final y in hepsi) if (y.durum == YapilacakDurumu.bitti) y];
    return Scaffold(
      appBar: AppBar(title: const Text('Yapılacaklar')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _ekle(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ekle'),
      ),
      body: hepsi.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Liste boş. Ödevlerini buraya ekle ya da koça yaz: "yarın kimyadan 20 soru ödevim var".', textAlign: TextAlign.center),
              ),
            )
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              for (final y in acik) YapilacakSatiri(yapilacak: y),
              if (biten.isNotEmpty)
                ExpansionTile(
                  title: Text('Bitenler (${biten.length})'),
                  children: [for (final y in biten.take(50)) YapilacakSatiri(yapilacak: y)],
                ),
            ]),
    );
  }
}
