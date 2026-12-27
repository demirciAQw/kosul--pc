import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../koc/domain/koc_istek.dart' show anaKanal;
import '../../../core/utils/alt_bosluk.dart';
import '../../koc/koc_providers.dart';
import '../data/uzun_gorev_deposu.dart';
import '../domain/uzun_gorev.dart';
import '../uzun_providers.dart';
import 'uzun_gorev_ekle.dart';
import 'uzun_gorevler_karti.dart';

/// Bütün uzun vadeli görevler: sürenler, bekleyenler, bitenler.
class UzunGorevlerScreen extends ConsumerWidget {
  const UzunGorevlerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hepsi = ref.watch(uzunGorevlerProvider).value ?? const <UzunGorev>[];
    List<Widget> bolum(UzunDurum d) {
      final l = [for (final g in hepsi) if (g.durum == d) g];
      if (l.isEmpty) return const [];
      return [
        Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 4), child: Text('${d.ad} (${l.length})', style: Theme.of(context).textTheme.titleSmall)),
        for (final g in l) Card(child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 8, 8), child: UzunGorevSatiri(gorev: g))),
      ];
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Uzun vadeli görevler')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => uzunGorevEkle(context), icon: const Icon(Icons.add_rounded), label: const Text('Ekle')),
      body: hepsi.every((g) => g.durum == UzunDurum.iptal)
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Daha görev yok. Buradan ekle ya da koça yaz: "Mart\'a kadar TYT matematiği bitirmek istiyorum, adımlara böl".', textAlign: TextAlign.center),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
              ...bolum(UzunDurum.suruyor),
              ...bolum(UzunDurum.bekliyor),
              ...bolum(UzunDurum.bitti),
            ]),
    );
  }
}

/// Tek görev: durum, son gün, adımlar, gelişmeler.
class UzunGorevScreen extends ConsumerWidget {
  const UzunGorevScreen({super.key, required this.id});
  final String id;

  Future<String?> _sor(BuildContext context, String baslik, {String ilk = '', String? ipucu}) => showDialog<String>(
        context: context,
        builder: (_) => _MetinPenceresi(baslik: baslik, ilk: ilk, ipucu: ipucu),
      );

