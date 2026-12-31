import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../domain/coach_model.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_kullanim.dart';
import '../domain/koc_veri.dart' show gunAnahtari;
import '../domain/koc_web.dart' show webSinirSecenekleri;
import '../koc_providers.dart';

String _sayi(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

String _sn(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn';

/// Son cevabın süreleri: yavaşlığın nerede olduğunu gösterir.
String _sureMetni(KocSure s) => 'Son cevap: hazırlık ${_sn(s.hazirlik)}, ilk yazı ${s.ilkYazi == null ? 'yok' : _sn(s.ilkYazi!)}, toplam ${_sn(s.toplam)}, ${s.istek} istek';

/// Ayarlar: koç kartı (model, günlük harcama sınırı, bugünkü sayaçlar).
/// `ClaudeApiCard`'ın altında durur. API anahtarı burada YOK.
class KocAyarlarKarti extends ConsumerWidget {
  const KocAyarlarKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final simdi = ref.watch(clockProvider)();
    final kayitli = ref.watch(kocKullanimProvider).value;
    final gun = gunAnahtari(simdi);
    final bugun = kayitli?.gun == gun ? kayitli! : KocKullanimGunu(gun: gun);
    final mesajlar = ref.watch(kocSonMesajlarProvider).value ?? const [];
    final sure = gununSohbetSuresi([for (final m in mesajlar) m.zaman], simdi);
    final sonSure = ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.sure));
    final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
    final dokum = ref.watch(kocHarcamaDokumuProvider).value ?? const [];
    void yaz(KocAyarlari y) => ref.read(kocAyarlarProvider.notifier).guncelle(y);

    Widget satir(String ad, String deger) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [Expanded(child: Text(ad)), Text(deger, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))]),
        );

    Widget secim(String anahtar, List<int> secenekler, int deger, String Function(int) ad, void Function(int) sec) => DropdownButton<int>(
          key: Key(anahtar),
          value: deger,
          underline: const SizedBox.shrink(),
          items: [for (final x in {...secenekler, deger}) DropdownMenuItem(value: x, child: Text(ad(x)))],
          onChanged: (x) => x == null ? null : sec(x),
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
          Text('Harcama', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          SegmentedButton<KocDuzeni>(
            key: const Key('koc-duzen'),
            showSelectedIcon: false,
            segments: [for (final d in KocDuzeni.values) ButtonSegment(value: d, label: Text(d.ad))],
            selected: {a.duzen},
            onSelectionChanged: (s) => yaz(a.copyWith(duzen: s.first)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(kocDuzenAciklamasi(a), key: const Key('koc-duzen-not'), style: theme.textTheme.bodySmall),
          ),
          const SizedBox(height: 12),
          Text(a.duzen == KocDuzeni.guclu ? 'Model' : 'Güçlü model', style: theme.textTheme.labelLarge),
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
            key: const Key('koc-yerel'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Basit işleri telefon yapsın'),
            subtitle: const Text('Yalnız bunu istediğin mesajlarda: alarm, ders programı, açık ödevler, çalışma ve telefon süresi, uyku saati, teşekkür. Bir de düz hatırlatmalar. Claude\'a gitmez, ücretsizdir.'),
            value: a.yerel,
            onChanged: (v) => yaz(a.copyWith(yerel: v)),
          ),
          SwitchListTile(
            key: const Key('koc-kilit'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Önce koçun sorusu'),
            subtitle: const Text('Okul, DYK, etüt, uyku gibi bir soru cevap beklerken koç başka mesajını yanıtlamaz. Zor durumdaysan her zaman yanıtlar.'),
            value: a.kilit,
            onChanged: (v) => yaz(a.copyWith(kilit: v)),
          ),
          SwitchListTile(
            key: const Key('koc-kanit'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Çalışmadan sonra kanıt iste'),
            subtitle: const Text('Oturum ya da etüt bitince çözdüğün sayfanın fotoğrafını ister. Fotoğraf telefonda kalır, Claude\'a gitmez.'),
            value: a.kanit,
            onChanged: (v) => yaz(a.copyWith(kanit: v)),
          ),
          if (a.duzen == KocDuzeni.guclu) SwitchListTile(
            key: const Key('koc-hazir'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Aralarda hazır tut'),
            subtitle: const Text('Koçun kısa kuralları ve seni tanıtan bilgiler, sen yazmasan da son sohbetten sonra 50 dakikada bir sessizce tazelenir. Gün içinde dağınık yazıyorsan ucuzlatır; günde bir iki kez yazıyorsan kapalı kalsın.'),
            value: a.hazir,
            onChanged: (v) => yaz(a.copyWith(hazir: v)),
          ),
          SwitchListTile(
            key: const Key('koc-web'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Web\'de arama'),
            subtitle: Text('Güncel bir şey gerekince web\'e bakılır, kaynağı gösterilir. Bir arama 1-2 sent. Bugün: ${ref.watch(kocWebBugunProvider).value ?? 0}.'),
            value: a.web,
            onChanged: (v) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(web: v)),
          ),
          if (a.web)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Günde en çok arama'),
              trailing: secim('koc-web-sinir', webSinirSecenekleri, a.webSinir, (x) => '$x', (x) => yaz(a.copyWith(webSinir: x))),
            ),
          if (sonSure != null)
            Text(_sureMetni(sonSure), key: const Key('koc-sure'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Günlük harcama sınırı'),
            subtitle: Text(a.gunlukSent == 0
                ? 'Sınır yok: harcama yalnız Console\'daki limitte durur.'
                : 'Dolunca koç ve genel sohbet yarına kadar durur. Ayda en çok yaklaşık ${(a.gunlukSent * 30 / 100).ceil()} \$.'),
            trailing: secim('koc-sinir', gunlukSentSecenekleri, a.gunlukSent, (x) => x == 0 ? 'Sınırsız' : dolarMetni(x * 10000), (x) => yaz(a.copyWith(gunlukSent: x))),
          ),
          const SizedBox(height: 8),
          Text('Bugün', style: theme.textTheme.labelLarge),
          Column(key: const Key('koc-sayac'), children: [
            satir('Yaklaşık tutar', dolarMetni(bugun.mikro)),
            satir('Bu ay', dolarMetni(ref.watch(kocAyTutariProvider).value ?? 0)),
            if (dokum.isNotEmpty) satir('Nereye gitti', 'bugün / bu ay'),
            for (final d in dokum) satir('  ${d.isi.ad}', '${tutarMetni(d.bugun)} / ${tutarMetni(d.ay)}'),
            satir('İstek', _sayi(bugun.istek)),
            satir('Girdi (input)', _sayi(bugun.input)),
            satir('Çıktı (output)', _sayi(bugun.output)),
            satir('Önbellek okuma', _sayi(bugun.cacheRead)),
            satir('Önbellek yazma', _sayi(bugun.cacheCreation)),
            satir('Sohbet süresi', '${sure.inMinutes} dk'),
          ]),
          const SizedBox(height: 8),
          Container(
            key: const Key('koc-console-uyari'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: theme.colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
            child: const Text('Console\'da (console.anthropic.com) aylık harcama limiti koy. Günlük sınır yalnız bu uygulamadaki sohbeti durdurur; tutarlar uygulamanın tahminidir.'),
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
