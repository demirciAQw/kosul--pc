import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_gizli.dart';
import '../koc_providers.dart';

const _tabloAdlari = {
  'anlik_notes': 'Anlık not',
  'question_cards': 'Soru',
  'ink_note_pages': 'Defter sayfası',
  'koc_sohbet': 'Koç mesajı',
  'koc_hakkimda': 'Hakkımda satırı',
  'study_notes': 'Ders notu',
};

final _gizliListeProvider = FutureProvider.autoDispose<List<KocGizliRow>>((ref) {
  ref.watch(kocGizliProvider); // değişince yenilensin
  return ref.watch(kocGizliDeposuProvider).liste();
});

/// Koçtan gizlenen kayıtlar. Gizliliği kaldırmak YALNIZ buradan/uygulamadan yapılır (CLI/MCP yapamaz).
class GizliKayitlarScreen extends ConsumerWidget {
  const GizliKayitlarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liste = ref.watch(_gizliListeProvider).value ?? const <KocGizliRow>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Koçtan gizlenenler')),
      body: liste.isEmpty
          ? const Center(child: Text('Gizlenen kayıt yok.'))
          : ListView(children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Bunlar koça (özet, arama, sohbet, rapor) gitmez. Daha önce gönderilmiş içerik geri alınamaz.'),
              ),
              for (final g in liste)
                ListTile(
                  key: Key('gizli-${g.id}'),
                  leading: const Icon(Icons.lock),
                  title: Text(_tabloAdlari[g.tablo] ?? g.tablo),
                  subtitle: Text(g.satirId, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: TextButton(
                    key: Key('gizli-kaldir-${g.id}'),
                    onPressed: () => ref.read(kocGizliDeposuProvider).kaldir(g.tablo, g.satirId),
                    child: const Text('Gizliliği kaldır'),
                  ),
                ),
            ]),
    );
  }
}

// Tabloların gizlenebilir olduğu domain'de tanımlı; ekran yalnız adlandırır.
bool kocTabloGizlenebilir(String t) => gizlenebilirTablolar.contains(t);
