import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../data/koc_kanal_deposu.dart';
import '../data/koc_sohbet_deposu.dart';
import '../domain/koc_ara.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_markdown.dart';
import '../domain/koc_proje.dart';
import '../domain/koc_zaman.dart';
import '../koc_providers.dart';
import 'koc_logo.dart';
import 'koc_proje_duzenle.dart';

/// Proje renkleri (sırası kayıtta tutulur, yalnız sona eklenir).
const kocProjeRenkleri = [KocumColors.blue, KocumColors.green, KocumColors.amber, KocumColors.red, Color(0xFF8E24AA), Color(0xFF00897B)];

Color kocProjeRengi(int i, Brightness b) {
  final c = kocProjeRenkleri[i < 0 ? 0 : i % kocProjeRenkleri.length];
  return b == Brightness.dark ? Color.lerp(c, Colors.white, 0.45)! : c;
}

/// Genel sohbetlerin simgesi.
const kocGenelSimge = Icons.auto_awesome_outlined;

/// Bir satırlık önizleme.
String kocOnizleme(KocSohbetSonu s) {
  final t = mdDuz(s.metin.length > 400 ? s.metin.substring(0, 400) : s.metin).replaceAll(RegExp(r'\s+'), ' ').trim();
  final govde = t.isEmpty && s.ekVar ? 'Dosya' : t;
  return s.ogrenci ? 'Sen: $govde' : govde;
}

/// Soldaki sohbet listesi: arama, yeni sohbet, ana kanal, projeler ve geçmiş sohbetler.
class KocSohbetListesi extends ConsumerStatefulWidget {
  const KocSohbetListesi({super.key});

  @override
  ConsumerState<KocSohbetListesi> createState() => _KocSohbetListesiState();
}

class _KocSohbetListesiState extends ConsumerState<KocSohbetListesi> {
  final _ara = TextEditingController();
  Timer? _bekle;
  String _sorgu = '';
  List<KocMesaj>? _sonuc;

  @override
  void dispose() {
    _bekle?.cancel();
    _ara.dispose();
    super.dispose();
  }

  void _araDegisti(String s) {
    _bekle?.cancel();
    setState(() {
      _sorgu = s.trim();
      if (araKelimeleri(_sorgu).isEmpty) _sonuc = null;
    });
    if (araKelimeleri(_sorgu).isEmpty) return;
    _bekle = Timer(const Duration(milliseconds: 250), () async {
      final q = _sorgu;
      final r = await ref.read(kocSohbetDeposuProvider).ara(q);
      if (mounted && q == _sorgu) setState(() => _sonuc = r);
    });
  }

  void _ac(String kanal, {KocMesaj? hedef}) {
    ref.read(kocAktifKanalProvider.notifier).sec(kanal);
    ref.read(kocHedefMesajProvider.notifier).sec(hedef);
    Scaffold.maybeOf(context)?.closeDrawer();
  }

