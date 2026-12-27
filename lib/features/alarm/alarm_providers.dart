import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';
import '../../core/utils/is_sirasi.dart';
import '../koc/koc_providers.dart';
import '../takvim/domain/calisma_saatleri.dart';
import '../takvim/domain/takvim.dart';
import '../takvim/takvim_providers.dart';
import 'alarm_servisi.dart';
import 'data/alarm_deposu.dart';
import 'domain/alarm.dart';

final alarmDeposuProvider = Provider((ref) => AlarmDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));
final alarmlarProvider = StreamProvider<List<Alarm>>((ref) => ref.watch(alarmDeposuProvider).izle());
final alarmServisiProvider = Provider<AlarmServisi>((ref) => const AlarmServisi());

/// Alarm yalnız Android'de kurulur. Testte geçersiz kılınabilir.
final alarmAktifProvider = Provider<bool>((ref) => isAndroid);

class AlarmAyarlariNotifier extends AsyncNotifier<AlarmAyarlari> {
  @override
  Future<AlarmAyarlari> build() => ref.watch(alarmDeposuProvider).ayarOku();

  Future<void> guncelle(AlarmAyarlari a) async {
    await ref.read(alarmDeposuProvider).ayarYaz(a);
    state = AsyncData(a);
    await ref.read(alarmlariKurProvider)();
  }
}

final alarmAyarlariProvider = AsyncNotifierProvider<AlarmAyarlariNotifier, AlarmAyarlari>(AlarmAyarlariNotifier.new);

/// Telefonun bildirim durumu; Android dışında ya da kanal yoksa null.
final bildirimSagligiProvider = FutureProvider.autoDispose<BildirimSagligi?>(
    (ref) => ref.watch(alarmAktifProvider) ? ref.watch(alarmServisiProvider).durum() : Future.value());

/// Önümüzdeki 14 günün çalışma saatleri (geçmişteki bugünküler dahil).
Future<List<CalismaSaati>> _saatler(Ref ref, List<TakvimKalemi> takvim) async {
  final simdi = ref.read(clockProvider)();
  final gun = DateTime(simdi.year, simdi.month, simdi.day);
  return calismaSaatleri(takvim, await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(gun)), gun, gunSayisi: 14);
}

/// Yeni çalışma saatlerinin alarmını HAZIRLAR (Evet'e kadar çalmaz), geçmişleri siler ve açık
/// alarmları telefona kurar.
final alarmlariKurProvider = Provider<Future<void> Function()>((ref) {
    final sira = IsSirasi();
    return () => sira.ekle(() async {
      if (!ref.read(alarmAktifProvider)) return;
      final depo = ref.read(alarmDeposuProvider);
      final simdi = ref.read(clockProvider)();
      final takvim = await ref.read(takvimDeposuProvider).hepsi();
      final saatler = await _saatler(ref, takvim);
      final planlar = await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(simdi));
      await depo.temizle(gecerli: {
        for (final k in takvim) if (k.tur == TakvimTuru.etut) 'etut:${k.id}',
        for (final p in planlar) if (p.takvimId == null) 'plan:${p.id}',
      });
      await depo.hazirla(saatler);
      final ayar = await depo.ayarOku();
      await ref.read(alarmServisiProvider).kur(alarmCalislari(alarmlar: await depo.hepsi(), takvim: takvim, planlar: planlar, simdi: simdi, ayar: ayar), ayar);
    });
    });

/// Evet/Hayır bekleyen alarmlar ve kısa tarifleri.
final bekleyenAlarmlarProvider = Provider<List<({Alarm alarm, String metin})>>((ref) {
  final takvim = ref.watch(takvimProvider).value;
  final planlar = ref.watch(oturumPlanlariProvider).value;
  if (takvim == null || planlar == null) return const [];
  return [
    for (final a in ref.watch(alarmlarProvider).value ?? const <Alarm>[])
      if (a.durum == AlarmDurumu.bekliyor)
        if (alarmMetni(a, takvim, planlar) case final m?) (alarm: a, metin: m),
  ];
});

/// Bildirim iznini bir kez ister (Android en çok iki kez sormaya izin verir). İzin verilince
/// hatırlatmalar hemen kurulur.
final bildirimIzniniIsteProvider = Provider<Future<void> Function()>((ref) => () async {
      final db = ref.read(appDatabaseProvider);
      const anahtar = 'bildirim.izin_soruldu';
      try {
        if (await (db.select(db.appMeta)..where((m) => m.metaKey.equals(anahtar))).getSingleOrNull() != null) return;
        await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: anahtar, metaValue: '1'));
        final servis = ref.read(kocBildirimServisiProvider);
        if (await servis.izinVar()) return;
        if (await servis.izinIste()) await ref.read(kocYenidenPlanlaProvider)();
        ref.invalidate(bildirimSagligiProvider);
      } catch (_) {}
    });
