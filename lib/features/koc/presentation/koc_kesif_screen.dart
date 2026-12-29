import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../question_bank/presentation/widgets/media_image.dart';
import '../../question_bank/presentation/widgets/question_tile.dart' show statusColor;
import '../../question_bank/question_bank_providers.dart';
import '../data/koc_arac_yurutucu.dart' show GosterilenSorular;
import '../data/koc_kanal_deposu.dart' show yeniGenelKanal;
import '../domain/koc_istek.dart';
import '../koc_providers.dart';
import 'koc_mesaj_gorunumu.dart';
import 'koc_yazma_alani.dart';

/// Defterden "Koçla keşfet": en çok bu kadar soru.
const kesifEnCok = 40;

/// Soruları koçla keşfe açar (Claude'a istek gitmez; istek ilk mesajla gider).
void kocKesifAc(BuildContext context, WidgetRef ref, List<String> idler, {String? sec, String? baslik}) {
  if (idler.isEmpty) return;
  ref.read(kocKesifProvider.notifier).goster(GosterilenSorular(idler: idler.take(kesifEnCok).toList(), sec: sec, baslik: baslik));
  context.push(AppRoutes.kocKesif);
}

/// "Koçla keşif": üstte sorular (elle kaydırılır, dokunulur), altta koçun paneli. Hangi soruya
/// bakıldığı koça sonraki mesajla gider; koç da listeden soru öne çıkarabilir.
class KocKesifScreen extends ConsumerStatefulWidget {
  const KocKesifScreen({super.key});
  @override
  ConsumerState<KocKesifScreen> createState() => _KocKesifScreenState();
}

class _KocKesifScreenState extends ConsumerState<KocKesifScreen> {
  late final _sayfa = PageController(initialPage: _yer(ref.read(kocKesifProvider)));
  late final _kesif = ref.read(kocKesifProvider.notifier);
  final _yazma = GlobalKey<KocYazmaAlaniState>();
  final _panel = DraggableScrollableController();

  @override
  void initState() {
    super.initState();
    // Keşif koçladır: genel sohbet açık kalmışsa ana kanala geçilir.
    Future.microtask(() async {
      final aktif = ref.read(kocAktifKanalProvider);
      final genel = aktif == yeniGenelKanal || (await ref.read(kocKanalDeposuProvider).genelIdler()).contains(aktif);
      if (genel && mounted) ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    });
  }

  static int _yer(GosterilenSorular? k) => k == null || k.sec == null ? 0 : k.idler.indexOf(k.sec!).clamp(0, k.idler.length);

  @override
  void dispose() {
    _sayfa.dispose();
    _panel.dispose();
    // Ekrandan çıkınca koç "ekranda" sanmasın (ağaç sökülürken sağlayıcı değiştirilemez).
    final kesif = _kesif;
    Future.microtask(() {
      try {
        kesif.kapat();
      } catch (_) {}
    });
    super.dispose();
  }

  static const _acilis = 0.42, _enKucuk = 0.34;

  /// Kodla gidilen sayfa; kayma bitince null.
  int? _hedef;

  Future<void> _git(int i) async {
    if (!_sayfa.hasClients || _sayfa.page?.round() == i) return;
    _hedef = i;
    await _sayfa.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    if (_hedef == i) _hedef = null;
  }

  @override
  Widget build(BuildContext context) {
    final k = ref.watch(kocKesifProvider);
    ref.listen(kocKesifProvider, (_, y) {
      if (y != null) WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_git(_yer(y)));
      });
    });
    if (k == null) {
      return Scaffold(appBar: AppBar(title: const Text('Koçla keşif')), body: const Center(child: Text('Açık soru yok.')));
    }
    final yer = _yer(k);
    return Scaffold(
      appBar: AppBar(
        title: Text(k.baslik ?? 'Koçla keşif', overflow: TextOverflow.ellipsis),
        actions: [
          Center(child: Text('${yer + 1} / ${k.idler.length}')),
          IconButton(
            tooltip: 'Sorunun ayrıntısı',
            icon: const Icon(Icons.open_in_full_rounded),
            onPressed: () => context.push(AppRoutes.question(k.idler[yer])),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, sinir) => Stack(children: [
          // Soru ve küçük resimler panelin altında kalmaz: panel küçülünce alan büyür, panel
          // büyüyünce soru yerinde durur, panel üstüne gelir.
          ListenableBuilder(
            listenable: _panel,
            builder: (_, cocuk) => Positioned.fill(bottom: sinir.maxHeight * (_panel.isAttached ? _panel.size : _acilis).clamp(_enKucuk, _acilis), child: cocuk!),
            child: Column(children: [
              Expanded(
                child: PageView.builder(
                  key: const Key('kesif-sayfalar'),
                  controller: _sayfa,
                  itemCount: k.idler.length,
                  onPageChanged: (i) {
                    // Uzaktaki soruya kayarken aradan geçilen sayfalar seçilmiş sayılmaz.
                    if (_hedef == null) _kesif.sec(k.idler[i]);
                  },
                  itemBuilder: (_, i) => _Soru(id: k.idler[i]),
                ),
              ),
              if (k.idler.length > 1) _Serit(k: k, sec: (id) => _kesif.sec(id)),
            ]),
          ),
          DraggableScrollableSheet(
            controller: _panel,
            initialChildSize: _acilis,
            minChildSize: _enKucuk,
            maxChildSize: 0.94,
            snap: true,
            snapSizes: const [_acilis, 0.7],
            builder: (context, kaydir) => _Panel(kaydir: kaydir, yazma: _yazma),
          ),
        ]),
      ),
    );
  }
}

