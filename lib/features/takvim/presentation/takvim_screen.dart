import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../alarm/presentation/alarm_onay.dart';
import '../../home/home_screen.dart' show takvimTuruRengi;
import '../../koc/domain/koc_istek.dart';
import '../../koc/koc_providers.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/media/photo_capture_service.dart';
import '../../../core/media/photo_flow.dart';
import '../../ocr/ocr_providers.dart';
import '../data/sabit_program_tasima.dart';
import '../domain/takvim.dart';
import '../takvim_providers.dart';

/// Haftalık takvim: gün gün kalemler. Elle eklenir, koça söylenir ya da ders programının
/// fotoğrafı okunup koça verilir (koç yalnız okunan saatleri yazar).
class TakvimScreen extends ConsumerStatefulWidget {
  const TakvimScreen({super.key});

  @override
  ConsumerState<TakvimScreen> createState() => _TakvimScreenState();
}

class _TakvimScreenState extends ConsumerState<TakvimScreen> {
  late int _gun = DateTime.now().weekday;
  bool _okuyor = false;

  Future<void> _fotograftan() async {
    final kaynak = await askPhotoSource(context);
    if (kaynak == null || !mounted) return;
    final yol = await ref.read(photoCaptureProvider).pickToTemp(kaynak);
    if (yol == null || !mounted) return;
    setState(() => _okuyor = true);
    try {
      // Satırlar konumlarıyla verilir: koç tabloyu (gün sütunları, saat satırları) kurabilsin.
      final satirlar = [...await ref.read(ocrEngineProvider).recognize(yol)]
        ..sort((a, b) => (a.top - b.top).abs() < 12 ? a.left.compareTo(b.left) : a.top.compareTo(b.top));
      final metin = [for (final l in satirlar) if (l.text.trim().isNotEmpty) '[x=${l.left.round()} y=${l.top.round()}] ${l.text.trim()}'].join('\n');
      if (!mounted) return;
      if (metin.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Fotoğrafta metin okunamadı. Daha net bir fotoğraf dene.')));
        return;
      }
      ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
      ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(
            'Ders programımın fotoğrafından okunan satırlar aşağıda (x, y: fotoğraftaki konum; aynı y aynı satır). '
            'Tabloyu kur, saatleri ve dersleri takvim_toplu_ekle ile kaynak fotograf olarak ekle; '
            'okunamayan ya da emin olmadığın yerleri bana sor, uydurma.\n\n$metin',
            kanal: anaKanal,
          );
      context.go(AppRoutes.koc);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Fotoğraf okunamadı.')));
    } finally {
      await PhotoCaptureService.deleteQuietly(yol);
      if (mounted) setState(() => _okuyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hepsi = ref.watch(takvimProvider).value ?? const <TakvimKalemi>[];
    final gunun = [for (final k in hepsi) if (k.gunde(_gun)) k]..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Takvim'),
        actions: [
          IconButton(
            tooltip: 'Ders programı fotoğrafından',
            onPressed: _okuyor ? null : _fotograftan,
            icon: _okuyor
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.document_scanner_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => kalemDuzenle(context, ref, gun: _gun),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ekle'),
      ),
      body: Column(children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: AlarmOnayCubugu()),
        const _EskiProgramKarti(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            for (var g = 1; g <= 7; g++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(gunKisaAdlari[g - 1]), selected: _gun == g, onSelected: (_) => setState(() => _gun = g)),
              ),
          ]),
        ),
        Expanded(
          child: gunun.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      hepsi.isEmpty
                          ? 'Ders, etüt, yemek, uyku, yurt ve çarşı izni saatlerini ekle. Fotoğraf düğmesiyle ders programını da okutabilirsin.'
                          : '${gunAdlari[_gun - 1]} için kalem yok.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
                  for (final k in gunun)
                    ListTile(
                      key: ValueKey('takvim-${k.id}'),
                      leading: Container(width: 6, height: 36, decoration: BoxDecoration(color: takvimTuruRengi(k.tur), borderRadius: BorderRadius.circular(3))),
                      title: Text(k.baslik),
                      subtitle: Text('${k.tur.ad} · ${k.saatAraligi} · ${gunlerMetni(k.gunler)}${k.yer == null ? '' : ' · ${k.yer}'}'
                          '${k.kaynak == 'ben' ? '' : (k.kaynak == 'foto' ? ' · fotoğraftan' : ' · koç ekledi')}'),
                      onTap: () => kalemDuzenle(context, ref, kalem: k),
                    ),
                ]),
        ),
      ]),
    );
  }
}

