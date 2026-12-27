import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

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
final alarmSesleriProvider = StreamProvider<List<AlarmSesDosyasi>>((ref) => ref.watch(alarmDeposuProvider).sesleriIzle());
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

/// Kendi ses dosyası olan çalışta göreli yol telefonun okuyacağı tam yola çevrilir.
AlarmCalisi alarmDosyaYolu(T Function<T>(ProviderListenable<T>) oku, AlarmCalisi c) =>
    c.ses.startsWith(dosyaOnEki) ? c.sesle('$dosyaOnEki${oku(mediaStorageProvider).resolve(c.ses.substring(dosyaOnEki.length)).path}') : c;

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
      await depo.varsayilaniKur();
      await depo.temizle(gecerli: {
        for (final k in takvim) if (k.tur == TakvimTuru.etut) 'etut:${k.id}',
        for (final p in planlar) if (p.takvimId == null) 'plan:${p.id}',
      });
      final ayar = await depo.ayarOku();
      if (ayar.dersAcik) await depo.hazirla(saatler);
      final calislar = alarmCalislari(alarmlar: await depo.hepsi(), takvim: takvim, planlar: planlar, simdi: simdi, ayar: ayar);
      await ref.read(alarmServisiProvider).kur([for (final c in calislar) alarmDosyaYolu(ref.read, c)], ayar);
    });
    });

/// Evet/Hayır bekleyen alarmlar ve kısa tarifleri.
final bekleyenAlarmlarProvider = Provider<List<({Alarm alarm, String metin})>>((ref) {
  final takvim = ref.watch(takvimProvider).value;
  final planlar = ref.watch(oturumPlanlariProvider).value;
  if (takvim == null || planlar == null) return const [];
  final dersAcik = ref.watch(alarmAyarlariProvider).value?.dersAcik ?? true;
  return [
    for (final a in ref.watch(alarmlarProvider).value ?? const <Alarm>[])
      if (a.durum == AlarmDurumu.bekliyor && (a.anahtar == null || dersAcik))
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
