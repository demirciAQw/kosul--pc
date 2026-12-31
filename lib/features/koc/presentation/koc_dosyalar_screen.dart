import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../../nobet/domain/anlasma.dart';
import '../../nobet/nobet_providers.dart' show anlasmaDeposuProvider, anlasmalarProvider, nobetAyariProvider;
import '../../saglik/domain/saglik.dart' show saglikGunAdi;
import '../../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;
import '../data/koc_belge_okuyucu.dart' show belgeMetniOku, metinDosyasiOku;
import '../data/koc_tablo_deposu.dart';
import '../domain/koc_bilgi.dart' show islenenDosyalar;
import '../domain/koc_dosya.dart';
import '../domain/koc_gorev.dart';
import '../domain/koc_istek.dart' show anaKanal;
import '../domain/koc_tablo.dart';
import '../koc_providers.dart';
import '../domain/kisa_kimlik.dart';
import 'koc_ek_secici.dart';
import 'koc_form.dart' show TabloAlanlari;

/// Yazma alanına metin (ve ek) koyup ana sohbeti açar; göndermez.
void _kocaYaz(BuildContext context, WidgetRef ref, KocTaslak t) {
  ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
  ref.read(kocYazilacakProvider.notifier).sec(t);
  context.go(AppRoutes.koc);
}

/// Koçtan seçilen soruları etiketlemesini isteyen mesajı hazırlar; öğrenci gönderir.
void kocaEtiketlet(BuildContext context, WidgetRef ref, List<String> idler) {
  const enCok = 30;
  if (idler.isEmpty) return;
  if (idler.length > enCok) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bir seferde ilk $enCok soru yazıldı.')));
  }
  _kocaYaz(
      context,
      ref,
      KocTaslak(
          metin: 'Şu soruları etiketle: ${idler.take(enCok).map(kisaKimlik).join(', ')}. '
              'Aynı testten olanlara aynı test adını ver. Tarifi yetmeyen olmadıkça fotoğraf açma.'));
}

/// Seçilen dosyaları "Koçun dosyaları"na koyar ve eklenenleri döner.
Future<List<KocDosya>> kocaDosyaVer(BuildContext context, WidgetRef ref, KocEkKaynagi kaynak) async {
  final messenger = ScaffoldMessenger.of(context);
  final medya = ref.read(mediaStorageProvider);
  final depo = ref.read(kocDosyaDeposuProvider);
  final eklenen = <KocDosya>[];
  try {
    for (final y in await kocEkAl(ref, kaynak, uyari: (m) => messenger.showSnackBar(SnackBar(content: Text(m))))) {
      await depo.rafaKoy(y, boyut: await medya.resolve(y).length());
      if (await depo.bul(y) case final d?) eklenen.add(d);
    }
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Dosya eklenemedi.')));
  }
  return eklenen;
}

/// Koçtan dosyayı takip etmesini isteyen mesajı hazırlar; öğrenci gönderir. Koç dosyayı bir kez okur,
/// sonrası görevlerden ve günlük çizelgeden yürür: dosya her mesajda yeniden gitmez. Görev sorulu istenir:
/// sorusuz görev yalnız öğrenci yazınca işler, soruluyu telefon her akşam kendisi (ücretsiz) sorar.
void kocTakipEtsin(BuildContext context, WidgetRef ref, List<KocDosya> dosyalar) {
  final okunan = [for (final d in dosyalar) if (d.tur.okunur) d.yol];
  if (okunan.length < dosyalar.length) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç bu türün içini okuyamaz, dosya yalnız saklandı.')));
  }
  if (okunan.isEmpty) return;
  _kocaYaz(
      context,
      ref,
      KocTaslak(
        metin: '${okunan.length == 1 ? 'Bu dosyayı' : 'Bu dosyaları'} takip et: oku, yapılacakları tarihleriyle görevlerime yaz. '
            'Her akşam bana bunu soran bir görev de aç; cevabıma ve günlük çizelgeme bakıp neyi yaptığımı, neyi atladığımı söyle.',
        ekler: okunan,
      ));
}

