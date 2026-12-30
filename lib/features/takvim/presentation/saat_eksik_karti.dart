import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/database/app_database.dart';
import '../../../core/di/core_providers.dart';
import '../../nobet/domain/nobet.dart';
import '../domain/takvim.dart';
import '../takvim_providers.dart';
import 'takvim_screen.dart';

const _anahtar = 'takvim.saat_yok';

/// Öğrencinin "yok" dediği bölümler: bir daha sorulmaz.
final saatYokProvider = StreamProvider<Set<String>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .customSelect('SELECT meta_value AS v FROM app_meta WHERE meta_key = ?', variables: [Variable.withString(_anahtar)], readsFrom: {db.appMeta})
      .watchSingleOrNull()
      .map((r) => {...?r?.read<String>('v').split(',').where((x) => x.isNotEmpty)});
});

/// Takvimde saati olmayan bölümler (okul, etüt, DYK): koç bu saatleri bilmeden ne çıkışta sorabilir ne de
/// içindeyken susabilir.
List<OdakBolumu> eksikSaatler(Iterable<TakvimKalemi> takvim, Set<String> yok) => [
      for (final e in odakGunleri(takvim).entries)
        if (e.value == 0 && !yok.contains(e.key.name)) e.key,
    ];

Future<void> saatEkle(BuildContext context, WidgetRef ref, OdakBolumu b) => switch (b) {
      OdakBolumu.ders => kalemDuzenle(context, ref, yeniTur: TakvimTuru.ders, yeniBaslik: 'Okul', yeniBas: 8 * 60, yeniBit: 16 * 60),
      OdakBolumu.dyk => kalemDuzenle(context, ref, yeniTur: TakvimTuru.ders, yeniBaslik: 'DYK ', yeniBas: 16 * 60, yeniBit: 17 * 60 + 30),
      OdakBolumu.etut => kalemDuzenle(context, ref, yeniTur: TakvimTuru.etut, yeniBas: 19 * 60, yeniBit: 21 * 60),
    };

String _ad(OdakBolumu b) => b == OdakBolumu.ders ? 'Okul' : b.ad;

/// Bugün'de: eksik saatler girilene ya da "Yok" denene kadar.
class SaatEksikKarti extends ConsumerWidget {
  const SaatEksikKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final takvim = ref.watch(takvimProvider).value;
    final yok = ref.watch(saatYokProvider).value;
    if (takvim == null || yok == null) return const SizedBox.shrink();
    final l = eksikSaatler(takvim, yok);
    if (l.isEmpty) return const SizedBox.shrink();
    Future<void> yokDe(OdakBolumu b) => ref
        .read(appDatabaseProvider)
        .into(ref.read(appDatabaseProvider).appMeta)
        .insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _anahtar, metaValue: {...yok, b.name}.join(',')));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        key: const Key('saat-eksik'),
        child: Column(children: [
          ListTile(
            leading: ToneIcon(Icons.schedule_rounded, color: KocumColors.amber),
            title: const Text('Saatlerini bilmiyorum'),
            subtitle: const Text('Girersen çıkınca sorarım, içindeyken yazmam.'),
          ),
          for (final b in l)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 8, 4),
              child: Row(children: [
                Expanded(child: Text(_ad(b))),
                TextButton(key: Key('saat-yok-${b.name}'), onPressed: () => yokDe(b), child: Text('Yok', semanticsLabel: '${_ad(b)} yok')),
                FilledButton.tonal(key: Key('saat-ekle-${b.name}'), onPressed: () => saatEkle(context, ref, b), child: Text('Ekle', semanticsLabel: '${_ad(b)} saatini ekle')),
              ]),
            ),
          const SizedBox(height: 4),
        ]),
      ),
    );
  }
}
