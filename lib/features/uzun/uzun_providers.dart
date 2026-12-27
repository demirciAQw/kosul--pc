import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/core_providers.dart';
import 'data/uzun_gorev_deposu.dart';
import 'domain/uzun_gorev.dart';

final uzunGorevDeposuProvider =
    Provider((ref) => UzunGorevDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));

final uzunGorevlerProvider = StreamProvider<List<UzunGorev>>((ref) => ref.watch(uzunGorevDeposuProvider).izle());
