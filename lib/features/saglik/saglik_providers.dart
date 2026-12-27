import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/di/core_providers.dart';
import 'data/health_connect_kaynagi.dart';
import 'data/saglik_deposu.dart';
import 'domain/saglik.dart';
import 'domain/saglik_kaynagi.dart';

final saglikKaynagiProvider = Provider<SaglikKaynagi>((ref) => isAndroid ? const HealthConnectKaynagi() : const OlcumsuzSaglik());

final saglikDeposuProvider = Provider<SaglikDeposu>((ref) => SaglikDeposu(
      ref.watch(appDatabaseProvider),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
    ));

class SaglikAyarNotifier extends AsyncNotifier<SaglikAyari> {
  @override
  Future<SaglikAyari> build() => ref.watch(saglikDeposuProvider).ayarOku();

  Future<void> guncelle(SaglikAyari a) async {
    await ref.read(saglikDeposuProvider).ayarYaz(a);
    state = AsyncData(a);
  }
}

final saglikAyarProvider = AsyncNotifierProvider<SaglikAyarNotifier, SaglikAyari>(SaglikAyarNotifier.new);

final saglikDurumProvider = FutureProvider.autoDispose<SaglikKaynakDurumu>((ref) => ref.watch(saglikKaynagiProvider).durum());

final saglikGunleriProvider = StreamProvider.autoDispose<List<SaglikGunu>>((ref) => ref.watch(saglikDeposuProvider).izle());

/// Health Connect'ten son iki haftayı alır. Yalnız ayarı açık ve izni verilmiş türler okunur.
/// Uygulama öne gelince de çağrılır; hata uygulamayı bozmaz. Okunamadıysa false.
final saglikEsitleProvider = Provider<Future<bool> Function()>((ref) => () async {
      final kaynak = ref.read(saglikKaynagiProvider);
      if (!kaynak.destekleniyor) return false;
      try {
        final depo = ref.read(saglikDeposuProvider);
        final istenen = istenenTurler(await depo.ayarOku());
        if (istenen.isEmpty) return false;
        final turler = istenen.intersection((await kaynak.durum()).izinler);
        if (turler.isEmpty) return false;
        final simdi = ref.read(clockProvider)();
        final ilk = DateTime(simdi.year, simdi.month, simdi.day - 13);
        // İlk günün uykusu bir önceki akşam başlar.
        final o = await kaynak.oku(ilk.subtract(const Duration(hours: 12)), simdi, turler);
        if (o == null) return false;
        final bas = saglikGunAnahtari(ilk), bit = saglikGunAnahtari(simdi);
        await depo.connectYaz(
          [for (final g in saglikGunleri(uyku: o.uyku, adim: o.adim, egzersiz: o.egzersiz)) if (g.gun.compareTo(bas) >= 0 && g.gun.compareTo(bit) <= 0) g],
          bas: bas,
          bit: bit,
          uyku: turler.contains(SaglikTuru.uyku),
          adim: turler.contains(SaglikTuru.adim),
          egzersiz: turler.contains(SaglikTuru.egzersiz),
        );
        return true;
      } catch (_) {
        return false;
      }
    });
