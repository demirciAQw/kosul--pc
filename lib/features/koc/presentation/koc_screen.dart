import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/ledger/ledger_service.dart';
import '../../claude_api/claude_providers.dart';
import '../../study_session/presentation/screens/session_setup_screen.dart';
import '../data/koc_kanal_deposu.dart';
import 'koc_logo.dart';
import '../data/koc_dosya_deposu.dart' show kocGorselEnBuyukBayt;
import '../domain/coach_model.dart' show sohbetEkTuru;
import '../domain/koc_dosya.dart';
import '../domain/koc_hakkimda_oneri.dart';
import '../domain/koc_istek.dart';
import '../koc_providers.dart';
import 'koc_gizle.dart';

const kocIlkBilgi = 'Mesajların ve özet Anthropic\'e gider; gizli kayıtlar gitmez; daha önce gönderilen mesaj gizlenince geri alınmaz.';

/// Koç sekmesi: sohbet, akan yanıt, Hakkımda önerileri, ikinci görüş.
class KocScreen extends ConsumerStatefulWidget {
  /// [bildirimId]: koç bildirimine dokunulunca (`?bildirim=<id>`) metin sohbete koç mesajı olarak
  /// tek kez düşer; LLM isteği gitmez (yalnız öğrenci yazınca gider).
  const KocScreen({super.key, this.bildirimId});
  final String? bildirimId;

  @override
  ConsumerState<KocScreen> createState() => _KocScreenState();
}

class _KocScreenState extends ConsumerState<KocScreen> {
  final _field = TextEditingController();
  final _scroll = ScrollController();

  /// Gönderilmeyi bekleyen ekler (medya köküne göre göreli yollar, `koc/…`).
  final _ekler = <String>[];
  bool _ekYukleniyor = false;

  @override
  void initState() {
    super.initState();
    _bildirimiIsle(widget.bildirimId);
  }

  @override
  void didUpdateWidget(KocScreen old) {
    super.didUpdateWidget(old);
    if (old.bildirimId != widget.bildirimId) _bildirimiIsle(widget.bildirimId);
  }

