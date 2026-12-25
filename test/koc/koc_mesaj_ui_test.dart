import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_bildirim_deposu.dart';
import 'package:kocum/features/koc/data/koc_mesaj_girdi_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/koc_bildirim_servisi.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_mesaj_ayarlari_karti.dart';
import 'package:kocum/features/koc/presentation/koc_screen.dart';

import 'sahte_bildirim_eklentisi.dart';

const _key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');
final _simdi = DateTime(2026, 11, 30, 8);

class _Transport implements ClaudeTransport {
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    String ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';
    final body = ev('message_start', {'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 10, 'output_tokens': 1}}}) +
        ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Tamam.'}}) +
        ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(body)));
  }
}

KocBildirimServisi _servis(Ref ref, AppDatabase db, SahteBildirimEklentisi plugin, DateTime Function() clock) {
  final b = KocBildirimDeposu(db, clock: clock);
  return KocBildirimServisi(
    plugin: plugin,
    bildirimler: b,
    girdiOkuyucu: KocMesajGirdiOkuyucu(db, b),
    sohbet: KocSohbetDeposu(db, clock: clock),
    ayarOku: () => ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: true),
    clock: clock,
  );
}

void uiTest(String ad, Future<void> Function(WidgetTester) govde) => testWidgets(ad, (t) async {
      await govde(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(milliseconds: 50));
    });

