import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../data/kitap_deposu.dart';
import '../domain/kitap_okuma.dart';
import '../domain/meb_kitap.dart';
import '../kitap_okuma_servisi.dart';
import '../koc_providers.dart';

/// Bütün konu notları; yeni not gelince yenilenir.
final kitapNotlariProvider = FutureProvider.autoDispose<List<KitapNotu>>((ref) {
  ref.watch(kitapNotSayisiProvider);
  return ref.watch(kitapDeposuProvider).notlar();
});

final eksikTahminleriProvider = FutureProvider.autoDispose<List<EksikTahmini>>((ref) async {
  final notlar = await ref.watch(kitapNotlariProvider.future);
  if (notlar.isEmpty) return const [];
  return eksikTahminleri(await ref.watch(kocGunlukDeposuProvider).konuDurumu(ref.watch(clockProvider)()), notlar);
});

/// "MEB kitapları": koça ders kitaplarını okutma. Önce tutar ücretsiz hesaplanır; ücretli okuma yalnız
/// "Oku"ya basılınca başlar.
class MebKitaplariScreen extends ConsumerStatefulWidget {
  const MebKitaplariScreen({super.key});

  @override
  ConsumerState<MebKitaplariScreen> createState() => _MebKitaplariScreenState();
}

class _MebKitaplariScreenState extends ConsumerState<MebKitaplariScreen> {
  Timer? _yokla;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(kitapOkuyucuProvider.notifier).topla());
    });
    // Yolda istek yoksa ağa çıkmaz.
    _yokla = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(ref.read(kitapOkuyucuProvider.notifier).topla()));
  }

  @override
  void dispose() {
    _yokla?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soluk = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final hal = ref.watch(kitapHaliProvider).value ?? OkumaHali(kitaplar: [for (final k in mebKitaplari) KitapHali(k)]);
    final eksikler = ref.watch(eksikTahminleriProvider).value ?? const <EksikTahmini>[];
    return Scaffold(
      appBar: AppBar(title: const Text('MEB kitapları')),
      body: ListView(key: const Key('meb-kitaplari'), padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        Text('Koç, 9, 10 ve 11. sınıf ders kitaplarını (12. sınıftan yalnız Din Kültürü) bir kez okur ve her konu için kısa bir not çıkarır. Yanlış yaptığın konunun altında hangi eski konunun eksik olabileceğini buradan tahmin eder. Kitabın kendisi saklanmaz.', style: soluk),
        const SizedBox(height: 12),
        _OkumaKarti(hal),
        if (eksikler.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 18, 0, 4), child: Text('Eksik olabilecek konular', style: theme.textTheme.titleMedium)),
          Card(
            key: const Key('kitap-eksikler'),
            child: Column(children: [
              for (final e in eksikler)
                ListTile(
                  leading: Icon(e.guclu ? Icons.error_outline_rounded : Icons.help_outline_rounded),
                  title: Text(e.eksik),
                  subtitle: Text('${e.konu} bunun üstüne kurulu; ${e.neden}. Tahmin.${e.yer == null ? '' : ' ${e.yer}'}'),
                ),
            ]),
          ),
        ],
        Padding(padding: const EdgeInsets.fromLTRB(4, 18, 0, 4), child: Text('Kitaplar', style: theme.textTheme.titleMedium)),
        Card(child: Column(children: [for (final k in hal.kitaplar) _KitapSatiri(k)])),
      ]),
    );
  }
}