  void _bildirimiIsle(String? id) {
    if (id == null || id.isEmpty) return;
    Future.microtask(() async {
      try {
        await ref.read(kocBildirimServisiProvider).dokunuldu(id);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final t = _field.text.trim();
    if (t.isEmpty && _ekler.isEmpty) return;
    final ekler = [..._ekler];
    _field.clear();
    setState(_ekler.clear);
    await ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t, ekler: ekler);
  }

  /// Kamera ya da galeriden fotoğraf: kalıcı depoya (`koc/`) alınır, gönderilince mesaja bağlanır.
  /// 1800 px ve %82 JPEG: soru ve defter yazısı okunur kalır, Claude'un görsel sınırının çok altında.
  Future<void> _ekSec() async {
    final secim = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('koc-ek-kamera'),
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Fotoğraf çek'),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
          ListTile(
            key: const Key('koc-ek-galeri'),
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Galeriden seç'),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
          ListTile(
            key: const Key('koc-ek-dosya'),
            leading: const Icon(Icons.attach_file_rounded),
            title: const Text('Dosya seç'),
            subtitle: const Text('Her tür saklanır; PDF, metin ve fotoğrafı koç okur'),
            onTap: () => Navigator.pop(c, _dosyaKaynagi),
          ),
        ]),
      ),
    );
    if (secim == null || !mounted) return;
    if (secim == _dosyaKaynagi) return _dosyaSec();
    if (secim is! ImageSource) return;
    final kaynak = secim;
    final messenger = ScaffoldMessenger.of(context);
    final medya = ref.read(mediaStorageProvider);
    setState(() => _ekYukleniyor = true);
    try {
      final secilen = await ImagePicker().pickImage(source: kaynak, maxWidth: kocFotoKenar, maxHeight: kocFotoKenar, imageQuality: 80, requestFullMetadata: false);
      if (secilen == null) return;
      final yol = await medya.importFile(secilen.path, bucket: 'koc');
      await medya.discardTemp(secilen.path);
      if (mounted) setState(() => _ekler.add(yol));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Fotoğraf eklenemedi.')));
    } finally {
      if (mounted) setState(() => _ekYukleniyor = false);
    }
  }

  /// Alt sayfada "Dosya seç" işareti (ImageSource dışında bir değer).
  static const _dosyaKaynagi = 'dosya';

  /// Her türden dosya: kalıcı depoya (`koc/`) kopyalanır, adı ve türü `koc_dosyalar`a yazılır.
  /// Büyük fotoğraf küçültülür (koç okuyabilsin); öbürleri olduğu gibi saklanır.
  Future<void> _dosyaSec() async {
    final messenger = ScaffoldMessenger.of(context);
    final medya = ref.read(mediaStorageProvider);
    final depo = ref.read(kocDosyaDeposuProvider);
    setState(() => _ekYukleniyor = true);
    try {
      final secim = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (secim == null) return;
      final buyuk = <String>[];
      for (final f in secim.files) {
        final yolu = f.path;
        if (yolu == null) continue;
        if (f.size > kocDosyaEnBuyukBayt) {
          buyuk.add(f.name);
          continue;
        }
        var kaynakYol = yolu;
        String? gecici;
        if (dosyaTuru(f.name) == KocDosyaTuru.gorsel && !f.name.toLowerCase().endsWith('.gif') && f.size > kocGorselEnBuyukBayt) {
          final hedef = '${Directory.systemTemp.path}/koc_kucuk_${DateTime.now().microsecondsSinceEpoch}.jpg';
          final kucuk = await FlutterImageCompress.compressAndGetFile(yolu, hedef,
              quality: 82, minWidth: kocFotoKenar.round(), minHeight: kocFotoKenar.round(), format: CompressFormat.jpeg);
          if (kucuk != null) kaynakYol = gecici = kucuk.path;
        }
        final yol = await medya.importFile(kaynakYol, bucket: 'koc');
        final ad = gecici == null ? f.name : '${f.name.replaceAll(RegExp(r'\.[^.]*$'), '')}.jpg';
        await depo.ekle(yol: yol, ad: ad, boyut: await medya.resolve(yol).length());
        if (gecici != null) {
          try {
            await File(gecici).delete();
          } catch (_) {}
        }
        await medya.discardTemp(yolu);
        if (mounted) setState(() => _ekler.add(yol));
      }
      if (buyuk.isNotEmpty) {
        messenger.showSnackBar(SnackBar(content: Text('${buyuk.join(', ')}: ${boyutMetni(kocDosyaEnBuyukBayt)} sınırını aşıyor, eklenmedi.')));
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Dosya eklenemedi.')));
    } finally {
      if (mounted) setState(() => _ekYukleniyor = false);
    }
  }

  Future<void> _ekCikar(String yol) async {
    setState(() => _ekler.remove(yol));
    // Henüz hiçbir mesaja bağlı değil: silmek güvenli.
    try {
      await ref.read(mediaStorageProvider).delete(yol);
    } catch (_) {}
  }

  Future<void> _kanalSec() async {
    final kanallar = ref.read(kocKanallarProvider).value ?? const <KocKanal>[];
    final aktif = ref.read(kocAktifKanalProvider);
    final secim = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            ListTile(
              key: const Key('koc-kanal-ana'),
              leading: const Icon(Icons.push_pin_rounded),
              title: const Text('Ana kanal'),
              subtitle: const Text('Koçun sana sorduğu ve yazdığı yer'),
              selected: aktif == anaKanal,
              onTap: () => Navigator.pop(c, anaKanal),
            ),
            const Divider(height: 1),
            for (final k in kanallar)
              ListTile(
                key: Key('koc-kanal-${k.id}'),
                leading: const Icon(Icons.chat_bubble_outline_rounded),
                title: Text(k.baslik, maxLines: 1, overflow: TextOverflow.ellipsis),
                selected: aktif == k.id,
                onTap: () => Navigator.pop(c, k.id),
                trailing: IconButton(
                  tooltip: 'Arşivle',
                  icon: const Icon(Icons.archive_outlined),
                  onPressed: () => Navigator.pop(c, 'arsiv:${k.id}'),
                ),
              ),
            ListTile(
              key: const Key('koc-kanal-yeni'),
              leading: const Icon(Icons.add_comment_outlined),
              title: const Text('Yeni sohbet'),
              subtitle: const Text('Aynı veriyi bilir, ayrı konuşma'),
              onTap: () => Navigator.pop(c, '+'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || secim == null) return;
    if (secim == '+') {
      final id = await ref.read(kocKanalDeposuProvider).ekle('Yeni sohbet');
      ref.read(kocAktifKanalProvider.notifier).sec(id);
    } else if (secim.startsWith('arsiv:')) {
      final id = secim.substring(6);
      await ref.read(kocKanalDeposuProvider).arsivle(id);
      if (ref.read(kocAktifKanalProvider) == id) ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    } else {
      ref.read(kocAktifKanalProvider.notifier).sec(secim);
    }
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

  Future<void> _uzunBas(KocMesaj m, bool gizli) async {
    final secim = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('koc-menu-gizle'),
            leading: Icon(gizli ? Icons.lock_open_outlined : Icons.lock_outline),
            title: Text(gizli ? 'Gizliliği kaldır' : 'Koçtan gizle'),
            onTap: () => Navigator.pop(c, 'gizle'),
          ),
          ListTile(
            key: const Key('koc-menu-sil'),
            leading: const Icon(Icons.delete_outline),
            title: const Text('Sil'),
            onTap: () => Navigator.pop(c, 'sil'),
          ),
        ]),
      ),
    );
    if (!mounted || secim == null) return;
    if (secim == 'gizle') {
      await kocGizleDegistir(ref, 'koc_sohbet', m.id);
    } else {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mesajlar = ref.watch(kocSohbetProvider).value ?? const <KocMesaj>[];
    final gizli = ref.watch(kocGizliProvider).value;
    // Akan metin BURADA dinlenmez: her harfte bütün sohbet yeniden çizilirdi (_AkanYanit dinler).
    final durum = ref.watch(kocSohbetDenetleyiciProvider.select((d) => (
          gonderiyor: d.gonderiyor,
          adim: d.adim,
          akiyor: d.akan.isNotEmpty,
          hata: d.hata,
          yenidenDenenir: d.yenidenDenenir,
          oneriler: d.oneriler,
          hazirOturum: d.hazirOturum,
          hazirKanal: d.hazirKanal,
        )));
    final anahtar = ref.watch(claudeKeyMaskProvider);
    final bilgi = ref.watch(kocBilgiGorulduProvider).value;
    final anahtarYok = anahtar.hasValue && anahtar.value == null;
    final aktifKanal = ref.watch(kocAktifKanalProvider);
    final kanallar = ref.watch(kocKanallarProvider).value ?? const <KocKanal>[];
    final kanalAdi = aktifKanal == anaKanal ? 'Ana kanal' : (kanallar.where((k) => k.id == aktifKanal).firstOrNull?.baslik ?? 'Sohbet');
    final hazir = durum.hazirKanal == aktifKanal ? durum.hazirOturum : null;

    final ogeler = <Widget>[
      if (durum.gonderiyor && durum.adim != null) _AdimSatiri(key: const Key('koc-adim'), metin: durum.adim!),
      if (durum.akiyor) const _AkanYanit(),
      for (final m in mesajlar.reversed)
        if (m.kaynak == kocIslemKaynagi)
          _IslemKarti(key: Key('koc-islem-${m.id}'), metin: m.metin, onGeriAl: () => _islemGeriAl(m))
        else
        GestureDetector(
          key: Key('koc-mesaj-${m.id}'),
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _uzunBas(m, gizli?.gizliMi('koc_sohbet', m.id) ?? false),
          child: _Balon(
            metin: onerisizMetin(m.metin),
            ekler: m.ekler,
            benden: m.rol == 'ogrenci',
            ikinci: m.rol == 'ikinci_gorus',
            yerel: m.kaynak == 'yerel',
            gizli: gizli?.gizliMi('koc_sohbet', m.id) ?? false,
            kilitKey: Key('koc-kilit-${m.id}'),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('koc-logo-ayarlar'),
          tooltip: 'Ayarlar',
          icon: const KocumCizgiLogo(boyut: 32),
          onPressed: () => context.push(AppRoutes.settings),
        ),
        title: InkWell(
          key: const Key('koc-kanal-sec'),
          borderRadius: BorderRadius.circular(8),
          onTap: _kanalSec,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(kanalAdi, overflow: TextOverflow.ellipsis)),
              const Icon(Icons.expand_more_rounded),
            ]),
          ),
        ),
        actions: [
          IconButton(
            key: const Key('koc-degisiklikler'),
            tooltip: 'Koçun değişiklikleri',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => context.push(AppRoutes.claudeChanges),
          ),
          IconButton(key: const Key('koc-hakkimda'), tooltip: 'Hakkımda', icon: const Icon(Icons.badge_outlined), onPressed: () => context.push(AppRoutes.kocHakkimda)),
          IconButton(key: const Key('koc-ayarlar'), tooltip: 'Koç ayarları', icon: const Icon(Icons.tune), onPressed: () => context.push(AppRoutes.settings)),
        ],
      ),
      body: Column(children: [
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
        if (anahtarYok)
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
        Expanded(
          child: ogeler.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Koçla konuşmaya başla. Önce veri, az yorum.', textAlign: TextAlign.center)))
              : ListView(controller: _scroll, reverse: true, padding: const EdgeInsets.all(12), children: ogeler),
        ),
        for (final o in durum.oneriler)
          Card(
            key: Key('koc-oneri-${o.metin}'),
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(children: [
                Expanded(child: Text('Hakkımda\'ya eklensin mi?\n${o.metin}', style: theme.textTheme.bodyMedium)),
                TextButton(key: const Key('koc-oneri-gec'), onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).oneriGec(o), child: const Text('Geç')),
                FilledButton(key: const Key('koc-oneri-ekle'), onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).oneriKabul(o), child: const Text('Ekle')),
              ]),
            ),
          ),
        if (hazir != null)
          Card(
            key: const Key('koc-hazir-oturum'),
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Hazırladığım oturum', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                for (final b in hazir.bolumler)
                  Text('• ${b.label}', maxLines: 1, overflow: TextOverflow.ellipsis),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(
                    onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).hazirOturumuKapat(),
                    child: const Text('Vazgeç'),
                  ),
                  TextButton(
                    key: const Key('koc-hazir-duzenle'),
                    onPressed: () {
                      ref.read(kocSohbetDenetleyiciProvider.notifier).hazirOturumuKapat();
                      context.push(AppRoutes.newSession, extra: hazir.bolumler);
                    },
                    child: const Text('Düzenle'),
                  ),
                  FilledButton.icon(
                    key: const Key('koc-hazir-basla'),
                    onPressed: () async {
                      if (await oturumuBaslat(context, ref, hazir.bolumler)) {
                        ref.read(kocSohbetDenetleyiciProvider.notifier).hazirOturumuKapat();
                      }
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('BAŞLA'),
                  ),
                ]),
              ]),
            ),
          ),
        if (durum.hata != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Expanded(child: Text(durum.hata!, key: const Key('koc-hata'), style: TextStyle(color: theme.colorScheme.error))),
              if (durum.yenidenDenenir && !durum.gonderiyor)
                TextButton.icon(
                  key: const Key('koc-yeniden-dene'),
                  onPressed: () => ref.read(kocSohbetDenetleyiciProvider.notifier).yenidenDene(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Yeniden dene'),
                ),
            ]),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Column(children: [
              if (_ekler.isNotEmpty)
                SizedBox(
                  height: 72,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final e in _ekler)
                      Padding(
                        padding: const EdgeInsets.only(right: 6, bottom: 4),
                        child: Stack(children: [
                          _EkResmi(yol: e, boyut: 68),
                          Positioned(
                            right: 0,
                            top: 0,
                            child: InkWell(
                              key: Key('koc-ek-cikar-$e'),
                              onTap: () => _ekCikar(e),
                              child: const CircleAvatar(radius: 11, child: Icon(Icons.close, size: 14)),
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
              Row(children: [
                IconButton(
                  key: const Key('koc-ek'),
                  tooltip: 'Fotoğraf ekle',
                  onPressed: durum.gonderiyor || _ekYukleniyor ? null : _ekSec,
                  icon: _ekYukleniyor ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_a_photo_outlined),
                ),
                Expanded(
                  child: TextField(
                    key: const Key('koc-input'),
                    controller: _field,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(hintText: 'Koça yaz…', border: OutlineInputBorder()),
                  ),
                ),
                IconButton.filled(
                  key: const Key('koc-gonder'),
                  tooltip: 'Gönder',
                  onPressed: durum.gonderiyor ? null : _gonder,
                  icon: durum.gonderiyor ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
                ),
              ]),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('koc-ikinci-gorus'),
                  onPressed: durum.gonderiyor ? null : () => ref.read(kocSohbetDenetleyiciProvider.notifier).ikinciGorus(),
                  icon: const Icon(Icons.balance_outlined, size: 18),
                  label: const Text('İkinci görüş iste'),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Medya deposundaki bir ek fotoğrafın küçük resmi.
class _EkResmi extends ConsumerWidget {
  const _EkResmi({required this.yol, required this.boyut});
  final String yol;
  final double boyut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dosya = ref.watch(mediaStorageProvider).resolve(yol);
    final bilgi = ref.watch(kocDosyalarProvider).value?[yol];
    if (sohbetEkTuru(yol) == null) {
      final renk = Theme.of(context).colorScheme;
      final ad = bilgi?.ad ?? yol.split('/').last;
      return Container(
        key: Key('koc-dosya-$yol'),
        width: boyut * 1.6,
        height: boyut,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: renk.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(switch (bilgi?.tur ?? dosyaTuru(yol)) {
            KocDosyaTuru.pdf => Icons.picture_as_pdf_outlined,
            KocDosyaTuru.metin => Icons.description_outlined,
            _ => Icons.insert_drive_file_outlined,
          }, size: boyut * 0.32),
          Text(ad, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
        ]),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        dosya,
        width: boyut,
        height: boyut,
        fit: BoxFit.cover,
        cacheWidth: (boyut * 3).round(),
        errorBuilder: (_, _, _) => SizedBox.square(dimension: boyut, child: const Icon(Icons.broken_image_outlined)),
      ),
    );
  }
}

/// Claude fotoğrafı uzun kenarı 1568 pikseli aşınca zaten küçültür; daha büyüğü yalnız
/// yüklemeyi yavaşlatır. Ders programındaki küçük yazı bu boyutta okunur.
const double kocFotoKenar = 1568;

/// Koç çalışırken akan metnin üstünde kısa durum satırı.
class _AdimSatiri extends StatelessWidget {
  const _AdimSatiri({super.key, required this.metin});
  final String metin;

  @override
  Widget build(BuildContext context) {
    final renk = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(children: [
        SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: renk)),
        const SizedBox(width: 8),
        Flexible(child: Text(metin, style: TextStyle(color: renk, fontStyle: FontStyle.italic))),
      ]),
    );
  }
}

/// Koçun o an yazdığı yanıt. Yalnız bu parça her yeni metinde yeniden çizilir.
class _AkanYanit extends ConsumerWidget {
  const _AkanYanit();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _Balon(key: const Key('koc-akan'), metin: onerisizMetin(ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.akan))), benden: false, akan: true);
}