  void _projeAc(String id) {
    Scaffold.maybeOf(context)?.closeDrawer();
    context.push(AppRoutes.kocProje(id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kanallar = ref.watch(kocKanallarProvider).value ?? const <KocKanal>[];
    final projeler = [for (final p in ref.watch(kocProjelerProvider).value ?? const <KocProje>[]) if (!p.arsiv) p];
    return Drawer(
      key: const Key('koc-sohbet-listesi'),
      width: (MediaQuery.sizeOf(context).width * 0.88).clamp(280, 380),
      backgroundColor: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              key: const Key('koc-sohbet-ara'),
              controller: _ara,
              onChanged: _araDegisti,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Sohbetlerde ara',
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _sorgu.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Temizle',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _ara.clear();
                          _araDegisti('');
                        }),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: theme.colorScheme.outlineVariant)),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ),
          Expanded(child: _sorgu.isEmpty ? _liste(kanallar, projeler) : _sonuclar(kanallar, projeler)),
        ]),
      ),
    );
  }

  Widget _baslik(String s, {Widget? sag}) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 2),
        child: Row(children: [
          Expanded(child: Text(s, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
          if (sag != null) sag,
        ]),
      );

  Widget _liste(List<KocKanal> kanallar, List<KocProje> projeler) {
    final sonlar = ref.watch(kocSohbetSonlariProvider).value ?? const <String, KocSohbetSonu>{};
    final aktif = ref.watch(kocAktifKanalProvider);
    final arsiv = ref.watch(kocArsivKanallarProvider).value ?? const <KocKanal>[];
    final simdi = ref.watch(clockProvider)();
    final cs = Theme.of(context).colorScheme;
    final ana = sonlar[anaKanal];
    final sabitler = [for (final k in kanallar) if (k.sabit) k];
    // Projedeki sohbetler projenin içindedir; listeyi doldurmaz.
    final projeIds = {for (final p in projeler) p.id};
    final obur = [for (final k in kanallar) if (!k.sabit && !projeIds.contains(k.projeId)) k];
    Widget satir(KocKanal k) => KocSohbetSatiri(kanal: k, son: sonlar[k.id], secili: aktif == k.id, onTap: () => _ac(k.id));

    final ogeler = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ListTile(
          key: const Key('koc-kanal-yeni'),
          leading: Icon(Icons.add_comment_outlined, color: cs.primary),
          title: const Text('Yeni sohbet'),
          selected: aktif == yeniKanal,
          onTap: () => _ac(yeniKanal),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ListTile(
          key: const Key('koc-kanal-genel'),
          leading: Icon(kocGenelSimge, color: cs.primary),
          title: const Text('Genel sohbet'),
          subtitle: const Text('Ders dışı her şeyi sor'),
          selected: aktif == yeniGenelKanal,
          onTap: () => _ac(yeniGenelKanal),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ListTile(
          key: const Key('koc-kanal-ana'),
          leading: const KocLogo(boyut: 28),
          title: const Text('Ana kanal'),
          subtitle: Text(ana == null ? 'Koçun sana sorduğu ve yazdığı yer' : kocOnizleme(ana), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: ana == null ? null : Text(listeZamani(ana.zaman.toLocal(), simdi)),
          selected: aktif == anaKanal,
          selectedTileColor: cs.surfaceContainer,
          onTap: () => _ac(anaKanal),
        ),
      ),
      _baslik('Projeler',
          sag: IconButton(
            key: const Key('koc-proje-yeni'),
            tooltip: 'Yeni proje',
            icon: const Icon(Icons.add_rounded),
            onPressed: () async {
              final id = await kocProjeDuzenle(context, ref);
              if (id != null && mounted) _projeAc(id);
            },
          )),
      if (projeler.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text('Bir konu için kendi yönergesi, dosyaları ve sohbetleri olan alan.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      for (final p in projeler)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: ListTile(
            key: Key('koc-proje-${p.id}'),
            dense: true,
            leading: Icon(Icons.folder_rounded, color: kocProjeRengi(p.renk, Theme.of(context).brightness)),
            title: Text(p.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
            onTap: () => _projeAc(p.id),
          ),
        ),
      if (sabitler.isNotEmpty) _baslik('Sabitlenenler'),
      for (final k in sabitler) satir(k),
    ];
    String? obek;
    for (final k in obur) {
      final o = listeObegi(k.guncellendi.toLocal(), simdi);
      if (o != obek) ogeler.add(_baslik(obek = o));
      ogeler.add(satir(k));
    }
    if (arsiv.isNotEmpty) {
      ogeler.add(ExpansionTile(
        key: const Key('koc-arsiv'),
        shape: const Border(),
        leading: const Icon(Icons.archive_outlined),
        title: Text('Arşiv (${arsiv.length})'),
        children: [for (final k in arsiv) KocSohbetSatiri(kanal: k, son: sonlar[k.id], secili: aktif == k.id, onTap: () => _ac(k.id))],
      ));
    }
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: ogeler);
  }

  Widget _sonuclar(List<KocKanal> kanallar, List<KocProje> projeler) {
    final kelimeler = araKelimeleri(_sorgu);
    final arsiv = ref.watch(kocArsivKanallarProvider).value ?? const <KocKanal>[];
    final adlar = {anaKanal: 'Ana kanal', for (final k in [...kanallar, ...arsiv]) k.id: k.baslik};
    final simdi = ref.watch(clockProvider)();
    final adlilar = [for (final k in [...kanallar, ...arsiv]) if (araEslesir(k.baslik, kelimeler)) k];
    final projeSonuc = [for (final p in projeler) if (araEslesir(p.ad, kelimeler)) p];
    final mesajlar = _sonuc;
    if (mesajlar != null && mesajlar.isEmpty && adlilar.isEmpty && projeSonuc.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Bu kelimelerle bir şey bulunamadı.')));
    }
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      for (final p in projeSonuc)
        ListTile(
          leading: Icon(Icons.folder_rounded, color: kocProjeRengi(p.renk, Theme.of(context).brightness)),
          title: Text(p.ad),
          onTap: () => _projeAc(p.id),
        ),
      for (final k in adlilar) ListTile(leading: const Icon(Icons.chat_bubble_outline_rounded), title: Text(k.baslik, maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => _ac(k.id)),
      if (mesajlar != null && mesajlar.isNotEmpty) _baslik('Mesajlar'),
      for (final m in mesajlar ?? const <KocMesaj>[])
        ListTile(
          key: Key('koc-ara-${m.id}'),
          title: Text(adlar[m.kanal] ?? 'Sohbet', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
          subtitle: Text(araParcasi(mdDuz(m.metin), _sorgu, uzunluk: 110), maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: Text(listeZamani(m.zaman.toLocal(), simdi)),
          onTap: () => _ac(m.kanal, hedef: m),
        ),
    ]);
  }
}

/// Listedeki bir sohbet. Uzun basınca (ya da ⋮ ile) sohbet menüsü açılır.
class KocSohbetSatiri extends ConsumerWidget {
  const KocSohbetSatiri({super.key, required this.kanal, required this.son, required this.secili, required this.onTap});
  final KocKanal kanal;
  final KocSohbetSonu? son;
  final bool secili;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final simdi = ref.watch(clockProvider)();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ListTile(
        key: Key('koc-kanal-${kanal.id}'),
        dense: true,
        selected: secili,
        selectedTileColor: cs.surfaceContainer,
        title: Text(kanal.baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
        subtitle: son == null ? null : Text(kocOnizleme(son!), maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (kanal.genel) Icon(kocGenelSimge, size: 15, color: cs.onSurfaceVariant),
          if (kanal.sabit) Icon(Icons.push_pin_rounded, size: 15, color: cs.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(listeZamani((son?.zaman ?? kanal.guncellendi).toLocal(), simdi)),
        ]),
        onTap: onTap,
        onLongPress: () => kocKanalMenusu(context, ref, kanal),
      ),
    );
  }
}

/// Bir sohbetin menüsü: ad, sabitleme, proje, arşiv.
Future<void> kocKanalMenusu(BuildContext context, WidgetRef ref, KocKanal k) async {
  final secim = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (anahtar, simge, ad) in [
          ('ad', Icons.edit_outlined, 'Yeniden adlandır'),
          ('sabit', k.sabit ? Icons.push_pin_rounded : Icons.push_pin_outlined, k.sabit ? 'Sabitlemeyi kaldır' : 'Sabitle'),
          if (!k.genel) ('proje', Icons.folder_outlined, 'Projeye taşı'),
          ('arsiv', k.arsiv ? Icons.unarchive_outlined : Icons.archive_outlined, k.arsiv ? 'Arşivden çıkar' : 'Arşivle'),
        ])
          ListTile(key: Key('koc-kanal-menu-$anahtar'), leading: Icon(simge), title: Text(ad), onTap: () => Navigator.pop(c, anahtar)),
      ]),
    ),
  );
  if (secim == null || !context.mounted) return;
  final depo = ref.read(kocKanalDeposuProvider);
  switch (secim) {
    case 'ad':
      final ad = await _adSor(context, k.baslik);
      if (ad != null) await depo.adlandir(k.id, ad);
    case 'sabit':
      await depo.sabitle(k.id, !k.sabit);
    case 'arsiv':
      if (!k.arsiv && ref.read(kocAktifKanalProvider) == k.id) ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
      await depo.arsivle(k.id, arsiv: !k.arsiv);
    case 'proje':
      final secilen = await _projeSec(context, ref, k.projeId);
      if (secilen != null) await depo.projeyeTasi(k.id, secilen.isEmpty ? null : secilen);
  }
}

