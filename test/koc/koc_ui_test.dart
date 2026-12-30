import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/app_shell.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_kullanim_deposu.dart';
import 'package:kocum/features/koc/data/koc_web_deposu.dart';
import 'package:kocum/features/koc/domain/koc_kayit.dart';
import 'package:kocum/features/koc/domain/koc_web.dart';
import 'package:kocum/features/koc/data/koc_bilgi_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_bilgi.dart';
import 'package:kocum/features/koc/presentation/bilgi_deposu_screen.dart';
import 'package:kocum/features/koc/presentation/hakkimda_screen.dart';
import 'package:kocum/features/koc/presentation/koc_ayarlar_karti.dart';
import 'package:kocum/features/koc/presentation/koc_gizle.dart';
import 'package:kocum/features/koc/presentation/koc_screen.dart';
import 'package:kocum/features/question_bank/question_bank_providers.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

class _Transport implements ClaudeTransport {
  final istekler = <Map<String, dynamic>>[];
  StreamController<List<int>>? akis;
  String? hazir;
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    akis = StreamController<List<int>>();
    if (hazir != null) {
      akis!.add(utf8.encode(parcalar(hazir!)));
      unawaited(akis!.close());
    }
    return ClaudeHttpResponse(status: 200, headers: const {}, body: akis!.stream);
  }
}

String _ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';
String parcalar(String metin) =>
    _ev('message_start', {'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 10, 'output_tokens': 1}}}) +
    _ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': metin}}) +
    _ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}});

Widget _sayfa(String t) => Scaffold(body: Center(child: Text('sayfa-$t')));

/// Drift akışları kapanırken 0 sn'lik zamanlayıcı bırakır: ağaç söküldükten sonra bir kare daha işlenir.
void uiTest(String ad, Future<void> Function(WidgetTester) govde) => testWidgets(ad, (t) async {
      await govde(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(milliseconds: 50));
    });

