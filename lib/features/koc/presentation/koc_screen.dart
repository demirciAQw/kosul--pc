import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/ledger/ledger_service.dart';
import '../../claude_api/claude_providers.dart';
import '../../nobet/presentation/el_sikisma.dart' show AnlasmaSeridi;
import '../../saglik/domain/saglik.dart' show saglikIslemOneki, saglikSozOneki;
import '../../study_session/presentation/screens/session_setup_screen.dart';
import '../data/koc_arac_yurutucu.dart' show HazirOturum;
import '../data/koc_kanal_deposu.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_gizli.dart';
import '../domain/koc_hakkimda_oneri.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_kullanim.dart';
import '../domain/koc_markdown.dart';
import '../domain/koc_veri.dart' show gunAnahtari;
import '../domain/koc_web.dart';
import '../domain/koc_zaman.dart';
import '../../alarm/presentation/alarm_onay.dart';
import '../koc_providers.dart';
import 'koc_gizle.dart';
import 'koc_logo.dart';
import 'koc_mesaj_gorunumu.dart';
import 'koc_sohbet_listesi.dart';
import 'koc_soruyor.dart';
import 'koc_yazma_alani.dart';

const kocIlkBilgi = 'Mesajların ve özet Anthropic\'e gider; gizli kayıtlar gitmez; daha önce gönderilen mesaj gizlenince geri alınmaz.';

/// Boş sohbette görünen başlangıç önerileri: (simge, çip, yazma alanına konan metin).
const _oneriler = [
  (Icons.today_outlined, 'Bugün ne çalışsam?', 'Bugün ne çalışsam? Boş saatlerime ve eksiklerime göre söyle.'),
  (Icons.rule_rounded, 'Yanlışlarıma bak', 'Son yanlışlarıma bakalım, en çok nerede takılıyorum?'),
  (Icons.calendar_month_outlined, 'Haftamı planla', 'Bu haftayı birlikte planlayalım.'),
  (Icons.lightbulb_outline_rounded, 'Konu anlat', 'Bana şu konuyu kısaca anlat: '),
];

/// Koç sekmesi: sohbet, sohbet listesi (soldan açılır), akan yanıt ve yazma alanı.
class KocScreen extends ConsumerStatefulWidget {
  /// [bildirimId]: koç bildirimine dokunulunca (`?bildirim=<id>`) metin sohbete koç mesajı olarak
  /// tek kez düşer; LLM isteği gitmez (yalnız öğrenci yazınca gider).
  const KocScreen({super.key, this.bildirimId});
  final String? bildirimId;

  @override
  ConsumerState<KocScreen> createState() => _KocScreenState();
}

class _KocScreenState extends ConsumerState<KocScreen> {
  final _iskelet = GlobalKey<ScaffoldState>();
  final _yazma = GlobalKey<KocYazmaAlaniState>();
  final _scroll = ScrollController();

  /// Öğrenci yukarıda eski mesajları okuyor: yeni gelenler okuduğu yeri kaydırmasın diye alttaki
  /// görünüm dondurulur, "en alta in" düğmesi çıkar.
  bool _yukarida = false;
  String? _donmusSon;
  String? _donmusAkan;

  /// Aranan mesaj.
  final _hedefAnahtari = GlobalKey();
  String? _hedefId;
  bool _vurgu = false;
  Timer? _vurguBitir;

  /// O an ağaçta olan mesajlar (hedefe giderken yön bulmak için).
  final _cizili = <String>{};

