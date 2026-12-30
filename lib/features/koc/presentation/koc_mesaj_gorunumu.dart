import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/koc_yerel_cevap.dart' show kocTelefonKaynagi;
import '../domain/gun_raporu.dart' show kocRaporKaynagi;
import '../domain/koc_hakkimda_oneri.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_zaman.dart';
import '../koc_providers.dart';
import 'koc_ek_secici.dart';
import 'koc_logo.dart';
import 'koc_markdown_gorunumu.dart';

/// Günler arasındaki ayırıcı: "Bugün", "Dün", "22 Aralık Salı".
class KocGunAyirici extends StatelessWidget {
  const KocGunAyirici(this.metin, {super.key});
  final String metin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(20)),
        child: Text(metin, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
      ),
    );
  }
}

/// Koç çalışırken kısa durum satırı.
class KocAdimSatiri extends StatelessWidget {
  const KocAdimSatiri({super.key, required this.metin});
  final String metin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        const _NabizLogo(),
        const SizedBox(width: 10),
        Flexible(child: Text(metin, style: TextStyle(color: cs.onSurfaceVariant))),
      ]),
    );
  }
}

/// Düşünürken yavaşça soluklaşan logo. Hareket azaltma açıksa durur.
class _NabizLogo extends StatefulWidget {
  const _NabizLogo();
  @override
  State<_NabizLogo> createState() => _NabizLogoState();
}

class _NabizLogoState extends State<_NabizLogo> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.stop() : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: FadeTransition(opacity: Tween(begin: 1.0, end: 0.35).animate(_c), child: const KocLogo(boyut: 24)));
}

/// Koçun o an yazdığı yanıt. Yalnız bu parça her yeni metinde yeniden çizilir. [donmus] verilirse
/// (öğrenci yukarıda okuyor) o metin gösterilir: okuduğu yer kaymaz.
class KocAkanYanit extends ConsumerWidget {
  const KocAkanYanit({super.key, this.donmus});
  final String? donmus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String metin = donmus ?? ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.akan));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _KocBasligi(ad: 'Koç'),
        const SizedBox(height: 6),
        KocMarkdown(onerisizMetin(metin), key: const Key('koc-akan'), akan: true),
      ]),
    );
  }
}

class _KocBasligi extends StatelessWidget {
  const _KocBasligi({required this.ad, this.saat, this.kilit});
  final String ad;
  final String? saat;
  final Key? kilit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final solgun = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Row(children: [
      const KocLogo(boyut: 22),
      const SizedBox(width: 8),
      Flexible(child: Text(ad, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge)),
      if (saat != null) ...[const SizedBox(width: 8), Text(saat!, style: solgun)],
      if (kilit != null) ...[const SizedBox(width: 6), Icon(Icons.lock, key: kilit, size: 14, color: solgun?.color)],
    ]);
  }
}

/// Bir mesaj: öğrenci sağda balonda, koç solda tam genişlikte. Altında ne zaman yazıldığı.
class KocMesajGorunumu extends StatelessWidget {
  const KocMesajGorunumu({super.key, required this.mesaj, required this.gizli, this.vurgulu = false});
  final KocMesaj mesaj;
  final bool gizli;

  /// Aramadan gelindi: kısa süre öne çıkar.
  final bool vurgulu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final m = mesaj;
    final metin = onerisizMetin(m.metin);
    final saat = saatEtiketi(m.zaman.toLocal());
    final kilit = gizli ? Key('koc-kilit-${m.id}') : null;
    final ekler = m.ekler.isEmpty
        ? null
        : Wrap(spacing: 6, runSpacing: 6, alignment: m.rol == 'ogrenci' ? WrapAlignment.end : WrapAlignment.start, children: [
            for (final e in m.ekler) KocEkResmi(yol: e, boyut: m.ekler.length == 1 ? 190 : 104),
          ]);
    final vurgu = vurgulu ? cs.primaryContainer.withValues(alpha: 0.45) : Colors.transparent;