/// "Koçun dosyaları": koçun görevleri, doldurduğu tablolar, öğrenci hakkında bildikleri ve öğrencinin
/// ona verdiği dosyalar. Hepsi telefonda durur; koça her mesajda yalnız dizini gider.
class KocDosyalarScreen extends ConsumerStatefulWidget {
  const KocDosyalarScreen({super.key});

  @override
  ConsumerState<KocDosyalarScreen> createState() => _KocDosyalarScreenState();
}

class _KocDosyalarScreenState extends ConsumerState<KocDosyalarScreen> {
  bool _yukleniyor = false;

  Future<void> _dosyaEkle() async {
    final kaynak = await kocEkKaynagiSec(context);
    if (kaynak == null || !mounted) return;
    setState(() => _yukleniyor = true);
    await kocaDosyaVer(context, ref, kaynak);
    if (mounted) setState(() => _yukleniyor = false);
  }

  Future<void> _gorevEkle() async {
    final yazi = TextEditingController();
    var an = GorevAni.aksam;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Koç her gün ne sorsun?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(key: const Key('gorev-soru'), controller: yazi, autofocus: true, maxLength: 200, decoration: const InputDecoration(hintText: 'Bugün kaç sayfa kitap okudun?')),
            Wrap(spacing: 8, children: [for (final a in GorevAni.values) ChoiceChip(label: Text(a.ad), selected: an == a, onSelected: (_) => setS(() => an = a))]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            FilledButton(key: const Key('gorev-kaydet'), onPressed: () => Navigator.pop(c, true), child: const Text('Ekle')),
          ],
        ),
      ),
    );
    final soru = yazi.text.trim();
    if (ok != true || soru.isEmpty) return;
    try {
      await ref.read(kocGorevDeposuProvider).ekle(baslik: soru.length > 100 ? soru.substring(0, 100) : soru, soru: soru, an: an, kaynak: 'ben');
    } on ArgumentError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${e.message}')));
    }
  }

  /// İlk anlaşma telefon nöbetidir: bitince nöbet kapanır.
  Future<void> _anlasmaBitir(Anlasma a) async {
    if (a.id != ilkAnlasmaId) return ref.read(anlasmaDeposuProvider).bitir(a.id);
    final ayar = await ref.read(nobetAyariProvider.future);
    await ref.read(nobetAyariProvider.notifier).guncelle(ayar.copyWith(acik: false));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soluk = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final gorevler = ref.watch(kocGorevHalleriProvider).value ?? const <GorevHali>[];
    final tablolar = ref.watch(kocTablolarProvider).value ?? hazirTablolar;
    final dosyalar = [for (final d in (ref.watch(kocDosyalarProvider).value ?? const <String, KocDosya>{}).values) if (d.rafta) d]..sort((a, b) => b.zaman.compareTo(a.zaman));
    final bugun = gunAnahtariYaz(ref.read(clockProvider)());
    final anlasmalar = [for (final a in ref.watch(anlasmalarProvider).value ?? const <Anlasma>[]) if (a.gecerli(bugun)) a];
    final ozetler = islenenDosyalar(ref.watch(kocBilgilerProvider).value ?? const []);

    Widget baslik(String s, {Widget? sag}) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 0, 4),
          child: Row(children: [Expanded(child: Text(s, style: theme.textTheme.titleMedium)), if (sag != null) sag]),
        );
    Widget satir(String anahtar, IconData simge, String ad, String alt, VoidCallback onTap) => ListTile(
          key: Key(anahtar),
          leading: Icon(simge),
          title: Text(ad),
          subtitle: alt.isEmpty ? null : Text(alt, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Koçun dosyaları')),
      body: ListView(key: const Key('koc-dosyalar'), padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        Text('Koç seni buradan tanır. Hepsini okuyabilir, düzeltebilir ve kapatabilirsin.', style: soluk),
        baslik('Görevleri', sag: IconButton(key: const Key('gorev-ekle'), tooltip: 'Görev ekle', onPressed: _gorevEkle, icon: const Icon(Icons.add_rounded))),
        Card(child: Column(children: [for (final h in gorevler) _GorevSatiri(h)])),
        if (anlasmalar.isNotEmpty) ...[
          baslik('Anlaşmalarımız'),
          Card(
            child: Column(children: [
              for (final a in anlasmalar)
                ListTile(
                  key: Key('anlasma-${a.id}'),
                  leading: const Icon(Icons.handshake_outlined),
                  title: Text(a.metin),
                  subtitle: a.elSikisma == null ? null : Text('${saglikGunAdi(gunAnahtariYaz(a.elSikisma!))} el sıkıştınız'),
                  trailing: IconButton(tooltip: 'Bitir', onPressed: () => _anlasmaBitir(a), icon: const Icon(Icons.close_rounded, size: 20)),
                ),
            ]),
          ),
        ],
        baslik('Tablolar',
            sag: IconButton(
              key: const Key('tablo-ekle'),
              tooltip: 'Yeni bir şey takip et',
              onPressed: () => _kocaYaz(context, ref, const KocTaslak(metin: 'Yeni bir şey takip etmek istiyorum: ')),
              icon: const Icon(Icons.add_rounded),
            )),
        Card(
          child: Column(children: [
            for (final t in tablolar)
              if (!t.arsiv) satir('tablo-${t.id}', Icons.table_chart_outlined, t.ad, t.aciklama, () => context.push(AppRoutes.kocTablo(t.id))),
          ]),
        ),
        if (tablolar.any((t) => t.arsiv))
          ExpansionTile(title: Text('Arşiv (${tablolar.where((t) => t.arsiv).length})'), children: [
            for (final t in tablolar)
              if (t.arsiv) satir('tablo-${t.id}', Icons.archive_outlined, t.ad, t.aciklama, () => context.push(AppRoutes.kocTablo(t.id))),
          ]),
        baslik('Senin hakkında'),
        Card(
          child: Column(children: [
            satir('dosya-bildikleri', Icons.fact_check_outlined, 'Koçun bildikleri', 'Dosyalardan ve sohbetten çıkardıkları', () => context.push(AppRoutes.kocBilgi)),
            satir('dosya-hakkimda', Icons.person_outline_rounded, 'Hakkımda', 'Senin onayladıkların', () => context.push(AppRoutes.kocHakkimda)),
            satir('dosya-takvim', Icons.event_note_outlined, 'Günlük çizelge', 'Gün gün ne yaptığın ve koçun notları', () => context.push(AppRoutes.kocTakvimi)),
            satir('dosya-hedef', Icons.flag_outlined, 'Hedefim', 'Bölüm ve hedef netler', () => context.push(AppRoutes.hedef)),
          ]),
        ),
        baslik('Ders kitapları'),
        Card(child: satir('dosya-kitaplar', Icons.menu_book_outlined, 'MEB kitapları', 'Koça ders kitaplarını okut, eksik konularını tahmin etsin', () => context.push(AppRoutes.kocKitaplar))),
        baslik('Ona verdiğin dosyalar',
            sag: IconButton(
              key: const Key('raf-ekle'),
              tooltip: 'Dosya ekle',
              onPressed: _yukleniyor ? null : _dosyaEkle,
              icon: _yukleniyor ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_rounded),
            )),
        if (dosyalar.isEmpty)
          Text('Her türden dosya koyabilirsin. Koç adını görür, gerekince açıp okur.', style: soluk)
        else
          Card(child: Column(children: [for (final d in dosyalar) _DosyaSatiri(d, ozetler[d.yol])])),
      ]),
    );
  }
}