void main() {
  late AppDatabase db;
  late SahteBildirimEklentisi plugin;
  late _Transport tr;
  var planlama = 0;
  var simdi = _simdi;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    plugin = SahteBildirimEklentisi();
    tr = _Transport();
    planlama = 0;
    simdi = _simdi;
  });
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
      await t.pump();
    }
  }

  List<dynamic> overrides({bool varsayilanAcik = true}) => [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => simdi),
        kocMesajVarsayilanAcikProvider.overrideWithValue(varsayilanAcik),
        kocBildirimAktifProvider.overrideWithValue(true),
        kocYenidenPlanlaProvider.overrideWithValue(() async => planlama++),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      ];

  Future<void> pumpKart(WidgetTester t, {bool varsayilanAcik = true, List<dynamic> ek = const []}) async {
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [...overrides(varsayilanAcik: varsayilanAcik), ...ek].cast(),
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: KocMesajAyarlariKarti()))),
    ));
    await settle(t);
  }

  Future<KocMesajAyarlari> kayitli() async {
    final satirlar = (await db.select(db.appMeta).get()).where((e) => e.metaKey == 'koc.mesaj');
    return KocMesajAyarlari.ayristir(satirlar.isEmpty ? null : satirlar.single.metaValue);
  }

  group('ayar kartı', () {
    uiTest('3 gün sus: susBitis = şimdi + 72 saat yazılır, yeniden planlama çağrılır, bitiş gösterilir; Susmayı kaldır', (t) async {
      await pumpKart(t);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsOneWidget);
      await t.tap(find.byKey(const Key('koc-mesaj-sus')));
      await settle(t);
      final a = await t.runAsync(kayitli);
      expect(a!.susBitis, _simdi.add(const Duration(hours: 72)));
      expect(planlama, 1);
      expect(find.byKey(const Key('koc-mesaj-sus-bilgi')), findsOneWidget);
      expect(find.textContaining('Per 08:00'), findsOneWidget);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsNothing);

      await t.tap(find.byKey(const Key('koc-mesaj-sus-kaldir')));
      await settle(t);
      expect((await t.runAsync(kayitli))!.susBitis, isNull);
      expect(planlama, 2);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsOneWidget);
    });

    uiTest('sıklık, yatma ve hedef değişimi yazılır ve her seferinde yeniden planlar', (t) async {
      await pumpKart(t);
      await t.tap(find.text('Sık'));
      await settle(t);
      expect((await t.runAsync(kayitli))!.siklik, MesajSikligi.sik);
      await t.tap(find.byKey(const Key('koc-mesaj-hedef')));
      await t.pumpAndSettle();
      await t.tap(find.text('180').last);
      await settle(t);
      expect((await t.runAsync(kayitli))!.gunlukHedefDk, 180);
      expect(planlama, 2);
      // Yatma saati yokken temizleme düğmesi yok; sessiz saat varsayılanı gösterilir.
      expect(find.byKey(const Key('koc-mesaj-yatma-temizle')), findsNothing);
      expect(find.text('23:30'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);
    });

    uiTest('yatma saati sessiz saate düşerse uyarı gösterilir', (t) async {
      await pumpKart(t);
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'koc.mesaj', metaValue: const KocMesajAyarlari(yatma: 23 * 60 + 45).toJson()));
      ProviderScope.containerOf(t.element(find.byType(KocMesajAyarlariKarti))).invalidate(kocMesajAyarlariProvider);
      await settle(t);
      expect(find.text('Sessiz saat içinde; hatırlatma gelmez.'), findsOneWidget);
    });

    uiTest('yatma saati ayarlıysa gösterilir ve kaldırılır', (t) async {
      await pumpKart(t);
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'koc.mesaj', metaValue: const KocMesajAyarlari(yatma: 22 * 60 + 45).toJson()));
      final c = ProviderScope.containerOf(t.element(find.byType(KocMesajAyarlariKarti)));
      c.invalidate(kocMesajAyarlariProvider);
      await settle(t);
      expect(find.text('22:45'), findsOneWidget);
      await t.tap(find.byKey(const Key('koc-mesaj-yatma-temizle')));
      await settle(t);
      expect((await t.runAsync(kayitli))!.yatma, isNull);
      expect(find.text('Yok'), findsOneWidget);
    });

    uiTest('kapatınca yalnız anahtar kalır; kapalı varsayılan (tablet) açılır ve izin istenir', (t) async {
      await pumpKart(t, varsayilanAcik: false, ek: [
        kocBildirimServisiProvider.overrideWith((ref) {
          return _servis(ref, db, plugin, () => simdi);
        }),
      ]);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsNothing);
      await t.tap(find.byKey(const Key('koc-mesaj-ac')));
      await settle(t);
      expect(plugin.android.istek, 1);
      expect((await t.runAsync(kayitli))!.acik, isTrue);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsOneWidget);
      await t.tap(find.byKey(const Key('koc-mesaj-ac')));
      await settle(t);
      expect((await t.runAsync(kayitli))!.acik, isFalse);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsNothing);
    });

    uiTest('izin verilmezse açılmaz ve açıklama gösterilir', (t) async {
      plugin.android.izin = false;
      await pumpKart(t, varsayilanAcik: false, ek: [kocBildirimServisiProvider.overrideWith((ref) => _servis(ref, db, plugin, () => simdi))]);
      await t.tap(find.byKey(const Key('koc-mesaj-ac')));
      await settle(t);
      expect((await t.runAsync(() => db.select(db.appMeta).get()))!.where((e) => e.metaKey == 'koc.mesaj'), isEmpty); // hiçbir şey yazılmadı
      expect(planlama, 0);
      expect(find.byKey(const Key('koc-mesaj-sus')), findsNothing);
      expect(find.textContaining('Bildirim izni kapalı'), findsOneWidget);
    });

    uiTest('planlanan mesajlar önizlemesi saat ve şablonu gösterir; hiçbir metin baskı dili taşımaz', (t) async {
      await db.into(db.anlikNotes).insert(AnlikNotesCompanion.insert(id: 'a', createdAt: _simdi.subtract(const Duration(hours: 72)), updatedAt: _simdi, body: 'x'));
      await pumpKart(t, ek: [kocBildirimServisiProvider.overrideWith((ref) => _servis(ref, db, plugin, () => simdi))]);
      final onizleme = find.byKey(const Key('koc-mesaj-onizleme'));
      expect(find.descendant(of: onizleme, matching: find.text('Bugün 13:00')), findsOneWidget);
      expect(find.descendant(of: onizleme, matching: find.text('Yarın 13:00')), findsOneWidget);
      expect(find.descendant(of: onizleme, matching: find.text('3 gündür konuşmadık; bu günlerde neler yaptın?')), findsOneWidget);
      expect(plugin.zamanli, isEmpty); // önizleme kurmaz
      final yazilar = [for (final w in t.widgetList<Text>(find.byType(Text))) (w.data ?? '').toLowerCase()].join(' | ');
      for (final y in yasakSozcukler) {
        expect(yazilar.contains(y), isFalse, reason: y);
      }
    });
  });

  group('sohbet', () {
    ProviderContainer kap(List<dynamic> ek) {
      final c = ProviderContainer(overrides: [...overrides(), ...ek].cast());
      addTearDown(c.dispose);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocSohbetProvider, (_, __) {});
      c.listen(kocMesajAyarlariProvider, (_, __) {});
      return c;
    }

    test('Öğrenci yazınca bugünkü cevapsız koç mesajları cevaplandı olur', () async {
      final c = kap([]);
      await c.read(kocMesajAyarlariProvider.future);
      final b = c.read(kocBildirimDeposuProvider);
      await b.planliEkle(no: 5200, mesaj: PlanlananMesaj(zaman: DateTime(2026, 11, 30, 7), sablon: MesajSablonu.planEngel, metin: 'x', neden: 'plan_engel'));
      await b.planliEkle(no: 5201, mesaj: PlanlananMesaj(zaman: DateTime(2026, 11, 30, 13), sablon: MesajSablonu.planEngel, metin: 'y', neden: 'plan_engel'));
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Selam');
      final s = await b.sonGunler();
      expect(s.first.durum, 'gonderildi');
      expect(s.first.cevaplandi, _simdi);
      expect(s.last.durum, 'planli');
      expect(s.last.cevaplandi, isNull);
    });

    test('uyku saati geçmişse koça geç saat bağlamı gider; geçmediyse gitmez', () async {
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'koc.mesaj', metaValue: const KocMesajAyarlari(yatma: 23 * 60).toJson()));
      final c = kap([]);
      await c.read(kocMesajAyarlariProvider.future);
      simdi = DateTime(2026, 11, 30, 23, 40);
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Bir şey soracağım');
      String degisken(Map<String, dynamic> j) => [for (final b in j['system'] as List) b['text']].join('\n');
      expect(degisken(tr.istekler.last), contains('Saat 23:40; öğrencinin yatma saati (23:00) geçti. Yanıtını bir iki cümleyle kısa kes ve yatmasını söyle.'));
      simdi = DateTime(2026, 11, 30, 15);
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Bir daha');
      expect(degisken(tr.istekler.last), isNot(contains('yatma saati')));
    });
  });

  group('sağlık türevi bildirim', () {
    Future<(ProviderContainer, String)> kur({required bool izin}) async {
      if (izin) await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'saglik.rapora_dahil', metaValue: '1'));
      final c = ProviderContainer(overrides: [...overrides(), kocBildirimServisiProvider.overrideWith((ref) => _servis(ref, db, plugin, () => simdi))].cast());
      addTearDown(c.dispose);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocSohbetProvider, (_, __) {});
      c.listen(kocMesajAyarlariProvider, (_, __) {});
      await c.read(kocMesajAyarlariProvider.future);
      // İstek "ilk mesaj user" ister: koç bildirimi bir öğrenci mesajından SONRA gelsin.
      await c.read(kocSohbetDeposuProvider).ekle(rol: 'ogrenci', metin: 'Günaydın', zaman: DateTime(2026, 11, 30, 6));
      // Eski sürümden kalmış, sayı içeren metinle satır.
      await db.customInsert(
          "INSERT INTO koc_bildirimler (id, bildirim_no, sablon, metin, zaman, durum) VALUES ('u1', 5200, 'uyku_kisa', 'Dün gece 4 sa 45 dk uyumuşsun, bugün nasılsın?', ${DateTime(2026, 11, 30, 7).millisecondsSinceEpoch ~/ 1000}, 'gonderildi')");
      await c.read(kocBildirimServisiProvider).dokunuldu('u1');
      return (c, 'u1');
    }

    test('şablon metni sayı içermez; dokununca sohbete yalnız sabit metin yazılır', () async {
      expect(RegExp(r'\d').hasMatch(uykuKisaMetni), isFalse);
      final (c, _) = await kur(izin: false);
      final m = (await c.read(kocSohbetDeposuProvider).hepsi()).last;
      expect(m.metin, uykuKisaMetni);
      expect(RegExp(r'\d').hasMatch(m.metin), isFalse);
    });

    test('ayar kapalıyken öğrenci yazınca isteğe uyku türevi metin GİTMEZ', () async {
      final (c, _) = await kur(izin: false);
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Merhaba');
      final govde = jsonEncode(tr.istekler.single).toLowerCase();
      expect(govde.contains('uyumuş'), isFalse);
      expect(govde.contains('dün gece'), isFalse);
      expect(govde.contains('uyku süresi'), isFalse);
      expect(govde.contains('merhaba'), isTrue);
    });

    // v10 sade sürümde sağlık verisi yok (saat sonraki sürümde): eski ayar açık kalmış olsa da
    // uyku türevi metin isteğe girmez.
    test('eski sağlık ayarı açık kalsa da v10\'da uyku türevi metin isteğe GİTMEZ', () async {
      final (c, _) = await kur(izin: true);
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Merhaba');
      final govde = jsonEncode(tr.istekler.single).toLowerCase();
      expect(govde.contains('uyumuş'), isFalse);
      expect(govde.contains('merhaba'), isTrue);
    });
  });

  group('Koç ekranı', () {
    uiTest('bildirim=<id> ile açılınca metin sohbete düşer, LLM isteği GİTMEZ', (t) async {
      final b = KocBildirimDeposu(db, clock: () => simdi);
      final id = await t.runAsync(() => b.planliEkle(no: 5200, mesaj: PlanlananMesaj(zaman: DateTime(2026, 11, 30, 7), sablon: MesajSablonu.planEngel, metin: 'Bugünkü planda ne engelledi?', neden: 'plan_engel')));
      t.view.physicalSize = const Size(400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = GoRouter(initialLocation: '/koc?bildirim=$id', routes: [GoRoute(path: '/koc', builder: (c, s) => KocScreen(bildirimId: s.uri.queryParameters['bildirim']))]);
      addTearDown(r.dispose);
      await t.pumpWidget(ProviderScope(
        overrides: [
          ...overrides().cast(),
          kocBildirimServisiProvider.overrideWith((ref) => _servis(ref, db, plugin, () => simdi)),
        ],
        child: MaterialApp.router(routerConfig: r),
      ));
      await settle(t);
      expect(find.text('Bugünkü planda ne engelledi?'), findsOneWidget);
      expect(tr.istekler, isEmpty);
      expect((await t.runAsync(() => b.bul(id!)))!.acildi, simdi);
      // Ekranı yeniden kurmak aynı mesajı ikinci kez eklemez.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ProviderScope(
        overrides: [...overrides().cast(), kocBildirimServisiProvider.overrideWith((ref) => _servis(ref, db, plugin, () => simdi))],
        child: MaterialApp.router(routerConfig: GoRouter(initialLocation: '/koc?bildirim=$id', routes: [GoRoute(path: '/koc', builder: (c, s) => KocScreen(bildirimId: s.uri.queryParameters['bildirim']))])),
      ));
      await settle(t);
      expect(find.text('Bugünkü planda ne engelledi?'), findsOneWidget);
      expect(tr.istekler, isEmpty);
    });
  });
}
