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