class _GorevSatiri extends ConsumerWidget {
  const _GorevSatiri(this.h);
  final GorevHali h;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = h.gorev;
    final depo = ref.read(kocGorevDeposuProvider);
    final bugun = '${h.hal.ad}${h.not.isEmpty ? '' : ': ${h.not}'}';
    return ListTile(
      key: Key('gorev-satiri-${g.id}'),
      title: Text(g.baslik),
      subtitle: Text([if (g.aciklama.isNotEmpty) g.aciklama else g.zamanMetni, 'Bugün: $bugun'].join('\n')),
      isThreeLine: true,
      trailing: Switch(
        key: Key('gorev-anahtar-${g.id}'),
        value: g.durum == GorevDurumu.acik,
        onChanged: (v) => depo.guncelle(g.id, durum: v ? GorevDurumu.acik : GorevDurumu.kapali, beklet: () => null),
      ),
      onLongPress: g.hazir
          ? null
          : () async {
              final sil = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Görev silinsin mi?'),
                  content: Text(g.baslik),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
                  ],
                ),
              );
              if (sil == true) await depo.sil(g.id);
            },
    );
  }
}

class _DosyaSatiri extends ConsumerWidget {
  const _DosyaSatiri(this.d, this.ozet);
  final KocDosya d;
  final String? ozet;

