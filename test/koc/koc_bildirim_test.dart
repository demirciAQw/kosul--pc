
import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/notifications/notifications_init.dart';
import 'package:kocum/core/notifications/reminder_service.dart';
import 'package:kocum/core/notifications/session_chronometer.dart';
import 'package:kocum/features/koc/data/koc_bildirim_deposu.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_mesaj_girdi_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';
import 'package:kocum/features/koc/koc_bildirim_servisi.dart';
import 'package:timezone/timezone.dart' as tz;

import 'sahte_bildirim_eklentisi.dart';

// 2026-11-30 Pazartesi 08:00 (yerel).
final _simdi = DateTime(2026, 11, 30, 8);

Future<AppDatabase> _open() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

Future<void> _anlik(AppDatabase d, String id, DateTime t, {String kind = 'anlik'}) => d
    .into(d.anlikNotes)
    .insert(AnlikNotesCompanion.insert(id: id, createdAt: t, updatedAt: t, body: 'x', kind: Value(kind), searchText: const Value('x')));

class _Kurulum {
  _Kurulum(this.db, this.plugin, this.ayar);
  final AppDatabase db;
  final SahteBildirimEklentisi plugin;
  KocMesajAyarlari ayar;
  DateTime simdi = _simdi;

  late final bildirimler = KocBildirimDeposu(db, clock: () => simdi);
  late final sohbet = KocSohbetDeposu(db, clock: () => simdi);
  late final servis = KocBildirimServisi(
    plugin: plugin,
    bildirimler: bildirimler,
    girdiOkuyucu: KocMesajGirdiOkuyucu(db, bildirimler),
    sohbet: sohbet,
    ayarOku: () async => ayar,
    clock: () => simdi,
  );
}

Future<_Kurulum> _kur({KocMesajAyarlari ayar = const KocMesajAyarlari(), bool izin = true}) async {
  final db = await _open();
  // 3 gündür Anlık yok: normal sıklıkta yarın ve bugün 13:00 mesajı çıkar.
  await _anlik(db, 'a0', _simdi.subtract(const Duration(hours: 72)));
  return _Kurulum(db, SahteBildirimEklentisi(izin: izin), ayar);
}

