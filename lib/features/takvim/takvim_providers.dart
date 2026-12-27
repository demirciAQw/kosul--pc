import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/core_providers.dart';
import 'data/oturum_plani_deposu.dart';
import 'data/sabit_program_tasima.dart';
import 'data/takvim_deposu.dart';
import 'domain/calisma_saatleri.dart';
import 'domain/takvim.dart';

final takvimDeposuProvider = Provider((ref) => TakvimDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

final takvimProvider = StreamProvider<List<TakvimKalemi>>((ref) => ref.watch(takvimDeposuProvider).izle());

final oturumPlaniDeposuProvider =
    Provider((ref) => OturumPlaniDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));

/// Dünden sonraki çalışma planları.
final oturumPlanlariProvider = StreamProvider<List<OturumPlani>>((ref) {
  final s = ref.watch(clockProvider)();
  return ref.watch(oturumPlaniDeposuProvider).izle(bas: gunAnahtariYaz(DateTime(s.year, s.month, s.day - 1)));
});

/// Eski sabit programdan takvime taşınamayan satırlar.
final eskiProgramKalaniProvider = FutureProvider.autoDispose<List<String>>((ref) => sabitProgramKalani(ref.watch(appDatabaseProvider)));