  Future<void> _ac(BuildContext context, WidgetRef ref) async {
    if (d.tur == KocDosyaTuru.metin || d.tur == KocDosyaTuru.belge) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _MetinSayfasi(d)));
      return;
    }
    await _paylas(context, ref);
  }

  /// Öbür türler telefondaki kendi uygulamasında açılır.
  Future<void> _paylas(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(ref.read(mediaStorageProvider).resolve(d.yol).path)], fileNameOverrides: [d.ad]));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Dosya açılamadı.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        key: Key('raf-${d.yol}'),
        leading: d.tur == KocDosyaTuru.gorsel ? KocEkResmi(yol: d.yol, boyut: 44) : Icon(KocEkResmi.simge(d.tur, d.ad)),
        title: Text(d.ad, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(ozet ?? '${boyutMetni(d.boyut)} · ${d.tur.okunur ? 'koç daha okumadı' : 'yalnız saklanır'}', maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: d.tur == KocDosyaTuru.gorsel ? null : () => _ac(context, ref),
        trailing: PopupMenuButton<String>(
          key: Key('raf-menu-${d.yol}'),
          onSelected: (s) async {
            switch (s) {
              case 'okut':
                _kocaYaz(context, ref, KocTaslak(metin: 'Bu dosyayı oku, benim hakkımda işine yarayacakları kaydet.', ekler: [d.yol]));
              case 'takip':
                kocTakipEtsin(context, ref, [d]);
              case 'paylas':
                await _paylas(context, ref);
              case 'cikar':
                await ref.read(kocDosyaDeposuProvider).raftanCikar(d.yol);
            }
          },
          itemBuilder: (_) => [
            if (d.tur.okunur) const PopupMenuItem(value: 'okut', child: Text('Koça okut')),
            if (d.tur.okunur) const PopupMenuItem(value: 'takip', child: Text('Koç takip etsin')),
            const PopupMenuItem(value: 'paylas', child: Text('Başka uygulamada aç')),
            const PopupMenuItem(value: 'cikar', child: Text('Listeden çıkar')),
          ],
        ),
      );
}

/// Metin ve belgelerin okunduğu sayfa.
class _MetinSayfasi extends ConsumerStatefulWidget {
  const _MetinSayfasi(this.d);
  final KocDosya d;
  @override
  ConsumerState<_MetinSayfasi> createState() => _MetinSayfasiState();
}

class _MetinSayfasiState extends ConsumerState<_MetinSayfasi> {
  late final Future<String> _metin = () {
    final yol = ref.read(mediaStorageProvider).resolve(widget.d.yol).path;
    return widget.d.tur == KocDosyaTuru.belge ? belgeMetniOku(yol, widget.d.ad) : metinDosyasiOku(yol, widget.d.ad);
  }();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.d.ad, overflow: TextOverflow.ellipsis)),
        body: FutureBuilder(
          future: _metin,
          builder: (c, s) {
            if (s.hasError) return const Center(child: Text('Bu dosyanın içi okunamadı.'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final m = s.data!;
            // Çok uzun metin ekranı dondurmasın.
            final kisa = m.length > kocMetinEnCokKarakter ? '${m.substring(0, kocMetinEnCokKarakter)}\n…' : m;
            return SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + altBosluk(c)), child: SelectableText(kisa));
          },
        ),
      );
}

