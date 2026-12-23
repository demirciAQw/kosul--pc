import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/core_providers.dart';
import 'data/takvim_deposu.dart';
import 'domain/takvim.dart';

final takvimDeposuProvider = Provider((ref) => TakvimDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

final takvimProvider = StreamProvider<List<TakvimKalemi>>((ref) => ref.watch(takvimDeposuProvider).izle());