void main() {
  group('tek bildirim kurulumu', () {
    test('hatırlatıcı, kronometre ve koç servisi aynı eklentide TEK initialize çağırır', () async {
      final p = SahteBildirimEklentisi();
      final r = ReminderService(p);
      final c = SessionChronometer(p);
      final db = await _open();
      final b = KocBildirimDeposu(db);
      final k = KocBildirimServisi(plugin: p, bildirimler: b, girdiOkuyucu: KocMesajGirdiOkuyucu(db, b), sohbet: KocSohbetDeposu(db), ayarOku: () async => const KocMesajAyarlari());
      await Future.wait([r.init(), c.init(), k.init()]);
      await r.init();
      expect(p.olaylar.where((o) => o == 'init'), hasLength(1));
    });

    test('dokunma akışı yükü verir; boş yük yok sayılır', () async {
      final p = SahteBildirimEklentisi();
      await initNotificationsOnce(p);
      final alinan = <String>[];
      final abone = notificationTaps.listen(alinan.add);
      addTearDown(abone.cancel);
      p.dokunma!(const NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: 'koc:abc'));
      p.dokunma!(const NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification));
      await Future<void>.delayed(Duration.zero);
      expect(alinan, ['koc:abc']);
    });

    test('aynı bildirim kimliği oturumda ikinci kez yönlendirmez', () {
      final f = KocYukSuzgeci();
      expect(f.yeniKimlik('koc:k1'), 'k1');
      expect(f.yeniKimlik('koc:k1'), isNull);
      expect(f.yeniKimlik('koc:k2'), 'k2');
      expect(f.yeniKimlik('baska'), isNull);
      expect(f.yeniKimlik(null), isNull);
    });

    test('soğuk başlangıç yükü: bildirimle açıldıysa yük, değilse null', () async {
      final p = SahteBildirimEklentisi();
      expect(await launchPayload(p), isNull);
      p.acilis = const NotificationAppLaunchDetails(true, notificationResponse: NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: 'koc:k1'));
      expect(await launchPayload(p), 'koc:k1');
      expect(KocBildirimServisi.yuktenKimlik('koc:k1'), 'k1');
      expect(KocBildirimServisi.yuktenKimlik('baska:k1'), isNull);
      expect(KocBildirimServisi.yuktenKimlik('koc:'), isNull);
      expect(KocBildirimServisi.yuktenKimlik(null), isNull);
    });
  });

  group('yeniden planlama', () {
    test('önce 5200–5209 iptal, sonra inexactAllowWhileIdle ve koc:<id> yükü ile kurulur', () async {
      final k = await _kur();
      final plan = await k.servis.yenidenPlanla();
      expect(plan.map((m) => m.zaman), [DateTime(2026, 11, 30, 13), DateTime(2026, 12, 1, 13)]);
      final olaylar = k.plugin.olaylar.where((o) => o != 'init').toList();
      expect(olaylar, ['zoned:5200', 'zoned:5201']); // bekleyen yok: iptal yok
      final satirlar = await k.bildirimler.sonGunler();
      expect(satirlar.map((s) => (s.no, s.durum, s.sablon)), [(5200, 'planli', 'anlik_yok'), (5201, 'planli', 'anlik_yok')]);
      for (var i = 0; i < 2; i++) {
        final z = k.plugin.zamanli[i];
        expect(z.mod, AndroidScheduleMode.inexactAllowWhileIdle);
        expect(z.kanal, 'kocum_koc');
        expect(z.yuk, 'koc:${satirlar[i].id}');
        expect(z.body, '${3 + i} gündür konuşmadık; bu günlerde neler yaptın?');
        expect(z.zaman, tz.TZDateTime.from(plan[i].zaman, tz.UTC));
      }
    });

    test('yatma mesajı ayrı, sessiz kanalda', () async {
      final k = await _kur(ayar: const KocMesajAyarlari(yatma: 22 * 60 + 30));
      await k.servis.yenidenPlanla();
      final yatma = k.plugin.zamanli.where((z) => z.body == yatmaMetni).toList();
      expect(yatma, isNotEmpty);
      expect(yatma.every((z) => z.kanal == 'kocum_koc_yatma'), isTrue);
      expect(k.plugin.zamanli.where((z) => z.body != yatmaMetni).every((z) => z.kanal == 'kocum_koc'), isTrue);
    });

    test('yeniden planlamada eski plan iptal olur, çift kayıt kalmaz', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla();
      await k.servis.yenidenPlanla();
      final satirlar = await k.bildirimler.sonGunler();
      expect(satirlar.where((s) => s.durum == 'planli'), hasLength(2));
      expect(satirlar.where((s) => s.durum == 'iptal'), hasLength(2));
      expect(k.plugin.olaylar.where((o) => o == 'cancel:5200'), hasLength(1));
      expect(k.plugin.bekleyen.keys.toSet(), {5202, 5203}); // numaralar döngüsel ilerler
    });

    test('bildirim izni kapalıysa planlama yok (yalnız iptal)', () async {
      final k = await _kur(izin: false);
      expect(await k.servis.yenidenPlanla(), isEmpty);
      expect(k.plugin.zamanli, isEmpty);
      expect(await k.bildirimler.sonGunler(), isEmpty);
    });

    test('ayar kapalıysa planlama yok ve eski planlı satırlar iptal olur', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla();
      k.ayar = k.ayar.copyWith(acik: false);
      expect(await k.servis.yenidenPlanla(), isEmpty);
      expect((await k.bildirimler.sonGunler()).where((s) => s.durum == 'planli'), isEmpty);
      expect(k.plugin.zamanli, hasLength(2)); // yeni kurulum olmadı
    });

    test('3 gün sus: plan boş', () async {
      final k = await _kur();
      k.ayar = k.ayar.ucGunSus(_simdi);
      expect(await k.servis.yenidenPlanla(), isEmpty);
      expect(k.plugin.zamanli, isEmpty);
    });

    test('zamanı geçmiş planlı satır gönderilmiş sayılır ve sonraki planı kısıtlar (cevapsız)', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla(); // bugün 13:00 ve yarın 13:00
      k.simdi = DateTime(2026, 11, 30, 14);
      final plan = await k.servis.yenidenPlanla();
      final satirlar = await k.bildirimler.sonGunler();
      expect(satirlar.where((s) => s.durum == 'gonderildi' && s.zaman == DateTime(2026, 11, 30, 13)), hasLength(1));
      // Bugün 13:00 cevapsız → bugün yeni soru yok; yarın 13:00 var.
      expect(plan.first.zaman, DateTime(2026, 12, 1, 13));
      expect(plan.where((m) => m.zaman.day == 30), isEmpty);
    });

    test('iç içe iki planlama: yalnız sonuncunun bildirimleri kurulu, çift planlı satır yok', () async {
      final k = await _kur();
      await Future.wait([k.servis.yenidenPlanla(), k.servis.yenidenPlanla(), k.servis.yenidenPlanla()]);
      expect(k.plugin.bekleyen, hasLength(2));
      expect((await k.bildirimler.sonGunler()).where((s) => s.durum == 'planli'), hasLength(2));
      expect({for (final z in k.plugin.bekleyen.values) z.yuk}, {for (final s in (await k.bildirimler.sonGunler()).where((s) => s.durum == 'planli')) 'koc:${s.id}'});
    });

    test('planlama sürerken "3 gün sus" gelirse kurulu bildirim kalmaz', () async {
      final k = await _kur();
      final a = k.servis.yenidenPlanla();
      k.ayar = k.ayar.ucGunSus(_simdi);
      final b = k.servis.yenidenPlanla();
      await Future.wait([a, b]);
      expect(k.plugin.bekleyen, isEmpty);
      expect((await k.bildirimler.sonGunler()).where((s) => s.durum == 'planli'), isEmpty);
    });

    test('zamanı gelmiş bekleyen bildirime dokunulmaz, satırı korunur; gelecektekiler iptal olur', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla(); // 5200 (bugün 13:00), 5201 (yarın 13:00)
      k.simdi = DateTime(2026, 11, 30, 13, 5); // 5200'ün zamanı geldi, sistem henüz göstermedi
      await k.servis.yenidenPlanla();
      expect(k.plugin.olaylar.where((o) => o == 'cancel:5200'), isEmpty);
      expect(k.plugin.olaylar.where((o) => o == 'cancel:5201'), hasLength(1));
      expect(k.plugin.bekleyen.containsKey(5200), isTrue);
      final satirlar = await k.bildirimler.sonGunler();
      final ilk = satirlar.firstWhere((s) => s.no == 5200);
      expect(ilk.durum, anyOf('planli', 'gonderildi')); // iptal DEĞİL
      expect(satirlar.firstWhere((s) => s.no == 5201).durum, 'iptal');
      // Yeni numaralar çakışmaz.
      expect(k.plugin.bekleyen.keys.toSet().length, k.plugin.bekleyen.length);
    });

    test('gösterilmiş bildirimin numarası hemen yeniden kullanılmaz (döngüsel)', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla();
      k.plugin.goster(5200);
      k.simdi = DateTime(2026, 11, 30, 13, 30);
      await k.servis.yenidenPlanla();
      final yeni = (await k.bildirimler.sonGunler()).where((s) => s.durum == 'planli').map((s) => s.no).toList();
      expect(yeni, isNotEmpty);
      expect(yeni, isNot(contains(5200)));
      expect(yeni, isNot(contains(5201)));
    });

    test('numaralar 5200–5209 içinde sarar', () async {
      final k = await _kur();
      for (var i = 0; i < 6; i++) {
        await k.servis.yenidenPlanla();
      }
      final nolar = (await k.bildirimler.sonGunler()).map((s) => s.no);
      expect(nolar.every((n) => n >= 5200 && n <= 5209), isTrue);
      expect(nolar.toSet().length, greaterThan(2));
    });

    test('14 günden eski iptal satırları silinir, yenileri ve gönderilenler kalır', () async {
      final k = await _kur();
      Future<void> ekle(String id, String durum, DateTime z) => k.db.customInsert(
          'INSERT INTO koc_bildirimler (id, bildirim_no, sablon, metin, zaman, durum) VALUES (?, 5200, ?, ?, ?, ?)',
          variables: [Variable.withString(id), Variable.withString('anlik_yok'), Variable.withString('x'), Variable.withInt(z.millisecondsSinceEpoch ~/ 1000), Variable.withString(durum)]);
      await ekle('eski-iptal', 'iptal', _simdi.subtract(const Duration(days: 20)));
      await ekle('yeni-iptal', 'iptal', _simdi.subtract(const Duration(days: 5)));
      await ekle('eski-gonderildi', 'gonderildi', _simdi.subtract(const Duration(days: 20)));
      await k.servis.yenidenPlanla();
      final ids = {for (final r in await k.db.customSelect('SELECT id FROM koc_bildirimler').get()) r.read<String>('id')};
      expect(ids, containsAll(['yeni-iptal', 'eski-gonderildi']));
      expect(ids, isNot(contains('eski-iptal')));
    });

    test('önizleme kurmaz', () async {
      final k = await _kur();
      expect(await k.servis.onizle(), hasLength(2));
      expect(k.plugin.zamanli, isEmpty);
      expect(await k.bildirimler.sonGunler(), isEmpty);
    });
  });

  group('dokunma ve cevap', () {
    Future<String> bildirimKur(_Kurulum k) async {
      await k.servis.yenidenPlanla();
      return (await k.bildirimler.sonGunler()).first.id;
    }

    test('dokunuldu: acildi yazılır, metin sohbete koç mesajı olarak TEK kez düşer', () async {
      final k = await _kur();
      final id = await bildirimKur(k);
      k.simdi = DateTime(2026, 11, 30, 13, 10);
      await k.servis.dokunuldu(id);
      await k.servis.dokunuldu(id);
      final satir = (await k.bildirimler.bul(id))!;
      expect(satir.acildi, DateTime(2026, 11, 30, 13, 10));
      final mesajlar = await k.sohbet.hepsi();
      expect(mesajlar, hasLength(1));
      expect((mesajlar.single.id, mesajlar.single.rol, mesajlar.single.kaynak), ('b-$id', 'koc', 'bildirim'));
      expect(mesajlar.single.metin, '3 gündür konuşmadık; bu günlerde neler yaptın?');
    });

    test('ikinci dokunuşta acildi ilk değerinde kalır', () async {
      final k = await _kur();
      final id = await bildirimKur(k);
      k.simdi = DateTime(2026, 11, 30, 13, 10);
      await k.servis.dokunuldu(id);
      k.simdi = DateTime(2026, 11, 30, 15);
      await k.servis.dokunuldu(id);
      expect((await k.bildirimler.bul(id))!.acildi, DateTime(2026, 11, 30, 13, 10));
    });

    test('bilinmeyen kimlik hiçbir şey yazmaz', () async {
      final k = await _kur();
      await k.servis.dokunuldu('yok');
      expect(await k.sohbet.hepsi(), isEmpty);
    });

    test('cevapIsle: bugünkü cevapsızlar cevaplandı olur; dünkü, gelecek ve iptal olmaz', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla();
      k.simdi = DateTime(2026, 11, 30, 14);
      await k.servis.cevapIsle(k.simdi);
      final bugun = (await k.bildirimler.sonGunler()).where((s) => s.zaman == DateTime(2026, 11, 30, 13)).single;
      expect((bugun.durum, bugun.cevaplandi), ('gonderildi', DateTime(2026, 11, 30, 14)));
      final yarin = (await k.bildirimler.sonGunler()).where((s) => s.zaman == DateTime(2026, 12, 1, 13)).single;
      expect(yarin.durum, 'planli');
      expect(yarin.cevaplandi, isNull);
    });

    test('cevapIsle dünkü gönderilmiş mesaja dokunmaz', () async {
      final k = await _kur();
      await k.bildirimler.planliEkle(
          no: 5200, mesaj: PlanlananMesaj(zaman: DateTime(2026, 11, 29, 19, 30), sablon: MesajSablonu.planEngel, metin: 'x', neden: 'plan_engel'));
      k.simdi = DateTime(2026, 11, 30, 9);
      await k.servis.cevapIsle(k.simdi);
      final s = (await k.bildirimler.sonGunler()).single;
      expect(s.durum, 'gonderildi');
      expect(s.cevaplandi, isNull);
    });

    test('cevap verilince aynı gün yeniden planlama yeni soru verebilir (cevaplandı kural girdisi)', () async {
      final k = await _kur();
      await k.servis.yenidenPlanla();
      k.simdi = DateTime(2026, 11, 30, 13, 30);
      await k.servis.cevapIsle(k.simdi);
      final g = await KocMesajGirdiOkuyucu(k.db, k.bildirimler).oku(simdi: k.simdi, ayar: k.ayar);
      expect(g.gecmis.where((r) => r.zaman == DateTime(2026, 11, 30, 13)).single.cevaplandi, isNotNull);
      expect(kocMesajKarari(g.copyWith(simdi: DateTime(2026, 11, 30, 19, 30))).varMi, isTrue);
    });
  });

  group('girdi okuyucu', () {
    test('son Anlık: uyku kayıtları ve gizli notlar sayılmaz', () async {
      final d = await _open();
      final b = KocBildirimDeposu(d);
      await _anlik(d, 'a1', DateTime(2026, 11, 25, 10));
      await _anlik(d, 'a2', DateTime(2026, 11, 29, 10)); // gizli
      await _anlik(d, 'u1', DateTime(2026, 11, 29, 23), kind: 'uyku_yattim');
      await KocGizliDeposu(d).ekle('anlik_notes', 'a2');
      final g = await KocMesajGirdiOkuyucu(d, b).oku(simdi: _simdi, ayar: const KocMesajAyarlari());
      expect(g.sonAnlik, DateTime(2026, 11, 25, 10));
      final bos = await _open();
      expect((await KocMesajGirdiOkuyucu(bos, KocBildirimDeposu(bos)).oku(simdi: _simdi, ayar: const KocMesajAyarlari())).sonAnlik, isNull);
    });

    test('bugünkü çalışma: biten + süren oturum; dünkü sayılmaz', () async {
      final d = await _open();
      final b = KocBildirimDeposu(d);
      final s = DateTime(2026, 11, 30, 19, 30);
      await d.into(d.studySessions).insert(StudySessionsCompanion.insert(id: 'o1', status: 'completed', startedAt: DateTime(2026, 11, 30, 9), endedAt: Value(DateTime(2026, 11, 30, 9, 45))));
      await d.into(d.studySessions).insert(StudySessionsCompanion.insert(id: 'o2', status: 'completed', startedAt: DateTime(2026, 11, 29, 9), endedAt: Value(DateTime(2026, 11, 29, 12))));
      await d.into(d.studySessions).insert(StudySessionsCompanion.insert(id: 'o3', status: 'running', startedAt: DateTime(2026, 11, 30, 19)));
      final g = await KocMesajGirdiOkuyucu(d, b).oku(simdi: s, ayar: const KocMesajAyarlari());
      expect(g.bugunCalismaDk, 45 + 30);
    });

    test('plan kalan görev: süren planın bitmemiş görevleri', () async {
      final d = await _open();
      final b = KocBildirimDeposu(d);
      await d.into(d.studyPlans).insert(StudyPlansCompanion.insert(id: 'p1', title: 'Kasım', startsOn: DateTime(2026, 11, 1), endsOn: DateTime(2026, 12, 20), createdAt: _simdi));
      await d.into(d.studyPlans).insert(StudyPlansCompanion.insert(id: 'p2', title: 'Eski', startsOn: DateTime(2026, 9, 1), endsOn: DateTime(2026, 10, 20), createdAt: _simdi));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't1', planId: 'p1', title: 'a', sortOrder: 0, isDone: const Value(true)));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't2', planId: 'p1', title: 'b', sortOrder: 1));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't3', planId: 'p1', title: 'c', sortOrder: 2));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't4', planId: 'p2', title: 'd', sortOrder: 0));
      final g = await KocMesajGirdiOkuyucu(d, b).oku(simdi: _simdi, ayar: const KocMesajAyarlari());
      expect(g.planKalan, 2);
    });

    test('dün gece uyku: sağlık günlüğü; yoksa Anlık yattım/kalktım', () async {
      final d = await _open();
      final b = KocBildirimDeposu(d);
      final o = KocMesajGirdiOkuyucu(d, b);
      expect((await o.oku(simdi: _simdi, ayar: const KocMesajAyarlari())).dunUykuDk, isNull);
      await _anlik(d, 'y', DateTime(2026, 11, 30, 1), kind: 'uyku_yattim');
      await _anlik(d, 'k', DateTime(2026, 11, 30, 6), kind: 'uyku_kalktim');
      expect((await o.oku(simdi: _simdi, ayar: const KocMesajAyarlari())).dunUykuDk, 300);
      await d.into(d.saglikGunluk).insert(SaglikGunlukCompanion.insert(id: 'sg', gun: '2026-11-30', kaynak: 'manuel', createdAt: _simdi, updatedAt: _simdi, uykuToplamDk: const Value(280)));
      expect((await o.oku(simdi: _simdi, ayar: const KocMesajAyarlari())).dunUykuDk, 280);
    });

    test('bildirim geçmişi okunur', () async {
      final d = await _open();
      final b = KocBildirimDeposu(d, clock: () => _simdi);
      await b.planliEkle(no: 5200, mesaj: PlanlananMesaj(zaman: DateTime(2026, 11, 29, 19, 30), sablon: MesajSablonu.planEngel, metin: 'x', neden: 'plan_engel'));
      final g = await KocMesajGirdiOkuyucu(d, b).oku(simdi: _simdi, ayar: const KocMesajAyarlari());
      expect(g.gecmis.single.sablon, 'plan_engel');
    });
  });
}