/// Eski "haftalık sabit program" metninden okunamayan satırlar: elle eklensin diye bir kez görünür.
class _EskiProgramKarti extends ConsumerWidget {
  const _EskiProgramKarti();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(eskiProgramKalaniProvider).value ?? const <String>[];
    if (l.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Eski sabit programından bu satırların saati okunamadı. Gerekiyorsa takvime ekle:'),
          for (final s in l.take(12)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $s')),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                await sabitProgramKalaniTemizle(ref.read(appDatabaseProvider));
                ref.invalidate(eskiProgramKalaniProvider);
              },
              child: const Text('Tamam, gizle'),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Ekle / düzenle penceresi. [kalem] verilirse düzenler ve silme düğmesi çıkar.
Future<void> kalemDuzenle(BuildContext context, WidgetRef ref, {TakvimKalemi? kalem, int? gun, TakvimTuru? yeniTur, String yeniBaslik = '', int yeniBas = 8 * 60, int yeniBit = 9 * 60}) async {
  final baslik = TextEditingController(text: kalem?.baslik ?? yeniBaslik);
  final yer = TextEditingController(text: kalem?.yer ?? '');
  var tur = kalem?.tur ?? yeniTur ?? TakvimTuru.ders;
  var gunler = kalem?.gunler ?? (gun == null ? haftaIci : gunMaskesi([gun]));
  final ilkBas = kalem?.baslangicDk ?? yeniBas, ilkBit = kalem?.bitisDk ?? yeniBit;
  var bas = TimeOfDay(hour: ilkBas ~/ 60, minute: ilkBas % 60);
  var bit = TimeOfDay(hour: ilkBit ~/ 60, minute: ilkBit % 60);
  final messenger = ScaffoldMessenger.of(context);
  final sonuc = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(kalem == null ? 'Takvime ekle' : 'Takvim kalemi'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final t in TakvimTuru.values)
                ChoiceChip(label: Text(t.ad), selected: tur == t, onSelected: (_) => set(() => tur = t)),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: baslik,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Başlık', hintText: 'Örn. Matematik, Akşam etüdü, Uyku'),
            ),
            TextField(controller: yer, decoration: const InputDecoration(labelText: 'Yer (isteğe bağlı)')),
            const SizedBox(height: 12),
            Wrap(spacing: 4, children: [
              for (var g = 1; g <= 7; g++)
                FilterChip(
                  label: Text(gunKisaAdlari[g - 1]),
                  selected: gunler & (1 << (g - 1)) != 0,
                  onSelected: (on) => set(() => gunler = on ? gunler | (1 << (g - 1)) : gunler & ~(1 << (g - 1))),
                ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: c, initialTime: bas);
                    if (t != null) set(() => bas = t);
                  },
                  child: Text('Başlangıç ${saatMetni(bas.hour * 60 + bas.minute)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: c, initialTime: bit);
                    if (t != null) set(() => bit = t);
                  },
                  child: Text('Bitiş ${saatMetni(bit.hour * 60 + bit.minute)}'),
                ),
              ),
            ]),
          ]),
        ),
        actions: [
          if (kalem != null)
            TextButton(onPressed: () => Navigator.pop(c, 'sil'), child: Text('Sil', style: TextStyle(color: Theme.of(c).colorScheme.error))),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, 'kaydet'), child: const Text('Kaydet')),
        ],
      ),
    ),
  );
  try {
    final depo = ref.read(takvimDeposuProvider);
    final b = baslik.text.trim().isEmpty ? tur.ad : baslik.text.trim();
    final bDk = bas.hour * 60 + bas.minute;
    final eDk = bit.hour * 60 + bit.minute;
    if (sonuc == 'kaydet') {
      if (kalem == null) {
        await depo.ekle(tur: tur, baslik: b, gunler: gunler, baslangicDk: bDk, bitisDk: eDk, yer: yer.text);
      } else {
        await depo.guncelle(kalem.id, tur: tur, baslik: b, gunler: gunler, baslangicDk: bDk, bitisDk: eDk, yer: () => yer.text.trim().isEmpty ? null : yer.text.trim());
      }
    } else if (sonuc == 'sil' && kalem != null) {
      await depo.sil(kalem.id);
    }
  } on ArgumentError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
  } finally {
    baslik.dispose();
    yer.dispose();
  }
}
