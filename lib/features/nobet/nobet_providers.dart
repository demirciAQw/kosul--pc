import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';
import '../../core/utils/is_sirasi.dart';
import '../koc/koc_providers.dart';
import '../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;
import '../takvim/takvim_providers.dart';
import '../yapilacaklar/yapilacak_providers.dart';
import 'data/anlasma_deposu.dart';
import 'domain/anlasma.dart';
import 'domain/nobet.dart';
import 'nobet_servisi.dart';

final nobetServisiProvider = Provider<NobetServisi>((ref) => const NobetServisi());

/// Yalnız Android'de kurulur. Testte geçersiz kılınabilir.
final nobetAktifProvider = Provider<bool>((ref) => isAndroid);

/// Nöbet ayarı `app_meta` `nobet.ayar` anahtarında (yedekle gelir, eşitlenmez).
class NobetAyariNotifier extends AsyncNotifier<NobetAyari> {
  static const anahtar = 'nobet.ayar';

  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  Future<NobetAyari> build() async {
    final db = ref.watch(appDatabaseProvider);
    return NobetAyari.coz((await (db.select(db.appMeta)..where((m) => m.metaKey.equals(anahtar))).getSingleOrNull())?.metaValue);
  }

  Future<void> guncelle(NobetAyari a) async {
    await _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: anahtar, metaValue: a.toJson()));
    // Nöbet kapanınca onu açan ilk anlaşma da biter.
    if (!a.acik) await ref.read(anlasmaDeposuProvider).bitir(ilkAnlasmaId);
    state = AsyncData(a);
    await ref.read(nobetiKurProvider)();
  }
}

final nobetAyariProvider = AsyncNotifierProvider<NobetAyariNotifier, NobetAyari>(NobetAyariNotifier.new);

final nobetDurumuProvider = FutureProvider.autoDispose<NobetDurumu>((ref) => ref.watch(nobetServisiProvider).durum());

/// Önümüzdeki günlerin nöbetini telefona kurar. Uygulama açılınca, kapanırken ve ödev, takvim ya da
/// çalışma saati değişince çağrılır; ödev işaretlenince uyarı böyle hemen durur.
final nobetiKurProvider = Provider<Future<void> Function()>((ref) {
  final sira = IsSirasi();
  return () => sira.ekle(() async {
        if (!ref.read(nobetAktifProvider)) return;
        final ayar = await ref.read(nobetAyariProvider.future);
        final simdi = ref.read(clockProvider)();
        await ref.read(nobetServisiProvider).kur(
              nobetPencereleri(
                ayar: ayar,
                mesaj: await ref.read(kocMesajAyarlariProvider.future),
                takvim: await ref.read(takvimDeposuProvider).hepsi(),
                planlar: await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(simdi)),
                yapilacaklar: await ref.read(yapilacakDeposuProvider).hepsi(),
                simdi: simdi,
                gunSayisi: 7,
              ),
              ayar,
            );
      });
});

final anlasmaDeposuProvider = Provider((ref) => AnlasmaDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));
final anlasmalarProvider = StreamProvider<List<Anlasma>>((ref) => ref.watch(anlasmaDeposuProvider).izle());

/// İlk el sıkışma soruldu mu. Yedekten geri yüklenen eski veritabanında bu kayıt yoktur; o zaman
/// bir kez daha sorulur.
class IlkAnlasmaNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.watch(anlasmaDeposuProvider).ilkSoruldu();

  /// [kabul]: el sıkışıldı. Nöbet yalnız o zaman açılır.
  Future<void> cevapla(bool kabul) async {
    // İlk okuma sürerken yazılan durumu ezmesin.
    await future;
    state = const AsyncData(true);
    await ref.read(anlasmaDeposuProvider).ilkCevap(kabul);
    if (kabul) {
      final a = await ref.read(nobetAyariProvider.future);
      await ref.read(nobetAyariProvider.notifier).guncelle(a.copyWith(acik: true));
    }
  }
}

final ilkAnlasmaProvider = AsyncNotifierProvider<IlkAnlasmaNotifier, bool>(IlkAnlasmaNotifier.new);