  static const _yukariEsik = 240.0, _asagiEsik = 40.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_kaydi);
    _bildirimiIsle(widget.bildirimId);
  }

  @override
  void didUpdateWidget(KocScreen old) {
    super.didUpdateWidget(old);
    if (old.bildirimId != widget.bildirimId) _bildirimiIsle(widget.bildirimId);
  }

  @override
  void dispose() {
    _vurguBitir?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _bildirimiIsle(String? id) {
    if (id == null || id.isEmpty) return;
    Future.microtask(() async {
      try {
        // Bildirim ana kanala düşer: başka sohbet açık kalmışsa oraya geçilir.
        ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
        // Günlük sorunun bildirimi: formu hemen açılır. Koçun kendi mesajında açılmaz: mesajı örter.
        if (!await ref.read(kocBildirimServisiProvider).dokunuldu(id)) return;
        final s = await ref.read(kocSoruServisiProvider).izle().first;
        if (s != null && (s.olay.form || s.olay.cikis) && mounted) await kocSorusuPenceresi(context, s);
      } catch (_) {}
    });
  }

  void _kaydi() {
    final p = _scroll.positions.last;
    if (!_yukarida && p.pixels > _yukariEsik) {
      final d = ref.read(kocSohbetDenetleyiciProvider);
      final akan = d.gonderiyor && d.kanal == ref.read(kocAktifKanalProvider) ? d.akan : '';
      setState(() {
        _yukarida = true;
        _donmusSon = (ref.read(kocSohbetProvider).value ?? const <KocMesaj>[]).lastOrNull?.id;
        _donmusAkan = akan.isEmpty ? null : akan;
      });
    } else if (_yukarida && p.pixels < _asagiEsik && _hedefId == null) {
      setState(_coz);
    }
    // Yukarı kaydırdıkça eski mesajlar parça parça yüklenir.
    if (p.userScrollDirection != ScrollDirection.idle && p.extentAfter < 600) _dahaFazla();
  }

  void _coz() {
    _yukarida = false;
    _donmusSon = null;
    _donmusAkan = null;
  }

  void _dahaFazla() {
    final n = ref.read(kocYuklenenProvider);
    final m = ref.read(kocSohbetProvider);
    if (!m.isLoading && (m.value?.length ?? 0) >= n) ref.read(kocYuklenenProvider.notifier).dahaFazla();
  }

  void _enAlta() {
    setState(_coz);
    if (_scroll.hasClients) unawaited(_scroll.positions.last.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
  }

  /// Aranan mesajı yükler, ekrana getirir ve kısa süre öne çıkarır.
  Future<void> _hedefeGit(KocMesaj m) async {
    ref.read(kocHedefMesajProvider.notifier).sec(null);
    final sira = await ref.read(kocSohbetDeposuProvider).sondanSira(m.id, m.kanal);
    if (!mounted || sira == 0) return;
    ref.read(kocYuklenenProvider.notifier).enAz(sira + 10);
    setState(() {
      _coz();
      _hedefId = m.id;
      _vurgu = true;
    });
    // Liste tembel çizilir: önce mesajın yüklenmesi beklenir, sonra çizilene kadar ona doğru gidilir.
    for (var i = 0; i < 160 && mounted; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_scroll.hasClients) return;
      final c = _hedefAnahtari.currentContext;
      if (c != null && c.mounted) {
        await Scrollable.ensureVisible(c, alignment: 0.35);
        break;
      }
      final p = _scroll.positions.last;
      final yer = _sonOgeler.indexWhere((o) => o.mesaj?.id == m.id);
      final gorunen = [for (final (j, o) in _sonOgeler.indexed) if (_cizili.contains(o.mesaj?.id)) j];
      if (yer < 0 || gorunen.isEmpty) continue;
      final uzak = yer > gorunen.last ? yer - gorunen.last : yer - gorunen.first;
      // Uzaklık, görünen mesajların ortalama boyuna göre tahmin edilir; birkaç adımda varılır.
      final ekran = (uzak.abs() / (gorunen.last - gorunen.first + 1)).clamp(0.6, 15.0);
      p.jumpTo((p.pixels + p.viewportDimension * ekran * uzak.sign).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
    if (!mounted) return;
    _vurguBitir?.cancel();
    _vurguBitir = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) {
        setState(() {
          _vurgu = false;
          _hedefId = null;
        });
      }
    });
  }

  Future<void> _islemGeriAl(KocMesaj m) async {
    final r = await ref.read(ledgerServiceProvider).undoSession(kocIslemOturumu(m.id));
    if (!mounted) return;
    final done = r[UndoResult.done] ?? 0;
    final conflict = r[UndoResult.conflict] ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text([
        if (done > 0) '$done değişiklik geri alındı',
        if (conflict > 0) '$conflict tanesini sen sonradan değiştirdiğin için atladım',
        if (done == 0 && conflict == 0) 'Geri alınacak bir şey kalmadı',
      ].join('; ')),
      action: conflict > 0 ? SnackBarAction(label: 'Gör', onPressed: () => context.push(AppRoutes.claudeChanges)) : null,
    ));
  }

  Future<void> _paylas(String metin) async {
    try {
      await SharePlus.instance.share(ShareParams(text: metin));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paylaşılamadı.')));
    }
  }

  Future<void> _sohbetiPaylas(String kanal, String ad) async {
    final l = await ref.read(kocSohbetDeposuProvider).hepsi(kanal: kanal);
    final metin = [
      ad,
      for (final m in l)
        if (m.kaynak != kocIslemKaynagi) '[${tarihSaatMetni(m.zaman.toLocal())}] ${m.rol == 'ogrenci' ? 'Ben' : 'Koç'}: ${mdDuz(onerisizMetin(m.metin))}',
    ].join('\n\n');
    await _paylas(metin);
  }

  Future<void> _uzunBas(KocMesaj m, {required bool gizli, required bool duzenlenir}) async {
    final metin = onerisizMetin(m.metin);
    final secim = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${gunEtiketi(m.zaman.toLocal(), ref.read(clockProvider)())}, ${saatEtiketi(m.zaman.toLocal())}', style: Theme.of(c).textTheme.bodySmall),
            for (final (anahtar, simge, ad) in [
              if (metin.isNotEmpty) ('kopyala', Icons.copy_rounded, 'Kopyala'),
              if (metin.isNotEmpty) ('sec', Icons.text_fields_rounded, 'Metin seç'),
              if (duzenlenir) ('duzenle', Icons.edit_outlined, 'Düzenle ve yeniden sor'),
              if (metin.isNotEmpty) ('paylas', Icons.share_outlined, 'Paylaş'),
              ('gizle', gizli ? Icons.lock_open_outlined : Icons.lock_outline, gizli ? 'Gizliliği kaldır' : 'Koçtan gizle'),
              ('sil', Icons.delete_outline, 'Sil'),
            ])
              ListTile(key: Key('koc-menu-$anahtar'), leading: Icon(simge), title: Text(ad), onTap: () => Navigator.pop(c, anahtar)),
          ]),
        ),
      ),
    );
    if (!mounted || secim == null) return;
    switch (secim) {
      case 'kopyala':
        await kocKopyala(context, metin);
      case 'sec':
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: SelectableText(mdDuz(metin)))),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Kapat'))],
          ),
        );
      case 'duzenle':
        ref.read(kocDuzenlenenProvider.notifier).sec(m);
      case 'paylas':
        await _paylas(mdDuz(metin));
      case 'gizle':
        await kocGizleDegistir(ref, 'koc_sohbet', m.id);
      case 'sil':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Mesajı sil'),
            content: const Text('Bu mesaj sohbetten silinir (diğer cihazlara da yansır).'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
              FilledButton(key: const Key('koc-sil-onay'), onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
            ],
          ),
        );
        if (ok == true) await ref.read(kocSohbetDeposuProvider).sil(m.id);
    }
  }

  Future<void> _menu(String secim, KocKanal? kanal, String ad) async {
    switch (secim) {
      case 'degisiklikler':
        await context.push(AppRoutes.claudeChanges);
      case 'hakkimda':
        await context.push(AppRoutes.kocHakkimda);
      case 'bildikleri':
        await context.push(AppRoutes.kocBilgi);
      case 'dosyalar':
        await context.push(AppRoutes.kocDosyalar);
      case 'ayarlar':
        await context.push(AppRoutes.settings);
      case 'paylas':
        await _sohbetiPaylas(ref.read(kocAktifKanalProvider), ad);
      case 'sohbet':
        if (kanal != null) await kocKanalMenusu(context, ref, kanal);
    }
  }

  /// Boş yeni sohbette "Koç / Genel" seçimi; yazılmış taslak birlikte geçer.
  void _turSec(bool genel) {
    final (eski, yeni) = genel ? (yeniKanal, yeniGenelKanal) : (yeniGenelKanal, yeniKanal);
    final taslaklar = ref.read(kocTaslaklarProvider);
    if (taslaklar.remove(eski) case final t?) taslaklar[yeni] = t;
    ref.read(kocAktifKanalProvider.notifier).sec(yeni);
  }

  /// Son çizilen liste (hedef ararken okunur).
  List<_Oge> _sonOgeler = const [];

  @override
  Widget build(BuildContext context) {
    final aktifKanal = ref.watch(kocAktifKanalProvider);
    ref
      ..listen(kocAktifKanalProvider, (_, _) => setState(_coz))
      ..listen<KocMesaj?>(kocHedefMesajProvider, (_, m) {
        if (m != null) unawaited(_hedefeGit(m));
      })
      // Koç soruları ekrana getirdi: sorular üstte, sohbet altta açılır.
      ..listen(kocKesifIstegiProvider, (_, _) {
        if (GoRouter.of(context).state.uri.path == AppRoutes.koc) {
          unawaited(context.push(AppRoutes.kocKesif));
        } else {
          ref.read(kocKesifProvider.notifier).kapat();
        }
      });
    final tumMesajlar = ref.watch(kocSohbetProvider);
    final gizli = ref.watch(kocGizliProvider).value;
    // Akan metin BURADA dinlenmez: her harfte bütün sohbet yeniden çizilirdi (KocAkanYanit dinler).
    final d = ref.watch(kocSohbetDenetleyiciProvider.select((d) => (
          gonderiyor: d.gonderiyor,
          kanal: d.kanal,
          adim: d.adim,
          akiyor: d.akan.isNotEmpty,
          hata: d.hata,
          yenidenDenenir: d.yenidenDenenir,
          oneriler: d.oneriler,
          hazirOturum: d.hazirOturum,
          hazirKanal: d.hazirKanal,
          gizlenen: d.gizlenen,
        )));
    final burada = d.kanal == aktifKanal;
    final kanallar = ref.watch(kocKanallarProvider).value ?? const <KocKanal>[];
    final kanal = kanallar.where((k) => k.id == aktifKanal).firstOrNull;
    final projeId = kanal?.projeId ?? yeniKanalProjesi(aktifKanal);
    final proje = projeId == null ? null : ref.watch(kocProjelerProvider).value?.where((p) => p.id == projeId).firstOrNull;
    final yeni = yeniKanalMi(aktifKanal);
    final genel = projeId == genelProje;
    final ad = aktifKanal == anaKanal ? 'Ana kanal' : (kanal?.baslik ?? (yeni ? 'Yeni sohbet' : 'Sohbet'));

    var mesajlar = [for (final m in tumMesajlar.value ?? const <KocMesaj>[]) if (!d.gizlenen.contains(m.id)) m];
    if (_yukarida && _donmusSon != null) {
      final son = mesajlar.indexWhere((m) => m.id == _donmusSon);
      if (son >= 0) mesajlar = mesajlar.sublist(0, son + 1);
    }
    _sonOgeler = _ogeler(mesajlar, calisiyor: d.gonderiyor && burada, adim: d.adim, akiyor: d.akiyor);
    final bos = _sonOgeler.isEmpty && (yeni || tumMesajlar.hasValue);

    return Scaffold(
      key: _iskelet,
      drawer: const KocSohbetListesi(),
      drawerEdgeDragWidth: 48,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('koc-logo-ayarlar'),
          tooltip: 'Ayarlar',
          icon: const KocumCizgiLogo(boyut: 32),
          onPressed: () => context.push(AppRoutes.settings),
        ),
        titleSpacing: 0,
        title: InkWell(
          key: const Key('koc-kanal-sec'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => _iskelet.currentState?.openDrawer(),
          child: Semantics(
            button: true,
            hint: 'Sohbet listesini açar',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(ad, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 18)),
                    if (genel) Text('Genel sohbet', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (proje != null)
                      Text(proje.ad, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: kocProjeRengi(proje.renk, Theme.of(context).brightness))),
                  ]),
                ),
                const Icon(Icons.expand_more_rounded),
              ]),
            ),
          ),
        ),
        actions: [
          if (!yeni)
            IconButton(
              key: const Key('koc-yeni-sohbet'),
              tooltip: 'Yeni sohbet',
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: () => ref.read(kocAktifKanalProvider.notifier).sec(genel ? yeniGenelKanal : projeId == null || proje == null || proje.arsiv ? yeniKanal : projedeYeniKanal(projeId)),
            ),
          PopupMenuButton<String>(
            key: const Key('koc-menu'),
            tooltip: 'Diğer',
            onSelected: (s) => _menu(s, kanal, ad),
            itemBuilder: (_) => [
              if (kanal != null) const PopupMenuItem(value: 'sohbet', child: Text('Sohbeti düzenle')),
              if (mesajlar.isNotEmpty) const PopupMenuItem(value: 'paylas', child: Text('Sohbeti paylaş')),
              const PopupMenuItem(key: Key('koc-degisiklikler'), value: 'degisiklikler', child: Text('Koçun değişiklikleri')),
              const PopupMenuItem(key: Key('koc-hakkimda'), value: 'hakkimda', child: Text('Hakkımda')),
              const PopupMenuItem(key: Key('koc-dosyalar'), value: 'dosyalar', child: Text('Koçun dosyaları')),
              const PopupMenuItem(key: Key('koc-bildikleri'), value: 'bildikleri', child: Text('Koçun bildikleri')),
              const PopupMenuItem(key: Key('koc-ayarlar'), value: 'ayarlar', child: Text('Koç ayarları')),
            ],
          ),
        ],
      ),
      body: Column(children: [
        const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 0), child: AlarmOnayCubugu()),
        const _UstKartlar(),
        const AnlasmaSeridi(),
        const KocSoruSeridi(),
        Expanded(
          child: bos
              ? _BosSohbet(
                  ana: aktifKanal == anaKanal,
                  genel: genel,
                  sec: (s) => _yazma.currentState?.yaz(s),
                  turSec: yeni && (genel || projeId == null) ? _turSec : null,
                )
              : Stack(children: [
                  ListView.builder(
                    key: ValueKey('koc-liste-$aktifKanal'),
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: _sonOgeler.length,
                    itemBuilder: (c, i) => _satir(_sonOgeler[i], mesajlar, gizli, gonderiyor: d.gonderiyor, genel: genel),
                  ),
                  if (_yukarida)
                    Positioned(
                      right: 12,
                      bottom: 8,
                      child: FloatingActionButton.small(
                        key: const Key('koc-en-alta'),
                        heroTag: null,
                        tooltip: 'En alta in',
                        onPressed: _enAlta,
                        child: const Icon(Icons.arrow_downward_rounded),
                      ),
                    ),
                ]),
        ),
        for (final o in d.oneriler) _OneriKarti(o),
        for (final o in ref.watch(kocWebOnayProvider).value ?? const <WebOnayi>[]) if (o.kanal == aktifKanal) _WebOnayKarti(o),
        if (d.hazirOturum != null && d.hazirKanal == aktifKanal) _HazirOturumKarti(d.hazirOturum!),
        if (d.hata != null && burada)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Expanded(child: Text(d.hata!, key: const Key('koc-hata'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
              if (d.yenidenDenenir && !d.gonderiyor)
                TextButton.icon(
                  key: const Key('koc-yeniden-dene'),
                  onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).yenidenDene(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Yeniden dene'),
                ),
            ]),
          ),
        const KocSinirSeridi(),
        KocYazmaAlani(key: _yazma, gonderildi: _enAlta),
      ]),
    );
  }

  /// Listenin öğeleri, en alttan (yeni) yukarı (eski).
  List<_Oge> _ogeler(List<KocMesaj> mesajlar, {required bool calisiyor, required String? adim, required bool akiyor}) {
    final simdi = ref.read(clockProvider)();
    final out = <_Oge>[];
    if (_yukarida) {
      if (_donmusAkan != null) out.add(_Oge.akan(_donmusAkan));
    } else if (calisiyor) {
      if (adim != null) out.add(_Oge.adim(adim));
      if (akiyor) out.add(const _Oge.akan(null));
    }
    // Düğmeler son sözün altındadır; ardından gelen "yaptıklarım" kartı onu değiştirmez.
    final sonSoz = calisiyor ? -1 : mesajlar.lastIndexWhere((m) => m.kaynak != kocIslemKaynagi);
    for (var i = mesajlar.length - 1; i >= 0; i--) {
      final m = mesajlar[i];
      out.add(_Oge.mesaj(m, sonuncu: i == sonSoz));
      final gun = m.zaman.toLocal();
      if (i == 0 || gunFarki(mesajlar[i - 1].zaman.toLocal(), gun) != 0) out.add(_Oge.gun(gunEtiketi(gun, simdi)));
    }
    return out;
  }

  Widget _satir(_Oge o, List<KocMesaj> mesajlar, GizliKume? gizliler, {required bool gonderiyor, required bool genel}) {
    switch (o.tur) {
      case _OgeTuru.gun:
        return KocGunAyirici(o.metin!);
      case _OgeTuru.adim:
        return KocAdimSatiri(key: const Key('koc-adim'), metin: o.metin!);
      case _OgeTuru.akan:
        return KocAkanYanit(donmus: o.metin);
      case _OgeTuru.mesaj:
        break;
    }
    final m = o.mesaj!;
    if (m.kaynak == kocIslemKaynagi) {
      final isler = m.metin.split('\n');
      final okunan = isler.where((s) => s.startsWith('• $saglikIslemOneki') || s.startsWith('• $saglikSozOneki')).length;
      return KocIslemKarti(
        key: Key('koc-islem-${m.id}'),
        metin: m.metin,
        onGeriAl: okunan == isler.length ? null : () => _islemGeriAl(m),
        onDuzelt: okunan == 0 ? null : () => context.push(AppRoutes.saglik),
      );
    }
    final gizli = gizliler?.gizliMi('koc_sohbet', m.id) ?? false;
    final yenidenOlur = !gonderiyor && KocSohbetDenetleyici.sonTurYenidenOlur(mesajlar);
    final sonOgrenci = yenidenOlur ? mesajlar.lastWhere((x) => x.rol == 'ogrenci') : null;
    final hedef = m.id == _hedefId;
    final denetleyici = ref.read(kocSohbetDenetleyiciProvider.notifier);
    final gorunum = GestureDetector(
      key: Key('koc-mesaj-${m.id}'),
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _uzunBas(m, gizli: gizli, duzenlenir: sonOgrenci?.id == m.id && !gizli),
      child: KocMesajGorunumu(mesaj: m, gizli: gizli, vurgulu: hedef && _vurgu),
    );
    final sonOgrenciGizli = sonOgrenci != null && (gizliler?.gizliMi('koc_sohbet', sonOgrenci.id) ?? false);
    return Column(key: hedef ? _hedefAnahtari : null, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Cizili(key: ValueKey(m.id), id: m.id, kayit: _cizili, child: gorunum),
      if (o.sonuncu)
        m.rol == 'ogrenci'
            // Cevapsız kalan son mesaj (durduruldu, bağlantı yoktu): yeniden sorulabilir.
            ? (yenidenOlur && !gizli
                ? Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: const Key('koc-yeniden-sor'),
                      onPressed: denetleyici.yenidenYaz,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Yeniden sor'),
                    ),
                  )
                : const SizedBox.shrink())
            : KocCevapDugmeleri(
                metin: mdDuz(onerisizMetin(m.metin)),
                paylas: () => _paylas(mdDuz(onerisizMetin(m.metin))),
                yenidenYaz: m.rol == 'koc' && yenidenOlur && !sonOgrenciGizli ? denetleyici.yenidenYaz : null,
                ikinciGorus: !genel && m.rol == 'koc' && !gonderiyor && mesajlar.any((x) => x.rol == 'ogrenci') ? denetleyici.ikinciGorus : null,
              ),
    ]);
  }
}