class _OkumaKarti extends ConsumerWidget {
  const _OkumaKarti(this.hal);
  final OkumaHali hal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final soluk = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final is_ = ref.watch(kitapOkuyucuProvider);
    final okuyucu = ref.read(kitapOkuyucuProvider.notifier);
    final gidecek = hal.kitaplar.any((k) => k.gidecekVar);
    final olmayan = hal.kitaplar.fold(0, (t, k) => t + k.olmayan);
    final olculen = is_.olculen;
    final tutar = okumaTutari(hal.kalanSayfa, olculen: olculen);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(hal.hepsiBitti ? 'Bütün kitaplar okundu' : '${hal.bitenKitap}/${hal.kitaplar.length} kitap, ${hal.okunanSayfa}/${hal.toplamSayfa} sayfa okundu', key: const Key('kitap-ilerleme'), style: theme.textTheme.titleMedium),
          if (hal.basladi) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Şimdiye kadar ${dolarYaz(hal.harcanan)} harcandı.', key: const Key('kitap-harcanan'), style: soluk)),
          if (hal.yoldaVar && !is_.calisiyor)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('Claude gönderilen sayfaları okuyor. Uygulamayı kapatabilirsin; açınca cevaplar kendiliğinden gelir.', key: const Key('kitap-yolda'), style: soluk)),
          if (is_.hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(is_.hata!, key: const Key('kitap-hata'), style: TextStyle(color: theme.colorScheme.error))),
          if (is_.calisiyor) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: is_.oran),
            const SizedBox(height: 8),
            Text(is_.is_, key: const Key('kitap-is')),
            Text('Bu ekran açık kalsın. Durdurursan ya da kapanırsa kaldığı yerden sürer.', style: soluk),
            Align(alignment: Alignment.centerRight, child: TextButton(key: const Key('kitap-dur'), onPressed: okuyucu.dur, child: const Text('Durdur'))),
          ] else if (gidecek) ...[
            const SizedBox(height: 12),
            if (olculen == null) ...[
              Text('Önce ilk kitap iner ve Claude sayfaları ücretsiz sayar; tutarı görürsün. Kitaplar büyük, Wi-Fi\'da yap.', style: soluk),
              const SizedBox(height: 12),
              FilledButton(key: const Key('kitap-hesapla'), onPressed: okuyucu.hesapla, child: const Text('Tutarı hesapla (ücretsiz)')),
            ] else ...[
              Text('${hal.kalanSayfa} sayfa için yaklaşık ${dolarYaz(tutar.yaklasik)}, en çok ${dolarYaz(tutar.enCok)}.', key: const Key('kitap-tutar'), style: theme.textTheme.bodyLarge),
              const SizedBox(height: 4),
              Text('Girdiğin anahtarın API hesabından çıkar. Toplam ${dolarYaz(okumaSiniri)} olmadan kendiliğinden durur. Kitaplar inip sayfalar gönderilirken telefon Wi-Fi\'da ve bu ekran açık olmalı.', style: soluk),
              const SizedBox(height: 12),
              FilledButton(key: const Key('kitap-oku'), onPressed: okuyucu.oku, child: Text(hal.basladi ? 'Devam et' : 'Oku')),
            ],
          ] else if (olmayan > 0) ...[
            const SizedBox(height: 8),
            Text('$olmayan bölüm okunamadı.', style: soluk),
            TextButton(key: const Key('kitap-olmayan'), onPressed: okuyucu.olmayanlariSirala, child: const Text('Bu bölümleri yeniden sıraya koy')),
          ],
        ]),
      ),
    );
  }
}

class _KitapSatiri extends ConsumerWidget {
  const _KitapSatiri(this.h);
  final KitapHali h;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alt = h.bitti
        ? h.olmayan > 0 ? 'Okundu, ${h.olmayan} bölümü okunamadı' : 'Okundu'
        : h.yolda > 0
            ? 'Claude okuyor'
            : h.biten > 0 ? '${h.okunanSayfa}/${h.sayfa} sayfa okundu' : '${h.sayfa ?? h.kitap.sayfa} sayfa';
    return ListTile(
      key: Key('kitap-${h.kitap.no}'),
      leading: Icon(h.bitti ? Icons.check_circle_outline_rounded : h.yolda > 0 ? Icons.hourglass_top_rounded : Icons.menu_book_outlined),
      title: Text(h.kitap.ad),
      subtitle: Text(alt),
      trailing: h.biten == 0 ? null : const Icon(Icons.chevron_right_rounded),
      onTap: h.biten == 0 ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _KonularSayfasi(h.kitap))),
    );
  }
}

/// Koçun bir kitaptan çıkardığı notlar.
class _KonularSayfasi extends ConsumerWidget {
  const _KonularSayfasi(this.k);
  final MebKitap k;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = [for (final n in ref.watch(kitapNotlariProvider).value ?? const <KitapNotu>[]) if (n.kitap == k.no) n];
    return Scaffold(
      appBar: AppBar(title: Text(k.ad)),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        for (final n in l)
          ExpansionTile(
            title: Text(n.konu),
            subtitle: n.sayfa == null ? null : Text('Sayfa ${n.sayfa}'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(n.ozet),
              if (n.onkosul.isNotEmpty) Text('\nÖnce bilinmeli: ${n.onkosul.join(', ')}'),
              if (n.hata.isNotEmpty) Text('\nSık hata: ${n.hata.join('; ')}'),
            ],
          ),
      ]),
    );
  }
}
