import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' show AndroidScheduleMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/notifications/reminder_service.dart';
import 'package:kocum/features/alarm/alarm_providers.dart';
import 'package:kocum/features/alarm/alarm_servisi.dart';
import 'package:kocum/features/alarm/data/alarm_deposu.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';
import 'package:kocum/features/alarm/presentation/alarm_onay.dart';
import 'package:kocum/features/takvim/data/oturum_plani_deposu.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';

import '../koc/sahte_bildirim_eklentisi.dart';

final _simdi = DateTime(2026, 11, 30, 8); // Pazartesi
const _etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: haftaIci, baslangicDk: 19 * 60, bitisDk: 20 * 60);

Future<AppDatabase> _ac() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

class _Servis extends AlarmServisi {
  final kurulan = <List<AlarmCalisi>>[];
  @override
  Future<int> kur(List<AlarmCalisi> calislar, AlarmAyarlari a) async {
    kurulan.add(calislar);
    return calislar.length;
  }
}

void main() {
  List<AlarmCalisi> calis(List<Alarm> l, {AlarmAyarlari ayar = const AlarmAyarlari(), List<OturumPlani> plan = const [], int gun = 7}) =>
      alarmCalislari(alarmlar: l, takvim: const [_etut], planlar: plan, simdi: _simdi, ayar: ayar, gun: gun);

  group('ne zaman çalar', () {
    test('Evet denmemiş ya da kapatılmış alarm ÇALMAZ', () {
      expect(calis(const [Alarm(id: 'a', anahtar: 'etut:e')]), isEmpty);
      expect(calis(const [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.kapali)]), isEmpty);
    });

    test('etüt alarmı her günün saatinden 5 dk önce ve o günün işini söyler', () {
      const plan = OturumPlani(id: 'p', gun: '2026-12-01', baslangicDk: 1140, bitisDk: 1200, takvimId: 'e', ne: 'Türev testi 3');
      final l = calis(const [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.acik)], plan: const [plan]);
      expect(l, hasLength(5));
      expect((l[0].zaman, l[0].baslik), (DateTime(2026, 11, 30, 18, 55), '5 dakika sonra: Akşam etüdü'));
      expect(l[1].metin, 'Türev testi 3');
      expect(l[1].bas, DateTime(2026, 12, 1, 19));
    });

    test('sonucu yazılmış saat ve susturulan günler çalmaz', () {
      const plan = OturumPlani(id: 'p', gun: '2026-11-30', baslangicDk: 1140, bitisDk: 1200, takvimId: 'e', durum: PlanDurumu.tamam);
      const a = [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.acik)];
      expect(calis(a, plan: const [plan]).first.zaman.day, 1);
      expect(calis(a, ayar: AlarmAyarlari(susBitis: DateTime(2026, 12, 3))).first.zaman.day, 3);
    });

    test('kendi saati olan alarm: tek sefer ve haftalık; aynı dakika bir kez çalar', () {
      final l = calis([
        Alarm(id: 't', zaman: DateTime(2026, 11, 30, 9), metin: 'Kalk', durum: AlarmDurumu.acik),
        const Alarm(id: 'h', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik),
        const Alarm(id: 's', gunler: 2, dk: 7 * 60, durum: AlarmDurumu.acik, ses: 'kocum_gong'),
      ]);
      expect([for (final c in l) (c.zaman, c.metin)], [(DateTime(2026, 11, 30, 9), 'Kalk'), (DateTime(2026, 12, 1, 7), '07:00')]);
      expect([for (final c in l) c.ses], [sesYok, 'kocum_gong']);
    });
  });

  test('hatırlatma bildirimi: alarmı açık olan saatte gelmez; ne yapılacağını yazar', () {
    final saatler = calismaSaatleri(const [_etut], const [OturumPlani(id: 'p', gun: '2026-11-30', baslangicDk: 1140, bitisDk: 1200, takvimId: 'e', ne: 'Optik')], _simdi, gunSayisi: 2);
    List<(DateTime, String, String)> h(List<Alarm> a, [AlarmAyarlari ayar = const AlarmAyarlari()]) => calismaHatirlatmalari(saatler: saatler, alarmlar: a, simdi: _simdi, ayar: ayar);
    expect(h(const []).first, (DateTime(2026, 11, 30, 18, 55), '5 dakika sonra: Akşam etüdü', 'Optik'));
    expect(h(const []), hasLength(2));
    expect(h(const [Alarm(id: 'a', anahtar: 'etut:e')]), hasLength(2), reason: 'onaylanmamış alarm bildirimin yerine geçmez');
    expect(h(const [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.acik)]), isEmpty);
    expect(h(const [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.acik)], AlarmAyarlari(susBitis: DateTime(2026, 12, 9))), hasLength(2), reason: 'alarm susunca bildirim kalır');
    expect(h(const [], const AlarmAyarlari(hatirlat: false)), isEmpty);
  });

  test('ayar JSON gidiş geliş, bozuksa varsayılan', () {
    final a = AlarmAyarlari(dersAcik: false, ses: 'kocum_zil', titresim: false, flas: false, sessizdeCal: true, onceDk: 10, sureSn: 60, susBitis: _simdi, hatirlat: false, odevDk: 1000);
    final b = AlarmAyarlari.ayristir(a.toJson());
    expect((b.dersAcik, b.ses, b.titresim, b.flas, b.sessizdeCal, b.onceDk, b.sureSn, b.susBitis, b.hatirlat, b.odevDk), (false, 'kocum_zil', false, false, true, 10, 60, _simdi, false, 1000));
    expect(AlarmAyarlari.ayristir('{bozuk').onceDk, 5);
    expect(AlarmAyarlari.ayristir('[]').ses, sesYok);
    // 10.5 robot sesini kendiliğinden seçiyordu: güncelleyende de ses seçilmeden gelir, öbür ayarlar kalır.
    final eski = AlarmAyarlari.ayristir('{"ses":"kocum_robot_otur","titresim":true,"sesli":true,"once":10}');
    expect((eski.ses, eski.onceDk, eski.flas, eski.dersAcik), (sesYok, 10, true, true));
    // Öğrencinin 10.5'te kendi seçtiği başka ses kalır; sesi kapattıysa kapalı kalır.
    expect(AlarmAyarlari.ayristir('{"ses":"kocum_zil","sesli":true}').ses, 'kocum_zil');
    expect(AlarmAyarlari.ayristir('{"ses":"kocum_zil","sesli":false}').ses, sesYok);
  });

  group('türler ve sesler', () {
    test('uyanma alarmı uzun sürer, kendi sesini ya da varsayılan uyanma alarmınınkini alır; hiçbirinin sesi kendiliğinden yoktur', () {
      const uyanma = Alarm(id: 'u', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, tur: AlarmTuru.uyanma);
      const varsayilan = Alarm(id: uyanmaAlarmId, durum: AlarmDurumu.kapali, tur: AlarmTuru.uyanma, ses: 'dosya:alarm_sesleri/a.mp3');
      const ders = Alarm(id: 'd', anahtar: 'etut:e', durum: AlarmDurumu.acik);
      expect([for (final c in calis(const [uyanma, ders], gun: 1)) (c.baslik, c.ses, c.sureSn)], [('Uyanma alarmı', sesYok, uyanmaSureSn), ('5 dakika sonra: Akşam etüdü', sesYok, 45)]);
      final l = calis(const [uyanma, varsayilan, ders], ayar: const AlarmAyarlari(ses: 'kocum_zil'), gun: 1);
      expect([for (final c in l) c.ses], ['dosya:alarm_sesleri/a.mp3', 'kocum_zil']);
    });

    test('aynı dakikada uyanma alarmı ders alarmına yenilmez', () {
      final l = calis(const [
        Alarm(id: 'a', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, ses: 'kocum_zil'),
        Alarm(id: 'u', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, tur: AlarmTuru.uyanma),
      ], gun: 1);
      expect(l.single.alarmId, 'u');
    });

    test('aynı dakikada: kazananın sesi yoksa öbürününkiyle çalar; oturum sürerken susan ders saati öbürünü yutmaz', () {
      final l = calis(const [
        Alarm(id: 'u', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, tur: AlarmTuru.uyanma),
        Alarm(id: 'a', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, ses: 'kocum_zil'),
        Alarm(id: 'e', anahtar: 'etut:e', durum: AlarmDurumu.acik, ses: 'kocum_gong'),
        Alarm(id: 'd', gunler: 1, dk: 18 * 60 + 55, durum: AlarmDurumu.acik),
      ], gun: 1);
      expect([for (final c in l) (c.alarmId, c.ses, c.bas)], [('u', 'kocum_zil', null), ('d', 'kocum_gong', null)]);
    });

    test('ders alarmı kapalıysa çalışma saatinde alarm çalmaz, bildirim gelir; uyanma alarmı çalar', () {
      const ayar = AlarmAyarlari(dersAcik: false);
      const l = [Alarm(id: 'a', anahtar: 'etut:e', durum: AlarmDurumu.acik), Alarm(id: 'u', gunler: 1, dk: 9 * 60, durum: AlarmDurumu.acik, tur: AlarmTuru.uyanma)];
      expect([for (final c in calis(l, ayar: ayar)) c.alarmId], ['u']);
      final saatler = calismaSaatleri(const [_etut], const [], _simdi, gunSayisi: 1);
      expect(calismaHatirlatmalari(saatler: saatler, alarmlar: l, simdi: _simdi, ayar: ayar), hasLength(1));
    });

    test('ses anahtarı: bilinmeyen sessizdir, dosya adıyla görünür', () {
      expect([sesCoz('kocum_gong'), sesCoz('dosya:x/a.mp3'), sesCoz('silinmis_ses'), sesCoz(null)], ['kocum_gong', 'dosya:x/a.mp3', sesYok, sesYok]);
      expect(sesAdi('dosya:x/a.mp3', const [(yol: 'x/a.mp3', ad: 'Şarkım.mp3')]), 'Şarkım.mp3');
      expect(sesAdi('dosya:x/yok.mp3', const []), 'Dosya bulunamadı');
    });

    test('ilk açılışta yalnız uyanma alarmı satırı vardır: kapalı ve sessiz; ikinci kez eklenmez, seçimi ezilmez', () async {
      final d = AlarmDeposu(await _ac(), clock: () => _simdi);
      await d.varsayilaniKur();
      final a = (await d.hepsi()).single;
      expect((a.id, a.tur, a.durum, a.ses, a.dk), (uyanmaAlarmId, AlarmTuru.uyanma, AlarmDurumu.kapali, null, 420));
      await d.saatYaz(a.id, gunler: haftaIci, dk: 390);
      await d.guncelle(a.id, durum: AlarmDurumu.acik);
      await d.varsayilaniKur();
      expect(((await d.hepsi()).single.dk, (await d.hepsi()).single.durum), (390, AlarmDurumu.acik));
    });

    test('bir kez için kurulan varsayılan uyanma alarmı çalınca silinmez, kapanır', () async {
      final db = await _ac();
      final d = AlarmDeposu(db, clock: () => _simdi);
      await d.varsayilaniKur();
      await d.saatYaz(uyanmaAlarmId, zaman: _simdi.add(const Duration(hours: 1)));
      await d.guncelle(uyanmaAlarmId, durum: AlarmDurumu.acik);
      await AlarmDeposu(db, clock: () => _simdi.add(const Duration(days: 1))).temizle(gecerli: const {});
      final a = (await d.hepsi()).single;
      expect((a.durum, a.zaman, a.gunler), (AlarmDurumu.kapali, null, haftaIci));
    });

    test('eklenen ses dosyası listelenir; silinince onu kullanan alarm ve ders alarmı sessize döner', () async {
      final d = AlarmDeposu(await _ac(), clock: () => _simdi);
      await d.sesEkle((yol: 'alarm_sesleri/a.mp3', ad: 'Şarkım.mp3'));
      final id = await d.ekle(gunler: 1, dk: 420, ses: 'dosya:alarm_sesleri/a.mp3');
      await d.ayarYaz(const AlarmAyarlari(ses: 'dosya:alarm_sesleri/a.mp3'));
      expect((await d.sesler()).single.ad, 'Şarkım.mp3');
      await d.sesSil('alarm_sesleri/a.mp3');
      expect(await d.sesler(), isEmpty);
      expect((await d.hepsi()).firstWhere((a) => a.id == id).ses, sesYok);
      expect((await d.ayarOku()).ses, sesYok);
    });
  });

  group('hazırlama ve cevap', () {
    test('yeni çalışma saatinin alarmı bekler; Evet açar; ikinci kez hazırlanmaz', () async {
      final d = AlarmDeposu(await _ac(), clock: () => _simdi);
      final saatler = calismaSaatleri(const [_etut], const [], _simdi, gunSayisi: 7);
      expect(await d.hazirla(saatler), 1);
      expect((await d.hepsi()).single.durum, AlarmDurumu.bekliyor);
      expect(await d.hazirla(saatler), 0);
      await d.cevapla(await d.hepsi(), true);
      expect((await d.hepsi()).single.durum, AlarmDurumu.acik);
      expect(await d.hazirla(saatler), 0);
    });

    test('Hayır siler ve aynı saat için yeniden hazırlanmaz', () async {
      final d = AlarmDeposu(await _ac(), clock: () => _simdi);
      final saatler = calismaSaatleri(const [_etut], const [], _simdi, gunSayisi: 7);
      await d.hazirla(saatler);
      await d.cevapla(await d.hepsi(), false);
      expect(await d.hepsi(), isEmpty);
      expect(await d.hazirla(saatler), 0);
      expect(await d.hayirlar(), {'etut:e'});
    });

    test('geçmiş saate alarm kurulmaz; saati geçmiş ve takvimden silinmiş alarm temizlenir', () async {
      final db = await _ac();
      final d = AlarmDeposu(db, clock: () => _simdi);
      expect(() => d.ekle(zaman: _simdi.subtract(const Duration(minutes: 1))), throwsArgumentError);
      expect(() => d.ekle(), throwsArgumentError);
      await d.ekle(anahtar: 'etut:yok');
      await d.ekle(anahtar: 'etut:e');
      final sonra = AlarmDeposu(db, clock: () => _simdi.add(const Duration(days: 3)));
      await d.ekle(zaman: _simdi.add(const Duration(hours: 1)));
      await sonra.temizle(gecerli: {'etut:e'});
      expect([for (final a in await d.hepsi()) a.anahtar], ['etut:e']);
    });
  });

  testWidgets('küçük menü: bir planın bütün alarmları tek Evet ile açılır ve kurulur', (t) async {
    late AppDatabase db;
    final servis = _Servis();
    await t.runAsync(() async {
      db = await _ac();
      final k = TakvimDeposu(db, clock: () => _simdi);
      await k.ekle(tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: haftaIci, baslangicDk: 1140, bitisDk: 1200);
      await OturumPlaniDeposu(db, clock: () => _simdi).yaz(gun: '2026-12-05', baslangicDk: 600, bitisDk: 660, ne: 'Deneme');
    });
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _simdi),
      alarmAktifProvider.overrideWithValue(true),
      alarmServisiProvider.overrideWithValue(servis),
    ]);
    addTearDown(c.dispose);
    await t.runAsync(() => c.read(alarmlariKurProvider)());
    expect(servis.kurulan.last, isEmpty, reason: 'cevap gelmeden hiçbir alarm kurulmaz');
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: Scaffold(body: AlarmOnayCubugu()))));
    Future<void> otur() async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await t.pump();
      }
    }

    await otur();
    expect(find.textContaining('2 alarm'), findsOneWidget);
    await t.tap(find.byKey(const Key('alarm-evet')));
    await otur();
    expect(find.byKey(const Key('alarm-onay')), findsNothing);
    expect(servis.kurulan.last.map((x) => x.zaman), containsAll([DateTime(2026, 11, 30, 18, 55), DateTime(2026, 12, 5, 9, 55)]));
    await t.pumpWidget(const SizedBox());
  });

  group('telefon ayarları', () {
    test('her şey açıksa madde yok; kapalı bildirim önce gelir', () {
      expect(saglikMaddeleri(const BildirimSagligi()), isEmpty);
      final l = saglikMaddeleri(const BildirimSagligi(bildirim: false, tamZaman: false, pilSerbest: false, tamEkran: false, alarmSesi: 0), alarmVar: true);
      expect([for (final m in l) m.tur], ['bildirim', 'tamZaman', 'pil', 'tamEkran', 'ses']);
      expect(l.first.onemli, isTrue);
      expect([for (final m in saglikMaddeleri(const BildirimSagligi(tamEkran: false, alarmSesi: 0))) m.tur], isEmpty, reason: 'alarm yoksa alarm ayarı sorulmaz');
    });

    test('kanal cevabı eksik ya da bozuksa düşmez', () {
      final s = BildirimSagligi.coz({'bildirim': false, 'kapaliKanallar': ['Alarmlar'], 'kayit': '[{"zaman":1,"baslik":"a","ne":"çaldı"}]'});
      expect((s.bildirim, s.kapaliKanallar.single, s.kayit.single.ne), (false, 'Alarmlar', 'çaldı'));
      expect(BildirimSagligi.coz({'kayit': '{bozuk'}).kayit, isEmpty);
      expect(ureticiNotu('Xiaomi'), isNotNull);
      expect(ureticiNotu('Google'), isNull);
    });
  });

  test('hatırlatmalar: iki tür birbirini silmez, eski 5300 numaraları temizlenir', () async {
    final p = SahteBildirimEklentisi();
    final r = ReminderService(p);
    final yarin = DateTime.now().add(const Duration(days: 1));
    p.bekleyen[5301] = Z(5301, 'eski', yarin, 'x', AndroidScheduleMode.inexactAllowWhileIdle, null);
    await r.topluKur(ReminderService.yapilacakIlkId, [(yarin, 'Ödev', 'a'), (DateTime(2020), 'geçmiş', 'x')], git: '/yapilacaklar');
    await r.topluKur(ReminderService.calismaIlkId, [(yarin, 'Etüt', 'b')], git: '/');
    await r.topluKur(ReminderService.yapilacakIlkId, [(yarin, 'Ödev', 'c')], git: '/yapilacaklar');
    expect(p.bekleyen.keys.toSet(), {5400, 5500});
    expect((p.bekleyen[5400]!.body, p.bekleyen[5400]!.yuk), ('c', 'git:/yapilacaklar'));
  });
}