  void _kocaBol(BuildContext context, WidgetRef ref, UzunGorev g) {
    if (ref.read(kocSohbetDenetleyiciProvider).gonderiyor) return;
    ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    ref.read(kocSohbetDenetleyiciProvider.notifier).gonder('"${g.baslik}" uzun vadeli görevimi küçük adımlara böl ve göreve yaz.', kanal: anaKanal);
    context.go(AppRoutes.koc);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final depo = ref.watch(uzunGorevDeposuProvider);
    final hepsi = ref.watch(uzunGorevlerProvider).value;
    final g = hepsi?.where((x) => x.id == id).firstOrNull;
    if (g == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: hepsi == null ? const CircularProgressIndicator() : const Text('Görev bulunamadı.')));
    }
    final simdi = ref.watch(clockProvider)();
    Future<void> adimlar(List<UzunAdim> l) => depo.guncelle(id, adimlar: l);
    return Scaffold(
      appBar: AppBar(title: const Text('Uzun vadeli görev'), actions: [
        PopupMenuButton<String>(
          onSelected: (s) async {
            final kapat = Navigator.of(context), mesaj = ScaffoldMessenger.of(context);
            final eski = g.durum;
            await depo.guncelle(id, durum: UzunDurum.iptal);
            kapat.pop();
            mesaj.showSnackBar(SnackBar(
              content: Text('"${g.baslik}" kaldırıldı'),
              action: SnackBarAction(label: 'Geri al', onPressed: () => depo.guncelle(id, durum: eski, bekledigi: eski == UzunDurum.bekliyor ? g.bekledigi : null)),
            ));
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'sil', child: Text('Kaldır'))],
        ),
      ]),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        InkWell(
          onTap: () async {
            final m = await _sor(context, 'Görevin adı', ilk: g.baslik);
            if (m != null) await depo.guncelle(id, baslik: m);
          },
          child: Text(g.baslik, style: theme.textTheme.headlineSmall),
        ),
        if (g.ders != null || uzunAltMetni(g, simdi).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text([if (g.ders != null) g.ders!, uzunAltMetni(g, simdi)].where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
        const SizedBox(height: 12),
        SegmentedButton<UzunDurum>(
          showSelectedIcon: false,
          segments: [for (final d in const [UzunDurum.suruyor, UzunDurum.bekliyor, UzunDurum.bitti]) ButtonSegment(value: d, label: Text(d.ad))],
          selected: {g.durum == UzunDurum.iptal ? UzunDurum.suruyor : g.durum},
          onSelectionChanged: (s) async {
            if (s.first == UzunDurum.bekliyor) {
              final m = await _sor(context, 'Neyi bekliyor?', ilk: g.bekledigi, ipucu: 'Öğretmenden föy');
              if (m == null) return;
              await depo.guncelle(id, durum: UzunDurum.bekliyor, bekledigi: m);
            } else {
              await depo.guncelle(id, durum: s.first);
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text(g.sonTarih == null ? 'Son gün yok' : 'Son gün: ${g.sonTarih!.day}.${g.sonTarih!.month}.${g.sonTarih!.year}'),
          subtitle: const Text('Haftada bir, 7, 3, 1 gün kala ve son gün hatırlatılır'),
          trailing: g.sonTarih == null ? null : IconButton(tooltip: 'Son günü kaldır', icon: const Icon(Icons.close_rounded), onPressed: () => depo.guncelle(id, sonTarih: () => null)),
          onTap: () async {
            final d = await uzunSonGunSec(context, ref, g.sonTarih);
            if (d != null) await depo.guncelle(id, sonTarih: () => d);
          },
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Adımlar', style: theme.textTheme.titleMedium)),
          TextButton.icon(
            key: const Key('uzun-adim-ekle'),
            onPressed: g.adimlar.length >= UzunGorevDeposu.enCokAdim ? null : () async {
              final m = await _sor(context, 'Yeni adım');
              if (m != null) await adimlar([...g.adimlar, UzunAdim(m)]);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Adım ekle'),
          ),
        ]),
        if (g.adimlar.isEmpty)
          Card(
            child: ListTile(
              title: const Text('Koç adımlara bölsün'),
              subtitle: const Text('Koça mesaj gider'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _kocaBol(context, ref, g),
            ),
          ),
        for (final (i, a) in g.adimlar.indexed)
          ListTile(
            key: ValueKey('adim-$i'),
            contentPadding: EdgeInsets.zero,
            leading: Checkbox(value: a.bitti != null, activeColor: KocumColors.blue, checkColor: Colors.white, onChanged: (v) => depo.adimIsaretle(id, i, v == true)),
            title: Text(
              a.metin,
              style: TextStyle(
                fontWeight: i == g.siradaki ? FontWeight.w600 : null,
                decoration: a.bitti != null ? TextDecoration.lineThrough : null,
                color: a.bitti != null ? theme.colorScheme.onSurfaceVariant : null,
              ),
            ),
            subtitle: i == g.siradaki && g.acik ? const Text('Sıradaki adım') : null,
            onTap: () async {
              final m = await _sor(context, 'Adım', ilk: a.metin);
              if (m != null) await adimlar([for (final (j, x) in g.adimlar.indexed) j == i ? UzunAdim(m, bitti: x.bitti) : x]);
            },
            trailing: PopupMenuButton<int>(
              tooltip: 'Adımı taşı ya da sil',
              onSelected: (s) {
                final l = [...g.adimlar];
                final x = l.removeAt(i);
                if (s != 0) l.insert((i + s).clamp(0, l.length), x);
                adimlar(l);
              },
              itemBuilder: (_) => [
                if (i > 0) const PopupMenuItem(value: -1, child: Text('Yukarı al')),
                if (i < g.adimlar.length - 1) const PopupMenuItem(value: 1, child: Text('Aşağı al')),
                const PopupMenuItem(value: 0, child: Text('Sil')),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('Gelişmeler', style: theme.textTheme.titleMedium)),
          TextButton.icon(
            key: const Key('uzun-gelisme-ekle'),
            onPressed: () async {
              final m = await _sor(context, 'Ne oldu?', ipucu: 'İlk üç testi bitirdim');
              if (m != null) await depo.gelismeEkle(id, m);
            },
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('Yaz'),
          ),
        ]),
        if (g.gelismeler.isEmpty) Text('Henüz yok. Koça anlattıkların da buraya düşer.', style: theme.textTheme.bodySmall),
        for (final x in g.gelismeler.reversed.take(30))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 56, child: Text('${x.zaman.day}.${x.zaman.month}', style: theme.textTheme.labelMedium)),
              Expanded(child: Text(x.metin)),
            ]),
          ),
      ]),
    );
  }
}

class _MetinPenceresi extends StatefulWidget {
  const _MetinPenceresi({required this.baslik, required this.ilk, this.ipucu});
  final String baslik;
  final String ilk;
  final String? ipucu;

  @override
  State<_MetinPenceresi> createState() => _MetinPenceresiState();
}

class _MetinPenceresiState extends State<_MetinPenceresi> {
  late final _yazi = TextEditingController(text: widget.ilk);

  @override
  void dispose() {
    _yazi.dispose();
    super.dispose();
  }

  void _tamam() {
    final t = _yazi.text.trim();
    if (t.isNotEmpty) Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.baslik),
        content: TextField(
          key: const Key('uzun-metin'),
          controller: _yazi,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: widget.ipucu),
          onSubmitted: (_) => _tamam(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
          FilledButton(key: const Key('uzun-tamam'), onPressed: _tamam, child: const Text('Tamam')),
        ],
      );
}
