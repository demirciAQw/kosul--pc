import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/di/core_providers.dart';
import '../takvim/takvim_providers.dart';
import 'data/ekran_suresi_deposu.dart';
import 'data/ekran_suresi_kaynagi.dart';
import 'domain/ekran_suresi.dart';

/// Ölçüm kaynağı: Android'de UsageStats, başka platformda yok (iOS sonra ayrı katmanla).
final ekranSuresiKaynagiProvider = Provider<EkranSuresiKaynagi>((ref) => isAndroid ? const AndroidEkranSuresi() : const OlcumsuzEkranSuresi());

final ekranSuresiDeposuProvider = Provider((ref) => EkranSuresiDeposu(ref.watch(appDatabaseProvider)));

final ekranIzinProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(ekranSuresiKaynagiProvider).izinVarMi());

/// Dünün ve bugünün etütlerini ve son oturumları ölçüp kaydeder. İzin yoksa hiçbir şey
/// yapmaz. Hata uygulamayı bozmaz (yutulur). Uygulama öne gelince çağrılır.
final ekranSuresiniOlcProvider = Provider<Future<void> Function()>((ref) => () async {
      final kaynak = ref.read(ekranSuresiKaynagiProvider);
      if (!kaynak.destekleniyor) return;
      try {
        if (!await kaynak.izinVarMi()) return;
        final depo = ref.read(ekranSuresiDeposuProvider);
        final simdi = ref.read(clockProvider)();
        final araliklar = olcumAraliklari(
          takvim: await ref.read(takvimDeposuProvider).hepsi(),
          oturumlar: await depo.sonOturumlar(simdi),
          simdi: simdi,
        );
        for (final a in araliklar) {
          final l = await kaynak.kullanim(a.bas, a.bit);
          if (l == null) return; // izin bu arada kalktı
          await depo.kaydet(a, l);
        }
      } catch (_) {}
    });

/// Koç bağlamı için son 36 saatin ölçümleri (yoksa boş metin).
Future<String> kocEkranOzeti(Ref ref) async {
  final simdi = ref.read(clockProvider)();
  return ekranOzeti(await ref.read(ekranSuresiDeposuProvider).son(baslangic: simdi.subtract(const Duration(hours: 36))));
}