class _Soru extends ConsumerWidget {
  const _Soru({required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(questionByIdProvider(id));
    final c = a.value;
    if (c == null) return Center(child: a.isLoading ? const CircularProgressIndicator() : const Text('Bu soru silinmiş.'));
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: c.questionImage == null
              ? Center(child: SingleChildScrollView(child: Text([c.locationText, if (c.note != null) c.note!].join('\n'), textAlign: TextAlign.center)))
              : GestureDetector(
                  onTap: () => openImageZoom(context, c.questionImage!),
                  child: ClipRRect(borderRadius: BorderRadius.circular(12), child: MediaImage(c.questionImage!, fit: BoxFit.contain, cacheWidth: 1200)),
                ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: c.status.label, style: TextStyle(color: statusColor(c.status), fontWeight: FontWeight.w600)),
            TextSpan(text: ' · ${[c.subject, if (c.topicText != null) c.topicText!, if (c.reasonText != null) c.reasonText!].join(' · ')}'),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
      ]),
    );
  }
}

/// Küçük resimler: dokununca o soruya geçilir.
class _Serit extends StatelessWidget {
  const _Serit({required this.k, required this.sec});
  final GosterilenSorular k;
  final void Function(String) sec;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 60,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          itemCount: k.idler.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => _Kucuk(id: k.idler[i], secili: k.idler[i] == k.sec, no: i + 1, dokun: () => sec(k.idler[i])),
        ),
      );
}

class _Kucuk extends ConsumerWidget {
  const _Kucuk({required this.id, required this.secili, required this.no, required this.dokun});
  final String id;
  final bool secili;
  final int no;
  final VoidCallback dokun;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final yol = ref.watch(questionByIdProvider(id).select((a) => a.value?.questionImage));
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: secili,
      label: '$no. soru',
      child: InkWell(
        key: Key('kesif-kucuk-$id'),
        onTap: dokun,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 52,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: secili ? cs.primary : cs.outlineVariant, width: secili ? 2.5 : 1),
          ),
          child: yol == null ? Center(child: Text('$no')) : MediaImage(yol, cacheWidth: 160),
        ),
      ),
    );
  }
}

/// Bu keşifte hazır sorular; yazı alanına düşer, gönderen öğrencidir.
const _cipler = ['Bu soruda nerede yanlış yaptım?', 'Bana ipucu ver, ben deneyeyim', 'Bunların ortak hatası ne?'];

class _Panel extends ConsumerWidget {
  const _Panel({required this.kaydir, required this.yazma});
  final ScrollController kaydir;
  final GlobalKey<KocYazmaAlaniState> yazma;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final kanal = ref.watch(kocAktifKanalProvider);
    final d = ref.watch(kocSohbetDenetleyiciProvider.select((d) => (gonderiyor: d.gonderiyor && d.kanal == kanal, adim: d.adim, akiyor: d.akan.isNotEmpty, hata: d.kanal == kanal ? d.hata : null)));
    final gizli = ref.watch(kocGizliProvider).value;
    final mesajlar = [
      for (final m in ref.watch(kocSohbetProvider).value ?? const <KocMesaj>[])
        if (m.kaynak != kocIslemKaynagi) m,
    ];
    final son = mesajlar.length > 12 ? mesajlar.sublist(mesajlar.length - 12) : mesajlar;
    final ogeler = <Widget>[
      if (d.gonderiyor && d.adim != null) KocAdimSatiri(metin: d.adim!),
      if (d.gonderiyor && d.akiyor) const KocAkanYanit(),
      if (d.hata != null) Text(d.hata!, style: TextStyle(color: cs.error)),
      for (final m in son.reversed) KocMesajGorunumu(key: ValueKey(m.id), mesaj: m, gizli: gizli?.gizliMi('koc_sohbet', m.id) ?? false),
    ];
    return Material(
      elevation: 8,
      color: cs.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        // Tutamaç: liste ters kaydığı için panel buradan sürüklenir.
        SingleChildScrollView(
          controller: kaydir,
          physics: const ClampingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(width: 36, height: 4, decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(2))),
          ),
        ),
        Expanded(
          child: ListView(reverse: true, padding: const EdgeInsets.symmetric(horizontal: 14), children: ogeler),
        ),
        if (!d.gonderiyor)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final c in _cipler) Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text(c), onPressed: () => yazma.currentState?.yaz(c))),
              ],
            ),
          ),
        KocYazmaAlani(key: yazma, gonderildi: () {}),
      ]),
    );
  }
}
