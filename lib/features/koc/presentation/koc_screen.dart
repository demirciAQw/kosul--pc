import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../app/widgets/home_logo_button.dart';
import '../../claude_api/claude_providers.dart';
import '../domain/koc_hakkimda_oneri.dart';
import '../domain/koc_istek.dart';
import '../koc_providers.dart';
import 'koc_gizle.dart';

const kocIlkBilgi = 'Mesajların ve özet Anthropic\'e gider; gizli kayıtlar gitmez; daha önce gönderilen mesaj gizlenince geri alınmaz.';

/// Koç sekmesi: sohbet, akan yanıt, Hakkımda önerileri, ikinci görüş.
class KocScreen extends ConsumerStatefulWidget {
  /// [bildirimId]: koç bildirimine dokunulunca (`?bildirim=<id>`) metin sohbete koç mesajı olarak
  /// tek kez düşer; LLM isteği gitmez (yalnız Ahmet yazınca gider).
  const KocScreen({super.key, this.bildirimId});
  final String? bildirimId;

  @override
  ConsumerState<KocScreen> createState() => _KocScreenState();
}

class _KocScreenState extends ConsumerState<KocScreen> {
  final _field = TextEditingController();
  final _scroll = ScrollController();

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
    if (t.isEmpty) return;
    _field.clear();
    await ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t);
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
    final durum = ref.watch(kocSohbetDenetleyiciProvider);
    final anahtar = ref.watch(claudeKeyMaskProvider);
    final bilgi = ref.watch(kocBilgiGorulduProvider).value;
    final anahtarYok = anahtar.hasValue && anahtar.value == null;

    final ogeler = <Widget>[
      if (durum.akan.isNotEmpty) _Balon(key: const Key('koc-akan'), metin: onerisizMetin(durum.akan), ahmet: false, akan: true),
      for (final m in mesajlar.reversed)
        GestureDetector(
          key: Key('koc-mesaj-${m.id}'),
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _uzunBas(m, gizli?.gizliMi('koc_sohbet', m.id) ?? false),
          child: _Balon(
            metin: onerisizMetin(m.metin),
            ahmet: m.rol == 'ahmet',
            ikinci: m.rol == 'ikinci_gorus',
            yerel: m.kaynak == 'yerel',
            gizli: gizli?.gizliMi('koc_sohbet', m.id) ?? false,
            kilitKey: Key('koc-kilit-${m.id}'),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        leading: const HomeLogoButton(),
        leadingWidth: HomeLogoButton.width,
        title: const Text('Koç'),
        actions: [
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
        if (durum.hata != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(durum.hata!, key: const Key('koc-hata'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Column(children: [
              Row(children: [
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

class _Balon extends StatelessWidget {
  const _Balon({super.key, required this.metin, required this.ahmet, this.ikinci = false, this.yerel = false, this.gizli = false, this.akan = false, this.kilitKey});
  final String metin;
  final bool ahmet;
  final bool ikinci;
  final bool yerel;
  final bool gizli;
  final bool akan;
  final Key? kilitKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final renk = ahmet ? cs.primaryContainer : (ikinci ? cs.tertiaryContainer : cs.surfaceContainerHighest);
    return Align(
      alignment: ahmet ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ikinci) Text('İkinci görüş', style: Theme.of(context).textTheme.labelSmall),
          if (yerel) Text('yerel', style: Theme.of(context).textTheme.labelSmall),
          Text(metin + (akan ? ' ▍' : '')),
          if (gizli) Padding(padding: const EdgeInsets.only(top: 4), child: Icon(Icons.lock, key: kilitKey, size: 14)),
        ]),
      ),
    );
  }
}