void main() {
  late AppDatabase db;
  late _Transport tr;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    tr = _Transport();
  });
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
      await t.pump();
    }
  }

  List<dynamic> overrides({bool anahtar = true}) => [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(anahtar ? key : null)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        dueCountProvider.overrideWith((ref) => Stream.value(0)),
      ];

  GoRouter router() => GoRouter(routes: [
        StatefulShellRoute.indexedStack(
          builder: (c, s, shell) => AppShell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/', builder: (c, s) => _sayfa('/'))]),
            StatefulShellBranch(routes: [GoRoute(path: '/koc', builder: (c, s) => KocScreen(bildirimId: s.uri.queryParameters['bildirim']))]),
            for (final p in ['/notebook', '/books', '/mock'])
              StatefulShellBranch(routes: [GoRoute(path: p, builder: (c, s) => _sayfa(p))]),
          ],
        ),
        GoRoute(path: '/koc/hakkimda', builder: (c, s) => const HakkimdaScreen()),
        GoRoute(path: '/settings', builder: (c, s) => _sayfa('ayar')),
      ]);

  Future<GoRouter> pumpKoc(WidgetTester t, {Size size = const Size(360, 800), bool anahtar = true}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = router();
    addTearDown(r.dispose);
    await t.pumpWidget(ProviderScope(overrides: overrides(anahtar: anahtar).cast(), child: MaterialApp.router(routerConfig: r)));
    await t.pump();
    r.go('/koc');
    await t.pumpAndSettle();
    await settle(t);
    return r;
  }

  uiTest('Koç sekmesi beş hedefli çubukta görünür, 360 dp\'de taşmaz ve açılır', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = router();
    addTearDown(r.dispose);
    await t.pumpWidget(ProviderScope(overrides: overrides().cast(), child: MaterialApp.router(routerConfig: r)));
    await t.pumpAndSettle();
    for (final l in ['Bugün', 'Koç', 'Defter', 'Kitaplar', 'Deneme']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(l)), findsOneWidget, reason: l);
    }
    expect(t.takeException(), isNull); // RenderFlex taşması yok
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Koç')));
    await t.pumpAndSettle();
    await settle(t);
    expect(r.state.uri.path, '/koc');
    expect(find.byKey(const Key('koc-input')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('mesaj gönder: akan yanıt görünür, bitince mesaj olur; <hakkimda> etiketi gösterilmez', (t) async {
    await pumpKoc(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'Merhaba koç');
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    // Akış açık: yalnız ilk parça gelsin.
    expect(tr.akis, isNotNull);
    tr.akis!.add(utf8.encode(_ev('message_start', {'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 10, 'output_tokens': 1}}}) +
        _ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Selam, '}})));
    await settle(t);
    expect(find.byKey(const Key('koc-akan')), findsOneWidget);
    expect(find.textContaining('Selam,'), findsWidgets);
    tr.akis!.add(utf8.encode(_ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'bugün ne var?<hakkimda tur="olgu">Okul: lise</hakkimda>'}}) +
        _ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}})));
    await t.runAsync(() => tr.akis!.close());
    await settle(t);
    expect(find.byKey(const Key('koc-akan')), findsNothing);
    expect(find.text('Selam, bugün ne var?'), findsOneWidget);
    expect(find.textContaining('<hakkimda'), findsNothing);
    expect(find.text('Merhaba koç'), findsOneWidget);
    expect(find.byKey(const Key('koc-oneri-ekle')), findsOneWidget);
  });

  uiTest('akan yanıt yazılırken eski mesajlar yeniden çizilmez', (t) async {
    await pumpKoc(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'Merhaba koç');
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    String parca(String m) => _ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': m}});
    tr.akis!.add(utf8.encode(_ev('message_start', {'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 10, 'output_tokens': 1}}}) + parca('Bir ')));
    await settle(t);
    final mesaj = find.ancestor(of: find.text('Merhaba koç'), matching: find.byType(GestureDetector)).first;
    final once = t.widget(mesaj);
    tr.akis!.add(utf8.encode(parca('iki ') + parca('üç')));
    await settle(t);
    expect(find.textContaining('Bir iki üç'), findsOneWidget);
    expect(identical(t.widget(mesaj), once), isTrue);
    tr.akis!.add(utf8.encode(_ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}})));
    await t.runAsync(() => tr.akis!.close());
    await settle(t);
    expect(find.text('Bir iki üç'), findsOneWidget);
  });

  uiTest('öneri "Ekle": Hakkımda ekranında satır görünür; "Geç" hiçbir şey yazmaz', (t) async {
    tr.hazir = 'Yorum.<hakkimda tur="olgu">Okul: lise</hakkimda><hakkimda tur="oruntu">Pazar 40 dk (n=6)</hakkimda>';
    final r = await pumpKoc(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'selam');
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    expect(find.byKey(const Key('koc-oneri-ekle')), findsNWidgets(2));
    expect(await t.runAsync(() => db.select(db.kocHakkimda).get()), isEmpty);
    await t.tap(find.byKey(const Key('koc-oneri-gec')).last);
    await settle(t);
    await t.tap(find.byKey(const Key('koc-oneri-ekle')));
    await settle(t);
    expect((await t.runAsync(() => db.select(db.kocHakkimda).get()))!.map((h) => h.metin), ['Okul: lise']);
    await t.tap(find.byKey(const Key('koc-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('koc-hakkimda')));
    await t.pumpAndSettle();
    await settle(t);
    expect(r.state.uri.path, '/koc/hakkimda');
    expect(find.text('Okul: lise'), findsOneWidget);
  });

  uiTest('uzun basış: "Koçtan gizle" kilit koyar, "Gizliliği kaldır" alır; Sil onaylı', (t) async {
    final m = await t.runAsync(() => KocSohbetDeposuHelper(db).ekle());
    await pumpKoc(t);
    expect(find.byKey(Key('koc-kilit-${m!}')), findsNothing);
    await t.longPress(find.byKey(Key('koc-mesaj-$m')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('koc-menu-gizle')));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.byKey(Key('koc-kilit-$m')), findsOneWidget);
    expect(await t.runAsync(() => db.select(db.kocGizli).get()), hasLength(1));
    await t.longPress(find.byKey(Key('koc-mesaj-$m')));
    await t.pumpAndSettle();
    expect(find.text('Gizliliği kaldır'), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-menu-gizle')));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.byKey(Key('koc-kilit-$m')), findsNothing);
    // Silme onay ister.
    await t.longPress(find.byKey(Key('koc-mesaj-$m')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('koc-menu-sil')));
    await t.pumpAndSettle();
    expect(await t.runAsync(() => db.select(db.kocSohbet).get()), hasLength(1));
    await t.tap(find.byKey(const Key('koc-sil-onay')));
    await t.pumpAndSettle();
    await settle(t);
    expect(await t.runAsync(() => db.select(db.kocSohbet).get()), isEmpty);
  });

  uiTest('sınır doluyken "bugünlük yeter" yerel mesajı; taşıyıcı çağrılmaz', (t) async {
    await t.runAsync(() async {
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'koc.ayarlar', metaValue: const KocAyarlari(gunlukSent: 25).toJson()));
    });
    await pumpKoc(t);
    await t.runAsync(() => KocKullanimDeposu(db).ekle(const KocToken(output: 25000), model: claudeSonnetModel));
    await settle(t);
    expect(find.textContaining('Bugünkü sınır doldu (0,25'), findsOneWidget);
    await t.enterText(find.byKey(const Key('koc-input')), 'devam');
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    expect(find.textContaining('Bugünlük yeter'), findsOneWidget);
    expect(tr.istekler, isEmpty);
  });

  uiTest('anahtar yoksa Ayarlar\'a yönlendiren kart; ilk kullanım bilgisi bir kez', (t) async {
    final r = await pumpKoc(t, anahtar: false);
    expect(find.byKey(const Key('koc-anahtar-yok')), findsOneWidget);
    expect(find.textContaining('Anthropic\'e gider'), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-bilgi-tamam')));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.byKey(const Key('koc-bilgi')), findsNothing);
    await t.tap(find.byKey(const Key('koc-anahtar-yok')));
    await t.pumpAndSettle();
    expect(r.state.uri.path, '/settings');
  });

  uiTest('Ayarlar kartı: sayaçlar, sohbet süresi, Console uyarısı, Fable notu, kayıt', (t) async {
    t.view.physicalSize = const Size(360, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final now = DateTime.now();
    await t.runAsync(() async {
      await KocKullanimDeposu(db).ekle(const KocToken(input: 12345, output: 678, cacheRead: 900, cacheCreation: 50), model: claudeSonnetModel);
      final h = KocSohbetDeposuHelper(db);
      await h.ekle(zaman: now.subtract(const Duration(minutes: 4)));
      await h.ekle(zaman: now);
    });
    await t.pumpWidget(ProviderScope(overrides: overrides().cast(), child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: KocAyarlarKarti())))));
    await settle(t);
    expect(find.textContaining('console.anthropic.com'), findsOneWidget);
    expect(find.textContaining('aylık harcama limiti'), findsOneWidget);
    final sayac = find.byKey(const Key('koc-sayac'));
    for (final s in ['12.345', '678', '900', '50', '4 dk']) {
      expect(find.descendant(of: sayac, matching: find.text(s)), findsOneWidget, reason: s);
    }
    expect(find.descendant(of: sayac, matching: find.text('0,03 \$')), findsNWidgets(2), reason: 'bugün ve bu ay');
    expect(find.textContaining('yaklaşık 15 \$'), findsOneWidget);
    // Harcama düzeni: varsayılan Dengeli; seçim hemen yazılır, açıklaması değişir, hazır tutma yalnız Hep güçlü'dedir.
    String not() => t.widget<Text>(find.byKey(const Key('koc-duzen-not'))).data!;
    expect(not(), startsWith('Günlük mesajları küçük model'));
    expect(find.byKey(const Key('koc-hazir')), findsNothing);
    await t.tap(find.text('En ucuz'));
    await settle(t);
    expect(not(), contains('daha çok hata yapabilir'));
    await t.tap(find.text('Hep güçlü'));
    await settle(t);
    expect(not(), startsWith('Her mesajı Sonnet yazar'));
    expect(find.byKey(const Key('koc-hazir')), findsOneWidget);
    expect((await t.runAsync(() => KocAyarDeposu(db).oku()))!.duzen, KocDuzeni.guclu);
    expect(find.byKey(const Key('koc-fable-not')), findsNothing);
    await t.tap(find.text('Fable'));
    await settle(t);
    expect(find.byKey(const Key('koc-fable-not')), findsOneWidget);
    expect(find.textContaining('30 gün'), findsOneWidget);
    expect(find.text('Ollama'), findsNothing);
    Future<void> sec(String anahtar, String deger) async {
      await t.ensureVisible(find.byKey(Key(anahtar)));
      await t.tap(find.byKey(Key(anahtar)));
      await t.pumpAndSettle();
      await t.tap(find.text(deger).last);
      await settle(t);
    }

    await sec('koc-web-sinir', '20');
    await sec('koc-sinir', '1,00 \$');
    expect(find.textContaining('yaklaşık 30 \$'), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-web')));
    await settle(t);
    expect(find.byKey(const Key('koc-web-sinir')), findsNothing);
    final kayit = KocAyarlari.ayristir((await t.runAsync(() => db.select(db.appMeta).get()))!.firstWhere((e) => e.metaKey == 'koc.ayarlar').metaValue);
    expect((kayit.model, kayit.gunlukSent, kayit.webSinir, kayit.ikinciGorus, kayit.web), (KocModelSecimi.fable, 100, 20, IkinciGorusKaynagi.claude, false));
    expect(t.takeException(), isNull);
  });

  uiTest('web\'e bakılan cevabın kayıtları: kartta ne yazılacağı görünür, Evet yazar, Hayır siler', (t) async {
    WebOnayi o(String id, String baslik) => WebOnayi(id: id, kanal: 'ana', mesajId: 'm', kayitlar: [KocKayit('yapilacak_ekle', {'baslik': baslik, 'tur': 'gorev', 'son_tarih': '2099-02-06'})]);
    final depo = KocWebDeposu(db);
    await t.runAsync(() => depo.onayEkle(o('w1', 'YKS başvurusu')));
    await pumpKoc(t);
    await settle(t);
    expect(find.text('• Görev: YKS başvurusu · 2099-02-06'), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-web-evet')));
    await settle(t);
    expect(find.byKey(const Key('koc-web-onay-w1')), findsNothing);
    expect((await t.runAsync(() => db.select(db.yapilacaklar).get()))!.single.baslik, 'YKS başvurusu');
    await t.runAsync(() => depo.onayEkle(o('w2', 'İstenmeyen')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-web-hayir')));
    await settle(t);
    expect(find.byKey(const Key('koc-web-onay-w2')), findsNothing);
    expect(await t.runAsync(() => db.select(db.yapilacaklar).get()), hasLength(1));
    expect(tr.istekler, isEmpty);
  });

  uiTest('KocGizleButton: gizleyince kilit simgesi, tekrar basınca kaldırır', (t) async {
    await t.pumpWidget(ProviderScope(overrides: overrides().cast(), child: MaterialApp(home: Scaffold(appBar: AppBar(actions: const [KocGizleButton(tablo: 'anlik_notes', satirId: 'n1')])))));
    await settle(t);
    expect(find.byIcon(Icons.lock_open_outlined), findsOneWidget);
    await t.tap(find.byType(IconButton));
    await settle(t);
    expect(find.byIcon(Icons.lock), findsOneWidget);
    expect(await t.runAsync(() => db.select(db.kocGizli).get()), hasLength(1));
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byType(IconButton));
    await settle(t);
    expect(find.byIcon(Icons.lock_open_outlined), findsOneWidget);
    expect(await t.runAsync(() => db.select(db.kocGizli).get()), isEmpty);
  });

  uiTest('Koçun bildikleri: çelişen iki değer görünür, yanlış işaretlenen listeden düşer, silinmez', (t) async {
    final depo = KocBilgiDeposu(db);
    for (final deger in ['klasik', 'test']) {
      await t.runAsync(() => depo.ekle(tur: BilgiTuru.ogretmen, konu: 'Fizik öğretmeni', alan: 'sınav tipi', deger: deger, kaynak: BilgiKaynagi.ogrenciDedi));
    }
    await t.pumpWidget(ProviderScope(overrides: overrides().cast(), child: const MaterialApp(home: BilgiDeposuScreen())));
    await settle(t);
    expect(find.textContaining('çelişiyor'), findsNWidgets(2));
    final yanlis = (await t.runAsync(depo.hepsi))!.firstWhere((g) => g.deger == 'test');
    await t.tap(find.byKey(Key('bilgi-menu-${yanlis.id}')));
    await t.pumpAndSettle();
    await t.tap(find.text('Yanlış'));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.text('Fizik öğretmeni: test'), findsNothing);
    expect(find.textContaining('çelişiyor'), findsNothing);
    expect(find.text('Geçersiz sayılanlar (1)'), findsOneWidget);
    expect(await t.runAsync(depo.hepsi), hasLength(2));
  });
}

/// Testte hızlı mesaj ekleme (depo üzerinden, sabit kimlik).
class KocSohbetDeposuHelper {
  KocSohbetDeposuHelper(this.db);
  final AppDatabase db;
  Future<String> ekle({DateTime? zaman}) async {
    final id = 'm${DateTime.now().microsecondsSinceEpoch}${zaman?.microsecond ?? 0}';
    await db.into(db.kocSohbet).insert(KocSohbetCompanion.insert(id: id, rol: 'ogrenci', metin: 'eski mesaj', createdAt: zaman ?? DateTime.now()));
    return id;
  }
}