/// Ağaçta olduğu sürece kimliğini [kayit]ta tutar.
class _Cizili extends StatefulWidget {
  const _Cizili({super.key, required this.id, required this.kayit, required this.child});
  final String id;
  final Set<String> kayit;
  final Widget child;
  @override
  State<_Cizili> createState() => _CiziliState();
}

class _CiziliState extends State<_Cizili> {
  @override
  void initState() {
    super.initState();
    widget.kayit.add(widget.id);
  }

  @override
  void dispose() {
    widget.kayit.remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

enum _OgeTuru { mesaj, gun, adim, akan }

/// Listenin bir satırı.
class _Oge {
  const _Oge.mesaj(this.mesaj, {this.sonuncu = false})
      : tur = _OgeTuru.mesaj,
        metin = null;
  const _Oge.gun(this.metin)
      : tur = _OgeTuru.gun,
        mesaj = null,
        sonuncu = false;
  const _Oge.adim(this.metin)
      : tur = _OgeTuru.adim,
        mesaj = null,
        sonuncu = false;
  const _Oge.akan(this.metin)
      : tur = _OgeTuru.akan,
        mesaj = null,
        sonuncu = false;
  final _OgeTuru tur;
  final KocMesaj? mesaj;
  final String? metin;

  /// En yeni söz: altında düğmeler görünür.
  final bool sonuncu;
}

class _BosSohbet extends StatelessWidget {
  const _BosSohbet({required this.ana, required this.genel, required this.sec, this.turSec});
  final bool ana;
  final bool genel;

  /// Yeni sohbette koç mu genel mi (null: seçim gösterilmez).
  final void Function(bool genel)? turSec;
  final void Function(String) sec;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        key: const Key('koc-bos'),
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (turSec case final f?) ...[
            SegmentedButton<bool>(
              key: const Key('koc-tur-sec'),
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: false, label: Text('Koç')), ButtonSegment(value: true, label: Text('Genel'))],
              selected: {genel},
              onSelectionChanged: (s) => f(s.first),
            ),
            const SizedBox(height: 24),
          ],
          genel ? Icon(kocGenelSimge, size: 56, color: theme.colorScheme.primary) : const KocLogo(boyut: 56),
          const SizedBox(height: 16),
          Text(genel ? 'Ne sormak istersin?' : 'Ne üzerinde çalışalım?', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(
            genel ? 'Ders dışı her şeyi sorabilirsin. Kendinle ilgili kalıcı bir şey söylersen "Koçun bildikleri"ne not edilir.' : ana ? 'Burası ana kanal: koç sana buradan yazar.' : 'Yeni konuşma; koç seni öbür sohbetlerden tanıyor.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final (i, (simge, ad, metin)) in (genel ? const <(IconData, String, String)>[] : _oneriler).indexed)
              ActionChip(key: Key('koc-oneri-cip-$i'), avatar: Icon(simge, size: 18), label: Text(ad), onPressed: () => sec(metin)),
          ]),
        ]),
      ),
    );
  }
}