    if (m.rol == 'ogrenci') {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        color: vurgu,
        padding: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            if (ekler != null) ekler,
            if (ekler != null && metin.isNotEmpty) const SizedBox(height: 6),
            if (metin.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(6),
                    bottomLeft: Radius.circular(22),
                    bottomRight: Radius.circular(22),
                  ),
                ),
                child: Text(metin, style: theme.textTheme.bodyLarge?.copyWith(color: cs.onPrimaryContainer, height: 1.4)),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 3, right: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (kilit != null) ...[Icon(Icons.lock, key: kilit, size: 13, color: cs.onSurfaceVariant), const SizedBox(width: 4)],
                Text(saat, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
      );
    }

    final ikinci = m.rol == 'ikinci_gorus';
    final govde = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _KocBasligi(
        ad: ikinci
            ? 'İkinci görüş'
            : switch (m.kaynak) {
                'bildirim' => 'Koç kendiliğinden yazdı',
                'yerel' => 'Uygulama',
                kocTelefonKaynagi => 'Telefon cevapladı',
                kocRaporKaynagi => 'Günün raporu',
                _ => 'Koç',
              },
        saat: saat,
        kilit: kilit,
      ),
      const SizedBox(height: 6),
      if (ekler != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: ekler),
      KocMarkdown(metin),
    ]);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      color: vurgu,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ikinci
          ? Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(16)),
              child: govde,
            )
          : govde,
    );
  }
}

/// Son koç cevabının altındaki düğmeler.
class KocCevapDugmeleri extends StatelessWidget {
  const KocCevapDugmeleri({super.key, required this.metin, this.yenidenYaz, this.ikinciGorus, required this.paylas});
  final String metin;
  final VoidCallback? yenidenYaz;
  final VoidCallback? ikinciGorus;
  final VoidCallback paylas;

  @override
  Widget build(BuildContext context) {
    final renk = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget dugme(String anahtar, String ad, IconData simge, VoidCallback? is_) => IconButton(
          key: Key(anahtar),
          tooltip: ad,
          onPressed: is_,
          color: renk,
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          icon: Icon(simge),
        );
    return Row(children: [
      dugme('koc-kopyala', 'Kopyala', Icons.copy_rounded, () => kocKopyala(context, metin)),
      if (yenidenYaz != null) dugme('koc-yeniden-yaz', 'Yeniden yaz', Icons.refresh_rounded, yenidenYaz),
      if (ikinciGorus != null) dugme('koc-ikinci-gorus', 'İkinci görüş iste', Icons.balance_outlined, ikinciGorus),
      dugme('koc-paylas', 'Paylaş', Icons.share_outlined, paylas),
    ]);
  }
}

Future<void> kocKopyala(BuildContext context, String metin) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: metin));
  messenger.showSnackBar(const SnackBar(content: Text('Kopyalandı'), duration: Duration(seconds: 1)));
}

/// Koçun bir turda yaptıkları: kısa satırlar ve tek dokunuşla geri alma.
class KocIslemKarti extends StatelessWidget {
  const KocIslemKarti({super.key, required this.metin, required this.onGeriAl, this.onDuzelt});
  final String metin;

  /// Null: bu turda deftere yazılan (geri alınabilir) bir iş yok.
  final VoidCallback? onGeriAl;

  /// Koç ekran görüntüsünden uyku ya da stres okuduysa.
  final VoidCallback? onDuzelt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Tek iş varsa madde işareti gereksizdir.
    final yazi = metin.contains('\n') ? metin : metin.replaceFirst(RegExp(r'^•\s*'), '');
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(Icons.task_alt_rounded, size: 18, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(yazi, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)))),
        if (onDuzelt != null) TextButton(key: const Key('koc-saglik-duzelt'), onPressed: onDuzelt, child: const Text('Düzelt')),
        if (onGeriAl != null) TextButton(onPressed: onGeriAl, child: const Text('Geri al')),
      ]),
    );
  }
}
