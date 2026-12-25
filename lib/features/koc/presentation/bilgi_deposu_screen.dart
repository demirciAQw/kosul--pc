import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/di/core_providers.dart';
import '../../takvim/takvim_providers.dart';
import '../domain/koc_bilgi.dart';
import '../domain/koc_bilgi_aktar.dart';
import '../domain/koc_cizelge.dart';
import '../koc_providers.dart';

/// "Koçun bildikleri": bilgi deposunun öğrenciye görünen yüzü. Yanlış ya da eski değeri işaretler
/// (satır silinmez, geri alınır) ve depoyu düz dosya (JSONL) olarak dışa aktarır.
class BilgiDeposuScreen extends ConsumerWidget {
  const BilgiDeposuScreen({super.key});

  Future<void> _aktar(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final simdi = ref.read(clockProvider)();
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      final cizelge = ref.read(kocCizelgeDeposuProvider);
      final bas = DateTime(2020);
      final metin = bilgiJsonl(
        simdi: simdi,
        gozlemler: await ref.read(kocBilgiDeposuProvider).gorunur(gizli),
        takvim: await ref.read(takvimDeposuProvider).hepsi(),
        okul: [
          // Gizli ders notunun varlığı dışa da yazılmaz.
          for (final o in await cizelge.okul(bas: bas))
            o.notId != null && gizli.gizliMi('study_notes', o.notId!) ? OkulKaydi(id: o.id, tarih: o.tarih, ders: o.ders, konu: o.konu) : o,
        ],
        cizelge: await cizelge.cizelge(bas, simdi),
      );
      final dosya = File('${(await getTemporaryDirectory()).path}/kocum_bilgi_deposu.jsonl');
      await dosya.writeAsString(metin, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(dosya.path, mimeType: 'application/x-ndjson')], subject: 'Koçum bilgi deposu'));
    } on Exception catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Dışa aktarılamadı.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gozlemler = ref.watch(kocBilgilerProvider).value ?? const <BilgiGozlemi>[];
    final simdi = ref.watch(clockProvider)();
    final depo = ref.read(kocBilgiDeposuProvider);
    final alanlar = bilgiDerle(gozlemler, simdi);
    final dosyalar = [for (final g in gozlemler.reversed) if (g.tur == BilgiTuru.dosya) g];
    final gecersiz = [for (final g in gozlemler.reversed) if (g.tur != BilgiTuru.dosya && g.durum != BilgiDurumu.gecerli) g];
    return Scaffold(
      appBar: AppBar(title: const Text('Koçun bildikleri'), actions: [
        IconButton(key: const Key('bilgi-aktar'), tooltip: 'Dışa aktar', icon: const Icon(Icons.ios_share_rounded), onPressed: () => _aktar(context, ref)),
      ]),
      body: gozlemler.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Henüz bilgi yok. Koç, gönderdiğin dosyalardan ve sohbetten doldurur.', textAlign: TextAlign.center)))
          : ListView(children: [
              for (final a in alanlar)
                for (final d in a.degerler)
                  ListTile(
                    key: Key('bilgi-${d.idler.first}'),
                    leading: Icon(a.celiski ? Icons.help_outline_rounded : Icons.check_circle_outline_rounded),
                    title: Text('${a.konu}: ${d.deger}'),
                    subtitle: Text('${a.alan} · ${bilgiGuvenAdi(d.guven)} · ${d.kaynaklar.map((k) => k.ad).join(', ')}${a.celiski ? ' · çelişiyor' : ''}'),
                    trailing: PopupMenuButton<BilgiDurumu>(
                      key: Key('bilgi-menu-${d.idler.first}'),
                      onSelected: (v) => depo.durumYaz(d.idler, v),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: BilgiDurumu.yanlis, child: Text('Yanlış')),
                        PopupMenuItem(value: BilgiDurumu.eskidi, child: Text('Artık geçerli değil')),
                      ],
                    ),
                  ),
              if (dosyalar.isNotEmpty)
                ExpansionTile(title: Text('Okunan dosyalar (${dosyalar.length})'), children: [
                  for (final g in dosyalar) ListTile(dense: true, title: Text(g.konu), subtitle: Text(g.deger)),
                ]),
              if (gecersiz.isNotEmpty)
                ExpansionTile(key: const Key('bilgi-gecersiz'), title: Text('Geçersiz sayılanlar (${gecersiz.length})'), children: [
                  for (final g in gecersiz)
                    ListTile(
                      dense: true,
                      title: Text('${g.konu}: ${g.deger}'),
                      subtitle: Text('${g.alan} · ${g.durum.ad}'),
                      trailing: TextButton(onPressed: () => depo.durumYaz([g.id], BilgiDurumu.gecerli), child: const Text('Geri getir')),
                    ),
                ]),
            ]),
    );
  }
}
