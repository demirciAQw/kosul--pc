import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/koc_istek.dart';
import '../koc_providers.dart';
import 'koc_gizle.dart';

/// "Hakkımda": koçun bildiği olgular ve örüntüler. Ekle, düzenle, sil, koçtan gizle.
class HakkimdaScreen extends ConsumerWidget {
  const HakkimdaScreen({super.key});

  Future<String?> _metinSor(BuildContext context, String baslik, {String ilk = ''}) {
    final c = TextEditingController(text: ilk);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(baslik),
        content: TextField(key: const Key('hakkimda-metin'), controller: c, autofocus: true, maxLines: 4, minLines: 1, decoration: const InputDecoration(hintText: 'Tek kısa cümle')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
          FilledButton(key: const Key('hakkimda-kaydet'), onPressed: () => Navigator.pop(d, c.text), child: const Text('Kaydet')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final satirlar = ref.watch(kocHakkimdaProvider).value ?? const <HakkimdaSatiri>[];
    final gizli = ref.watch(kocGizliProvider).value;
    final depo = ref.read(kocHakkimdaDeposuProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Hakkımda')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('hakkimda-ekle'),
        icon: const Icon(Icons.add),
        label: const Text('Satır ekle'),
        onPressed: () async {
          final t = await _metinSor(context, 'Hakkımda satırı');
          if (t != null && t.trim().isNotEmpty) await depo.ekle(t);
        },
      ),
      body: satirlar.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Henüz satır yok. Koçun bilmesini istediğin olguları buraya yaz; koç da öneri yapabilir, sen onaylarsın.', textAlign: TextAlign.center)))
          : ListView(padding: const EdgeInsets.only(bottom: 88), children: [
              for (final h in satirlar)
                ListTile(
                  key: Key('hakkimda-${h.id}'),
                  leading: Icon(h.tur == 'oruntu' ? Icons.show_chart : Icons.person_outline),
                  title: Text(h.metin),
                  subtitle: Text(h.tur == 'oruntu' ? 'örüntü' : 'olgu'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (gizli?.gizliMi('koc_hakkimda', h.id) ?? false) const Icon(Icons.lock, size: 16),
                    IconButton(key: Key('hakkimda-duzenle-${h.id}'), tooltip: 'Düzenle', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                      final t = await _metinSor(context, 'Satırı düzenle', ilk: h.metin);
                      if (t != null && t.trim().isNotEmpty) await depo.duzenle(h.id, t);
                    }),
                    PopupMenuButton<String>(
                      key: Key('hakkimda-menu-${h.id}'),
                      onSelected: (v) async {
                        if (v == 'gizle') {
                          await kocGizleDegistir(ref, 'koc_hakkimda', h.id);
                        } else {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (d) => AlertDialog(
                              title: const Text('Satırı sil'),
                              content: Text(h.metin),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
                                FilledButton(key: const Key('hakkimda-sil-onay'), onPressed: () => Navigator.pop(d, true), child: const Text('Sil')),
                              ],
                            ),
                          );
                          if (ok == true) await depo.sil(h.id);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'gizle', child: Text((gizli?.gizliMi('koc_hakkimda', h.id) ?? false) ? 'Gizliliği kaldır' : 'Koçtan gizle')),
                        const PopupMenuItem(value: 'sil', child: Text('Sil')),
                      ],
                    ),
                  ]),
                ),
            ]),
    );
  }
}
