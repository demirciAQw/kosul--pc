import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/core_providers.dart';
import 'data/yapilacak_deposu.dart';
import 'domain/yapilacak.dart';

final yapilacakDeposuProvider = Provider((ref) => YapilacakDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

final yapilacaklarProvider = StreamProvider<List<Yapilacak>>((ref) => ref.watch(yapilacakDeposuProvider).izle());

/// Açık maddeler (gecikenler önce).
final acikYapilacaklarProvider = Provider<List<Yapilacak>>(
  (ref) => [for (final y in ref.watch(yapilacaklarProvider).value ?? const <Yapilacak>[]) if (y.acik) y],
);

/// Bugün kartı: başlamış açık işler ve bugün bitirilenler (mavi tikli kalır), açıklar önce.
final bugununIsleriProvider = Provider<List<Yapilacak>>((ref) {
  ref.watch(bugunProvider);
  final simdi = ref.watch(clockProvider)();
  bool bugun(DateTime? t) => t != null && t.year == simdi.year && t.month == simdi.month && t.day == simdi.day;
  final hepsi = [
    for (final y in ref.watch(yapilacaklarProvider).value ?? const <Yapilacak>[])
      if ((y.acik && y.basladi(simdi)) || (y.durum == YapilacakDurumu.bitti && bugun(y.bittiAt))) y,
  ];
  return [...hepsi.where((y) => !y.isaretli(simdi)), ...hepsi.where((y) => y.isaretli(simdi))];
});