/// Günlük harcama sınırına yaklaşınca ve dolunca görünen satır.
class KocSinirSeridi extends ConsumerWidget {
  const KocSinirSeridi({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sent = (ref.watch(kocAyarlarProvider).value ?? const KocAyarlari()).gunlukSent;
    final k = ref.watch(kocKullanimProvider).value;
    final oran = k == null || k.gun != gunAnahtari(ref.watch(clockProvider)()) ? null : sinirOrani(k, sent);
    if (oran == null || oran < sinirUyariOrani) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final sinir = dolarMetni(sent * 10000);
    return Padding(
      key: const Key('koc-sinir-seridi'),
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(children: [
        Expanded(
          child: Text(
            oran >= 1 ? 'Bugünkü sınır doldu ($sinir). Yarın yeniden açılır.' : 'Bugünkü sınırın %${(oran * 100).floor()} kadarı doldu (${dolarMetni(k!.mikro)} / $sinir).',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: oran >= 1 ? cs.error : cs.onSurfaceVariant),
          ),
        ),
        TextButton(onPressed: () => context.push(AppRoutes.settings), child: const Text('Değiştir')),
      ]),
    );
  }
}

/// İlk kullanım bilgisi ve anahtar uyarısı.
class _UstKartlar extends ConsumerWidget {
  const _UstKartlar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final anahtar = ref.watch(claudeKeyMaskProvider);
    final bilgi = ref.watch(kocBilgiGorulduProvider).value;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (bilgi == false)
        Card(
          key: const Key('koc-bilgi'),
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Icon(Icons.info_outline),
              const SizedBox(width: 8),
              const Expanded(child: Text(kocIlkBilgi)),
              TextButton(
                key: const Key('koc-bilgi-tamam'),
                onPressed: () async {
                  await ref.read(kocAyarDeposuProvider).bilgiGorulduYaz();
                  ref.invalidate(kocBilgiGorulduProvider);
                },
                child: const Text('Anladım'),
              ),
            ]),
          ),
        ),
      if (anahtar.hasValue && anahtar.value == null)
        Card(
          key: const Key('koc-anahtar-yok'),
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            leading: const Icon(Icons.key_outlined),
            title: const Text('Önce Claude API anahtarını gir'),
            subtitle: const Text('Ayarlar > Claude API'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.settings),
          ),
        ),
    ]);
  }
}