Future<String?> _adSor(BuildContext context, String eski) => showDialog<String>(context: context, builder: (_) => _AdPenceresi(eski));

class _AdPenceresi extends StatefulWidget {
  const _AdPenceresi(this.eski);
  final String eski;
  @override
  State<_AdPenceresi> createState() => _AdPenceresiState();
}

class _AdPenceresiState extends State<_AdPenceresi> {
  late final _c = TextEditingController(text: widget.eski);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Sohbetin adı'),
        content: TextField(key: const Key('koc-kanal-ad'), controller: _c, autofocus: true, maxLength: 60, onSubmitted: (s) => Navigator.pop(context, s)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
          FilledButton(key: const Key('koc-kanal-ad-kaydet'), onPressed: () => Navigator.pop(context, _c.text), child: const Text('Kaydet')),
        ],
      );
}

/// Dönen: proje kimliği, '' (projesiz) ya da null (vazgeçildi).
Future<String?> _projeSec(BuildContext context, WidgetRef ref, String? simdiki) async {
  final projeler = [for (final p in await ref.read(kocProjeDeposuProvider).hepsi()) if (!p.arsiv) p];
  if (!context.mounted) return null;
  final secim = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        for (final p in projeler)
          ListTile(
            leading: Icon(Icons.folder_rounded, color: kocProjeRengi(p.renk, Theme.of(c).brightness)),
            title: Text(p.ad),
            trailing: p.id == simdiki ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(c, p.id),
          ),
        ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Yeni proje'), onTap: () => Navigator.pop(c, '+')),
        if (simdiki != null) ListTile(leading: const Icon(Icons.folder_off_outlined), title: const Text('Projeden çıkar'), onTap: () => Navigator.pop(c, '')),
      ]),
    ),
  );
  if (secim != '+' || !context.mounted) return secim;
  return kocProjeDuzenle(context, ref);
}
