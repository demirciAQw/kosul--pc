import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../domain/coach_model.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_kullanim.dart';
import '../domain/koc_web.dart' show webGunlukSinir;
import '../koc_providers.dart';

String _sayi(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

String _sn(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn';

/// Son cevabın süreleri: yavaşlığın nerede olduğunu gösterir.
String _sureMetni(KocSure s) => 'Son cevap: hazırlık ${_sn(s.hazirlik)}, ilk yazı ${s.ilkYazi == null ? 'yok' : _sn(s.ilkYazi!)}, toplam ${_sn(s.toplam)}, ${s.istek} istek';

/// Ayarlar: koç kartı (model, günlük sınır, bugünkü sayaçlar).
/// `ClaudeApiCard`'ın altında durur. API anahtarı burada YOK.
class KocAyarlarKarti extends ConsumerStatefulWidget {
  const KocAyarlarKarti({super.key});

  @override
  ConsumerState<KocAyarlarKarti> createState() => _KocAyarlarKartiState();
}

class _KocAyarlarKartiState extends ConsumerState<KocAyarlarKarti> {
  final _sinir = TextEditingController();
  bool _yuklendi = false;

  @override
  void dispose() {
    _sinir.dispose();
    super.dispose();
  }

  void _doldur(KocAyarlari a) {
    if (_yuklendi) return;
    _yuklendi = true;
    _sinir.text = '${a.gunlukSinir}';
  }

  Future<void> _kaydet(KocAyarlari a) async {
    final n = int.tryParse(_sinir.text.trim().replaceAll('.', ''));
    await ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(
          gunlukSinir: n == null || n < 0 ? a.gunlukSinir : n,
        ));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç ayarları kaydedildi.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ayar = ref.watch(kocAyarlarProvider).value;
    final bugun = ref.watch(kocKullanimProvider).value ?? KocKullanimGunu(gun: '');
    final mesajlar = ref.watch(kocSonMesajlarProvider).value ?? const [];
    final sure = gununSohbetSuresi([for (final m in mesajlar) m.zaman], ref.watch(clockProvider)());
    if (ayar != null) _doldur(ayar);
    final sonSure = ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.sure));
    final a = ayar ?? const KocAyarlari();

    Widget satir(String ad, String deger) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [Expanded(child: Text(ad)), Text(deger, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))]),
        );

    return Card(
      key: const Key('koc-ayar-karti'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Koç', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Koç sohbeti Claude API\'yi doğrudan çağırır (bilgisayar gerekmez). Her istekte kurallar, kısa özet ve son mesajlar gider; gizli kayıtlar gitmez. '
              'Koç sohbeti yedeğe girer, API anahtarı girmez.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Text('Model', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          SegmentedButton<KocModelSecimi>(
            key: const Key('koc-model'),
            showSelectedIcon: false,
            segments: [for (final m in KocModelSecimi.values) ButtonSegment(value: m, label: Text(m.ad))],
            selected: {a.model},
            onSelectionChanged: (s) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(model: s.first)),
          ),
          if (a.model == KocModelSecimi.fable)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Fable daha pahalıdır ve hesapta 30 gün veri saklama gerekir (sıfır veri saklamada istek reddedilir).', key: const Key('koc-fable-not'), style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('koc-hizli'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Hızlı cevap'),
            subtitle: const Text('Koç cevaplamadan önce daha az düşünür, yazmaya daha çabuk başlar. Zor planlamada daha çok hata yapabilir.'),
            value: a.hizli,
            onChanged: (v) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(hizli: v)),
          ),
          SwitchListTile(
            key: const Key('koc-web'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Web\'de arama'),
            subtitle: Text('Koç güncel bir şey gerekince web\'e bakar ve kaynağını gösterir. Bir arama 1-2 sent, günde en çok $webGunlukSinir. '
                'Bugün: ${ref.watch(kocWebBugunProvider).value ?? 0}.'),
            value: a.web,
            onChanged: (v) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(web: v)),
          ),
          if (sonSure != null)
            Text(_sureMetni(sonSure), key: const Key('koc-sure'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            key: const Key('koc-sinir'),
            controller: _sinir,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Günlük token sınırı', helperText: '0 = sınırsız. Dolunca koç "bugünlük yeter" der.'),
          ),
          const SizedBox(height: 12),
          Text('Bugün', style: theme.textTheme.labelLarge),
          Column(key: const Key('koc-sayac'), children: [
            satir('İstek', _sayi(bugun.istek)),
            satir('Girdi (input)', _sayi(bugun.input)),
            satir('Çıktı (output)', _sayi(bugun.output)),
            satir('Önbellek okuma', _sayi(bugun.cacheRead)),
            satir('Önbellek yazma', _sayi(bugun.cacheCreation)),
            satir('Toplam (sınıra sayılan)', _sayi(bugun.sayilan)),
            satir('Sohbet süresi', '${sure.inMinutes} dk'),
          ]),
          const SizedBox(height: 8),
          Container(
            key: const Key('koc-console-uyari'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: theme.colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
            child: const Text('Console\'da (console.anthropic.com) aylık harcama limiti koy. Günlük sınır yalnız bu uygulamadaki isteği durdurur.'),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'İkinci görüş: farklı kademe (${ikinciGorusKademesi(a.model).ad}) bağımsız bir istekle yanıtlar.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: FilledButton(key: const Key('koc-ayar-kaydet'), onPressed: () => _kaydet(a), child: const Text('Kaydet'))),
          const Divider(),
          ListTile(
            key: const Key('koc-yonerge-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_note_rounded),
            title: const Text('Koçun yönergesi'),
            subtitle: Text(ref.watch(kocYonergeProvider).value == null ? 'Nasıl düşünüp konuşacağını oku, değiştir' : 'Senin değiştirdiğin metinle çalışıyor'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocYonerge),
          ),
          ListTile(
            key: const Key('koc-bilgi-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Koçun bildikleri'),
            subtitle: const Text('Yanlışı işaretle, dışa aktar'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocBilgi),
          ),
          ListTile(
            key: const Key('koc-gizli-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_outline),
            title: const Text('Koçtan gizlenenler'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocGizli),
          ),
          ListTile(
            key: const Key('koc-okuma-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Okuma günlüğü'),
            subtitle: const Text('Koça hangi veri türü ne kadar verildi'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocOkuma),
          ),
        ]),
      ),
    );
  }
}