/// Bir tablonun son üç ayı: oku, düzelt, ekle, paylaş.
class KocTabloScreen extends ConsumerWidget {
  const KocTabloScreen({super.key, required this.id});
  final String id;

  Future<void> _paylas(BuildContext context, KocTablo t, List<TabloSatiri> l) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dosya = File('${(await getTemporaryDirectory()).path}/kocum_tablo.md');
      await dosya.writeAsString(tabloMarkdown(t, l), flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(dosya.path, mimeType: 'text/markdown')], subject: t.ad));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Paylaşılamadı.')));
    }
  }

  Future<void> _satirAc(BuildContext context, WidgetRef ref, KocTablo t, TabloSatiri? s) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (c) => Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + altBosluk(c)), child: _SatirFormu(tablo: t, satir: s)),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = (ref.watch(kocTablolarProvider).value ?? hazirTablolar).where((x) => x.id == id).firstOrNull;
    if (t == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Tablo bulunamadı.')));
    final satirlar = ref.watch(kocTabloSatirlariProvider(id)).value;
    final yazilir = KocTabloDeposu.yazilabilir(t);
    final ort = tabloOrtalamasi(t, satirlar ?? const []);
    final sutunlar = [...t.sutunlar.map((s) => (s.ad, s.baslik)), if (t.id == tabloBos) (telefonSutunu, telefonSutunu)];
    final gunler = <String, List<TabloSatiri>>{};
    for (final s in satirlar ?? const <TabloSatiri>[]) {
      (gunler[s.gun] ??= []).add(s);
    }
    final depo = ref.read(kocTabloDeposuProvider);

    return Scaffold(
      appBar: AppBar(title: Text(t.ad), actions: [
        if (satirlar != null && satirlar.isNotEmpty)
          IconButton(key: const Key('tablo-paylas'), tooltip: 'Paylaş', onPressed: () => _paylas(context, t, satirlar), icon: const Icon(Icons.ios_share_rounded)),
        if (t.id == tabloUyku) IconButton(tooltip: 'Uyku kayıtlarını düzelt', onPressed: () => context.push(AppRoutes.saglik), icon: const Icon(Icons.edit_outlined)),
        if (!t.hazir)
          PopupMenuButton<String>(
            key: const Key('tablo-menu'),
            onSelected: (s) async {
              if (s == 'arsiv') return depo.guncelle(t.id, arsiv: !t.arsiv);
              final sil = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('"${t.ad}" silinsin mi?'),
                  content: const Text('Tablo, bütün satırları ve ona yazan görev silinir.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
                    FilledButton(key: const Key('tablo-sil-onay'), onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
                  ],
                ),
              );
              if (sil != true) return;
              if (context.mounted) context.pop();
              await depo.sil(t.id);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'arsiv', child: Text(t.arsiv ? 'Arşivden çıkar' : 'Arşivle')),
              const PopupMenuItem(value: 'sil', child: Text('Sil')),
            ],
          ),
      ]),
      floatingActionButton: yazilir && !t.arsiv
          ? FloatingActionButton.extended(key: const Key('tablo-satir-ekle'), onPressed: () => _satirAc(context, ref, t, null), icon: const Icon(Icons.add_rounded), label: const Text('Satır'))
          : null,
      body: satirlar == null
          ? const Center(child: CircularProgressIndicator())
          : satirlar.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Henüz satır yok. ${t.aciklama}', textAlign: TextAlign.center)))
              : ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 96 + altBosluk(context)), children: [
                  if (ort.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(ort, key: const Key('tablo-ort'), style: theme.textTheme.titleSmall)),
                  for (final e in gunler.entries) ...[
                    Padding(padding: const EdgeInsets.fromLTRB(4, 12, 0, 4), child: Text(saglikGunAdi(e.key), style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary))),
                    Card(
                      child: Column(children: [
                        for (final s in e.value)
                          ListTile(
                            key: s.id.isEmpty ? null : Key('satir-${s.id}'),
                            dense: true,
                            title: Text([for (final (ad, b) in sutunlar) if ((s.degerler[ad] ?? '').isNotEmpty) '$b: ${s.degerler[ad]}'].join('\n')),
                            subtitle: Text([satirKaynakAdi(s.kaynak), for (final x in s.etiketler) '#$x'].join(' · ')),
                            onTap: s.id.isEmpty ? null : () => _satirAc(context, ref, t, s),
                          ),
                      ]),
                    ),
                  ],
                ]),
    );
  }
}