class _OneriKarti extends ConsumerWidget {
  const _OneriKarti(this.o);
  final HakkimdaOneri o;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        key: Key('koc-oneri-${o.metin}'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            Expanded(child: Text('Hakkımda\'ya eklensin mi?\n${o.metin}', style: Theme.of(context).textTheme.bodyMedium)),
            TextButton(key: const Key('koc-oneri-gec'), onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).oneriGec(o), child: const Text('Geç')),
            FilledButton(key: const Key('koc-oneri-ekle'), onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).oneriKabul(o), child: const Text('Ekle')),
          ]),
        ),
      );
}

/// Web'e bakılan cevaptan sonra koçun eklemek istedikleri: öğrenci onaylamadan yazılmaz.
class _WebOnayKarti extends ConsumerWidget {
  const _WebOnayKarti(this.o);
  final WebOnayi o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    void cevapla(bool evet) => ref.read(kocSohbetDenetleyiciProvider.notifier).webOnayCevapla(o, evet);
    return Card(
      key: Key('koc-web-onay-${o.id}'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Koç web\'e baktı. Bunları kaydetsin mi?', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 140),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final k in o.kayitlar) Text('• ${kayitEtiketi(k)}')]),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(key: const Key('koc-web-hayir'), onPressed: () => cevapla(false), child: const Text('Hayır')),
            FilledButton(key: const Key('koc-web-evet'), onPressed: () => cevapla(true), child: const Text('Evet')),
          ]),
        ]),
      ),
    );
  }
}

class _HazirOturumKarti extends ConsumerWidget {
  const _HazirOturumKarti(this.hazir);
  final HazirOturum hazir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final denetleyici = ref.read(kocSohbetDenetleyiciProvider.notifier);
    return Card(
      key: const Key('koc-hazir-oturum'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hazırladığım oturum', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          for (final b in hazir.bolumler) Text('• ${b.label}', maxLines: 1, overflow: TextOverflow.ellipsis),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: denetleyici.hazirOturumuKapat, child: const Text('Vazgeç')),
            TextButton(
              key: const Key('koc-hazir-duzenle'),
              onPressed: () {
                denetleyici.hazirOturumuKapat();
                context.push(AppRoutes.newSession, extra: hazir.bolumler);
              },
              child: const Text('Düzenle'),
            ),
            FilledButton.icon(
              key: const Key('koc-hazir-basla'),
              onPressed: () async {
                if (await oturumuBaslat(context, ref, hazir.bolumler)) denetleyici.hazirOturumuKapat();
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('BAŞLA'),
            ),
          ]),
        ]),
      ),
    );
  }
}