class _Balon extends StatelessWidget {
  const _Balon({super.key, required this.metin, required this.benden, this.ikinci = false, this.yerel = false, this.gizli = false, this.akan = false, this.kilitKey, this.ekler = const []});
  final List<String> ekler;
  final String metin;
  final bool benden;
  final bool ikinci;
  final bool yerel;
  final bool gizli;
  final bool akan;
  final Key? kilitKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final renk = benden ? cs.primaryContainer : (ikinci ? cs.tertiaryContainer : cs.surfaceContainerHighest);
    return Align(
      alignment: benden ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ikinci) Text('İkinci görüş', style: Theme.of(context).textTheme.labelSmall),
          if (yerel) Text('yerel', style: Theme.of(context).textTheme.labelSmall),
          if (ekler.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [for (final e in ekler) _EkResmi(yol: e, boyut: ekler.length == 1 ? 180 : 96)]),
            ),
          if (metin.isNotEmpty || akan) Text(metin + (akan ? ' ▍' : '')),
          if (gizli) Padding(padding: const EdgeInsets.only(top: 4), child: Icon(Icons.lock, key: kilitKey, size: 14)),
        ]),
      ),
    );
  }
}

/// Koçun bir turda yaptıkları: kısa satırlar ve tek dokunuşla geri alma.
class _IslemKarti extends StatelessWidget {
  const _IslemKarti({super.key, required this.metin, required this.onGeriAl});
  final String metin;
  final VoidCallback onGeriAl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 6),
            child: Icon(Icons.task_alt_rounded, size: 16, color: theme.colorScheme.primary),
          ),
          Expanded(child: Text(metin, style: theme.textTheme.bodySmall)),
          TextButton(onPressed: onGeriAl, child: const Text('Geri al')),
        ]),
      ),
    );
  }
}