/// Satır ekleme, düzeltme ve silme. Okulda işlenenlerde yalnız konu düzelir.
class _SatirFormu extends ConsumerStatefulWidget {
  const _SatirFormu({required this.tablo, this.satir});
  final KocTablo tablo;
  final TabloSatiri? satir;
  @override
  ConsumerState<_SatirFormu> createState() => _SatirFormuState();
}

class _SatirFormuState extends ConsumerState<_SatirFormu> {
  late final _degerler = {...?widget.satir?.degerler}..remove(telefonSutunu);
  late final _etiket = TextEditingController(text: widget.satir?.etiketler.join(', ') ?? '');
  late DateTime _gun = widget.satir == null ? ref.read(clockProvider)() : DateTime.parse(widget.satir!.gun);
  String? _hata;

  /// `okulda_islenen` satırı (okul ve DYK tablosu).
  String? get _okulId => (widget.satir?.id ?? '').startsWith('okul:') ? widget.satir!.id.substring(5) : null;
  String get _konuAlani => widget.tablo.id == tabloOkul ? 'Konu' : 'Ne';

  @override
  void dispose() {
    _etiket.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    try {
      final okul = _okulId;
      if (okul != null) {
        final k = (_degerler[_konuAlani] ?? '').trim();
        if (k.isEmpty) throw ArgumentError('Konu boş olamaz.');
        await ref.read(kocCizelgeDeposuProvider).okulGuncelle(okul, konu: k);
      } else {
        await ref.read(kocFormKaydiProvider).tablo(widget.tablo, _gun, _degerler, etiketler: etiketleriTemizle(_etiket.text.split(',')), id: widget.satir?.id);
      }
      if (mounted) sayfayiKapat(context);
    } on ArgumentError catch (e) {
      setState(() => _hata = '${e.message}');
    }
  }

  Future<void> _sil() async {
    final okul = _okulId;
    okul != null ? await ref.read(kocCizelgeDeposuProvider).okulSil(okul) : await ref.read(kocTabloDeposuProvider).satirSil(widget.satir!.id);
    if (mounted) sayfayiKapat(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tablo;
    final simdi = ref.read(clockProvider)();
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(t.ad, style: Theme.of(context).textTheme.titleMedium)),
          TextButton(
            key: const Key('satir-gun'),
            onPressed: _okulId != null
                ? null
                : () async {
                    final d = await showDatePicker(context: context, firstDate: DateTime(simdi.year - 1), lastDate: simdi, initialDate: _gun);
                    if (d != null) setState(() => _gun = d);
                  },
            child: Text(saglikGunAdi(gunAnahtariYaz(_gun))),
          ),
        ]),
        const SizedBox(height: 8),
        TabloAlanlari(
          tablo: _okulId == null ? t : KocTablo(id: t.id, ad: t.ad, sutunlar: [KocSutun(_konuAlani)]),
          degerler: _degerler,
          degisti: () => setState(() {}),
        ),
        if (_okulId == null)
          TextField(controller: _etiket, decoration: const InputDecoration(labelText: 'Etiketler (isteğe bağlı, virgülle)', isDense: true, border: OutlineInputBorder())),
        if (_hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 12),
        Row(children: [
          if (widget.satir != null) TextButton(key: const Key('satir-sil'), onPressed: _sil, child: const Text('Sil')),
          const Spacer(),
          FilledButton(key: const Key('satir-kaydet'), onPressed: _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}
