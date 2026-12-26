import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../data/koc_kanal_deposu.dart';
import '../data/koc_sohbet_deposu.dart';
import '../domain/koc_istek.dart' show anaKanal;
import '../domain/koc_proje.dart';
import '../koc_providers.dart';
import 'koc_ek_secici.dart';
import 'koc_proje_duzenle.dart';
import 'koc_sohbet_listesi.dart';

/// Bir proje: yönerge, dosyalar ve projenin sohbetleri.
class KocProjeScreen extends ConsumerStatefulWidget {
  const KocProjeScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<KocProjeScreen> createState() => _KocProjeScreenState();
}

class _KocProjeScreenState extends ConsumerState<KocProjeScreen> {
  bool _yukleniyor = false;

  void _sohbetAc(String kanal) {
    ref.read(kocAktifKanalProvider.notifier).sec(kanal);
    context.go(AppRoutes.koc);
  }

  Future<void> _dosyaEkle(KocProje p) async {
    final kaynak = await kocEkKaynagiSec(context);
    if (kaynak == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final bos = projeEnCokDosya - p.dosyalar.length;
    if (bos <= 0) {
      messenger.showSnackBar(const SnackBar(content: Text('Bir projeye en çok $projeEnCokDosya dosya konur.')));
      return;
    }
    setState(() => _yukleniyor = true);
    try {
      final yeni = await kocEkAl(ref, kaynak, enCok: bos, uyari: (m) => messenger.showSnackBar(SnackBar(content: Text(m))));
      if (yeni.isNotEmpty) await ref.read(kocProjeDeposuProvider).dosyalariDegistir(p.id, (l) => [...l, ...yeni]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Dosya eklenemedi.')));
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  Future<void> _menu(KocProje p, String secim) async {
    if (secim == 'duzenle') {
      await kocProjeDuzenle(context, ref, proje: p);
      return;
    }
    await ref.read(kocProjeDeposuProvider).guncelle(p.id, arsiv: !p.arsiv);
    if (!mounted || p.arsiv) return;
    final aktif = ref.read(kocAktifKanalProvider);
    if (yeniKanalProjesi(aktif) == p.id) ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    context.canPop() ? context.pop() : context.go(AppRoutes.koc);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = ref.watch(kocProjelerProvider).value?.where((x) => x.id == widget.id).firstOrNull;
    if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Proje bulunamadı.')));
    final sohbetler = [for (final k in ref.watch(kocKanallarProvider).value ?? const <KocKanal>[]) if (k.projeId == p.id) k];
    final sonlar = ref.watch(kocSohbetSonlariProvider).value ?? const <String, KocSohbetSonu>{};
    final aktif = ref.watch(kocAktifKanalProvider);

    Widget baslik(String s, {Widget? sag}) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 0, 4),
          child: Row(children: [Expanded(child: Text(s, style: theme.textTheme.titleMedium)), if (sag != null) sag]),
        );

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Icon(Icons.folder_rounded, color: kocProjeRengi(p.renk, theme.brightness)),
          const SizedBox(width: 10),
          Flexible(child: Text(p.ad, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [
          PopupMenuButton<String>(
            key: const Key('koc-proje-menu'),
            onSelected: (s) => _menu(p, s),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'duzenle', child: Text('Düzenle')),
              PopupMenuItem(value: 'arsiv', child: Text(p.arsiv ? 'Arşivden çıkar' : 'Projeyi arşivle')),
            ],
          ),
        ],
      ),
      floatingActionButton: p.arsiv
          ? null
          : FloatingActionButton.extended(
              key: const Key('koc-proje-sohbet'),
              onPressed: () => _sohbetAc(projedeYeniKanal(p.id)),
              icon: const Icon(Icons.add_comment_outlined),
              label: const Text('Yeni sohbet'),
            ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => kocProjeDuzenle(context, ref, proje: p),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Yönerge', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  p.yonerge.isEmpty ? 'Koçun bu projede nasıl davranacağını yaz.' : p.yonerge,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ]),
            ),
          ),
        ),
        baslik('Dosyalar',
            sag: IconButton(
              key: const Key('koc-proje-dosya-ekle'),
              tooltip: 'Dosya ekle',
              onPressed: _yukleniyor ? null : () => _dosyaEkle(p),
              icon: _yukleniyor ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_rounded),
            )),
        if (p.dosyalar.isEmpty)
          Text('Koç bu projedeki her sohbette bunlara bakabilir.', style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in p.dosyalar)
            Stack(alignment: Alignment.topRight, children: [
              Padding(padding: const EdgeInsets.only(top: 6, right: 8), child: KocEkResmi(yol: d, boyut: 72)),
              InkWell(
                key: Key('koc-proje-dosya-cikar-$d'),
                // Dosyanın kendisi silinmez: koç daha önce ondan bilgi çıkarmış olabilir.
                onTap: () => ref.read(kocProjeDeposuProvider).dosyalariDegistir(p.id, (l) => [for (final x in l) if (x != d) x]),
                child: CircleAvatar(radius: 12, backgroundColor: cs.inverseSurface, foregroundColor: cs.onInverseSurface, child: const Icon(Icons.close, size: 15)),
              ),
            ]),
        ]),
        baslik('Sohbetler'),
        if (sohbetler.isEmpty) Text('Bu projede henüz sohbet yok.', style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        for (final k in sohbetler) KocSohbetSatiri(kanal: k, son: sonlar[k.id], secili: aktif == k.id, onTap: () => _sohbetAc(k.id)),
        const SizedBox(height: 16),
        Text('Koçun senin hakkında bildikleri bütün sohbet ve projelerde ortaktır.', style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    );
  }
}
