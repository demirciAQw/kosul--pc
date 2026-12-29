import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/theme.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_kullanim_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart' show KocToken;
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_proje_screen.dart';
import 'package:kocum/features/koc/presentation/koc_screen.dart';

import 'yazi_tipi.dart';

String _ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';

class _Tasiyici implements ClaudeTransport {
  String metin = 'Tamam.';
  StreamController<List<int>>? acik;
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    if (acik != null) return ClaudeHttpResponse(status: 200, headers: const {}, body: acik!.stream);
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(bas + yazi(metin) + son)));
  }

  static final bas = _ev('message_start', {'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 1, 'output_tokens': 1}}});
  static String yazi(String m) => _ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': m}});
  static final son = _ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}});
}

void uiTest(String ad, Future<void> Function(WidgetTester) govde) => testWidgets(ad, (t) async {
      try {
        await govde(t);
      } finally {
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      }
    });

void main() {
  late AppDatabase db;
  late _Tasiyici tr;
  final simdi = DateTime(2026, 12, 26, 21, 45);
  setUpAll(yaziTipiYukle);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    tr = _Tasiyici();
  });
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 350));
    }
  }

  Future<ProviderContainer> ac(WidgetTester t, {Size boyut = const Size(320, 640)}) async {
    t.view.physicalSize = boyut;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = GoRouter(initialLocation: '/koc', routes: [
      GoRoute(path: '/koc', builder: (_, _) => const KocScreen()),
      GoRoute(path: '/koc/proje/:id', builder: (_, s) => KocProjeScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/settings', builder: (_, _) => const Scaffold(body: Text('sayfa-ayar'))),
    ]);
    addTearDown(r.dispose);
    late ProviderContainer kap;
    await t.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-x'))),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => simdi),
        kocSohbetBakimiProvider.overrideWithValue(null),
      ],
      child: Consumer(builder: (c, ref, _) {
        kap = ProviderScope.containerOf(c);
        return MaterialApp.router(routerConfig: r, theme: AppTheme.light);
      }),
    ));
    await settle(t);
    return kap;
  }

  Future<void> mesaj(WidgetTester t, String id, String rol, DateTime z, String metin, {String kanal = 'ana'}) => t.runAsync(() =>
      db.into(db.kocSohbet).insert(KocSohbetCompanion.insert(id: id, rol: rol, metin: metin, createdAt: z, kanal: Value(kanal), kaynak: Value(rol == 'koc' ? 'claude' : 'ben'))));

  uiTest('mesaj saatleri ve gün ayırıcıları görünür; küçük ekranda taşma yok', (t) async {
    await mesaj(t, '1', 'ogrenci', DateTime(2026, 12, 22, 9, 5), 'eski');
    await mesaj(t, '2', 'koc', DateTime(2026, 12, 25, 20), 'dünkü **kalın**');
    await mesaj(t, '3', 'ogrenci', DateTime(2026, 12, 26, 21, 40), 'bugünkü');
    await t.runAsync(() => KocAyarDeposu(db).bilgiGorulduYaz());
    await ac(t);
    for (final s in ['22 Aralık Salı', 'Dün', 'Bugün', '09:05', '20:00', '21:40', 'dünkü kalın']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(t.takeException(), isNull);
  });

  uiTest('boş sohbet: öneri metni yazma alanına koyar, göndermez', (t) async {
    await t.runAsync(() => KocAyarDeposu(db).bilgiGorulduYaz());
    await ac(t);
    expect(find.byKey(const Key('koc-bos')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('koc-oneri-cip-2')));
    await t.pump();
    await t.tap(find.byKey(const Key('koc-oneri-cip-2')));
    await settle(t);
    expect(find.text('Bu haftayı birlikte planlayalım.'), findsOneWidget);
    expect(tr.istekler, isEmpty);
  });

  uiTest('liste: yeni sohbet, geri dönüş, ad değiştirme, arşiv ve arşivden çıkarma', (t) async {
    final kap = await ac(t);
    await t.tap(find.byKey(const Key('koc-kanal-sec')));
    await settle(t);
    expect(find.byKey(const Key('koc-sohbet-listesi')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('koc-kanal-yeni')));
    await settle(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'Türev nedir?');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    final k = (await t.runAsync(() => kap.read(kocKanalDeposuProvider).hepsi()))!.single;
    expect(kap.read(kocAktifKanalProvider), k.id);
    await t.tap(find.byKey(const Key('koc-kanal-sec')));
    await settle(t);
    await t.longPress(find.byKey(Key('koc-kanal-${k.id}')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-kanal-menu-ad')));
    await settle(t);
    await t.enterText(find.byKey(const Key('koc-kanal-ad')), 'Zincir kuralı');
    await t.tap(find.byKey(const Key('koc-kanal-ad-kaydet')));
    await settle(t);
    expect(find.text('Zincir kuralı'), findsWidgets);
    await t.longPress(find.byKey(Key('koc-kanal-${k.id}')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-kanal-menu-arsiv')));
    await settle(t);
    expect(kap.read(kocAktifKanalProvider), 'ana');
    expect(find.text('Arşiv (1)'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('arama: eski mesaja gider ve ekrana getirir', (t) async {
    for (var i = 0; i < 150; i++) {
      await mesaj(t, 'm${i.toString().padLeft(3, '0')}', i.isEven ? 'ogrenci' : 'koc', DateTime(2026, 12, 20, 8).add(Duration(minutes: i)), i == 12 ? 'parabol tepe noktası' : 'mesaj $i ${'uzun ' * (i % 7) * 5}');
    }
    await ac(t);
    expect(find.text('parabol tepe noktası'), findsNothing);
    await t.tap(find.byKey(const Key('koc-kanal-sec')));
    await settle(t);
    await t.enterText(find.byKey(const Key('koc-sohbet-ara')), 'PARABOL');
    await settle(t);
    await t.tap(find.byKey(const Key('koc-ara-m012')));
    for (var i = 0; i < 90; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 16));
    }
    await settle(t);
    expect(find.text('parabol tepe noktası').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('koc-en-alta')), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-en-alta')));
    await settle(t);
    await settle(t);
    expect(find.textContaining('mesaj 149'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('yukarıda okurken gelen cevap okunan yeri kaydırmaz', (t) async {
    for (var i = 0; i < 40; i++) {
      await mesaj(t, 'm${i.toString().padLeft(3, '0')}', i.isEven ? 'ogrenci' : 'koc', DateTime(2026, 12, 26, 8, i), 'mesaj $i');
    }
    await ac(t);
    tr.acik = StreamController<List<int>>();
    await t.enterText(find.byKey(const Key('koc-input')), 'yeni soru');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    await t.drag(find.byType(ListView).first, const Offset(0, 900));
    await settle(t);
    final hedef = find.text('mesaj 24');
    final once = t.getTopLeft(hedef);
    tr.acik!.add(utf8.encode(_Tasiyici.bas + _Tasiyici.yazi('uzun cevap ' * 80)));
    await settle(t);
    expect(t.getTopLeft(hedef), once);
    tr.acik!.add(utf8.encode(_Tasiyici.son));
    await t.runAsync(() => tr.acik!.close());
    await settle(t);
    expect(t.getTopLeft(hedef), once);
    await t.tap(find.byKey(const Key('koc-en-alta')));
    await settle(t);
    expect(find.textContaining('uzun cevap'), findsOneWidget);
  });

  uiTest('durdur düğmesi akarken görünür; sonra yeniden yaz çıkar', (t) async {
    await ac(t);
    tr.acik = StreamController<List<int>>();
    await t.enterText(find.byKey(const Key('koc-input')), 'anlat');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    tr.acik!.add(utf8.encode(_Tasiyici.bas + _Tasiyici.yazi('Yarım')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-durdur')));
    await settle(t);
    expect(find.byKey(const Key('koc-durdur')), findsNothing);
    expect(find.text('(durduruldu)'), findsOneWidget);
    tr.acik = null;
    await t.tap(find.byKey(const Key('koc-yeniden-yaz')));
    await settle(t);
    expect(find.text('Tamam.'), findsOneWidget);
    expect(find.text('Yarım'), findsNothing);
  });

  uiTest('düzenle: uzun bas, metin yazma alanına gelir, gönderince eskisi yerine geçer', (t) async {
    await mesaj(t, 'a1', 'ogrenci', DateTime(2026, 12, 26, 21), 'yanlış yazdım');
    await mesaj(t, 'a2', 'koc', DateTime(2026, 12, 26, 21, 1), 'eski cevap');
    await ac(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'bekleyen taslak');
    await t.pump();
    await t.longPress(find.byKey(const Key('koc-mesaj-a1')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-menu-duzenle')));
    await settle(t);
    expect(find.text('Mesajını düzenliyorsun'), findsOneWidget);
    await t.enterText(find.byKey(const Key('koc-input')), 'doğru yazdım');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    expect(find.text('yanlış yazdım'), findsNothing);
    expect(find.text('eski cevap'), findsNothing);
    expect(find.text('doğru yazdım'), findsOneWidget);
    // Düzenlemeden önce yazılmakta olan taslak geri gelir.
    expect(find.text('bekleyen taslak'), findsOneWidget);
  });

  uiTest('taslak sohbet başına saklanır', (t) async {
    final kap = await ac(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'yarım cümle');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-yeni-sohbet')));
    await settle(t);
    expect(find.text('yarım cümle'), findsNothing);
    kap.read(kocAktifKanalProvider.notifier).sec('ana');
    await settle(t);
    expect(find.text('yarım cümle'), findsOneWidget);
  });

  uiTest('genel sohbet: boş sohbette seçilir, taslak kalır; listeden açılır, projeye taşınmaz, ikinci görüş yok', (t) async {
    final kap = await ac(t);
    expect(find.byKey(const Key('koc-tur-sec')), findsNothing, reason: 'ana kanal hep koçtur');
    await t.tap(find.byKey(const Key('koc-yeni-sohbet')));
    await settle(t);
    await t.enterText(find.byKey(const Key('koc-input')), 'Roma nasıl kuruldu?');
    await t.pump();
    await t.ensureVisible(find.text('Genel'));
    await t.tap(find.text('Genel'));
    await settle(t);
    expect(find.text('Ne sormak istersin?'), findsWidgets);
    expect(find.text('Roma nasıl kuruldu?'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    final k = (await t.runAsync(() => kap.read(kocKanalDeposuProvider).hepsi()))!.single;
    expect((k.genel, kap.read(kocAktifKanalProvider)), (true, k.id));
    expect(find.text('Genel sohbet'), findsOneWidget);
    expect(find.text('Tamam.'), findsOneWidget);
    expect(find.byKey(const Key('koc-ikinci-gorus')), findsNothing);
    await t.tap(find.byKey(const Key('koc-kanal-sec')));
    await settle(t);
    await t.longPress(find.byKey(Key('koc-kanal-${k.id}')));
    await settle(t);
    expect(find.byKey(const Key('koc-kanal-menu-ad')), findsOneWidget);
    expect(find.byKey(const Key('koc-kanal-menu-proje')), findsNothing);
    await t.tapAt(const Offset(160, 20));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-kanal-genel')));
    await settle(t);
    expect(kap.read(kocAktifKanalProvider), 'yeni:genel');
    expect(t.takeException(), isNull);
  });

  uiTest('sınıra yaklaşınca haber verir, altındayken görünmez', (t) async {
    await ac(t);
    expect(find.byKey(const Key('koc-sinir-seridi')), findsNothing);
    final k = KocKullanimDeposu(db, clock: () => simdi);
    await t.runAsync(() => k.ekle(const KocToken(output: 39000), model: claudeSonnetModel));
    await settle(t);
    expect(find.byKey(const Key('koc-sinir-seridi')), findsNothing);
    await t.runAsync(() => k.ekle(const KocToken(output: 3500), model: claudeSonnetModel));
    await settle(t);
    expect(find.text('Bugünkü sınırın %85 kadarı doldu (0,42 \$ / 0,50 \$).'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('proje oluştur, içinde sohbet aç; başlıkta proje adı görünür', (t) async {
    final kap = await ac(t);
    await t.tap(find.byKey(const Key('koc-kanal-sec')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-proje-yeni')));
    await settle(t);
    await t.enterText(find.byKey(const Key('koc-proje-ad')), 'AYT Fizik');
    await t.enterText(find.byKey(const Key('koc-proje-yonerge')), 'Önce ipucu ver.');
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('koc-proje-kaydet')));
    await t.tap(find.byKey(const Key('koc-proje-kaydet')));
    await settle(t);
    await settle(t);
    expect(find.text('Önce ipucu ver.'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('koc-proje-sohbet')));
    await settle(t);
    await settle(t);
    expect(find.text('AYT Fizik'), findsWidgets);
    await t.enterText(find.byKey(const Key('koc-input')), 'Kuvvet sorusu');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    await settle(t);
    final k = (await t.runAsync(() => kap.read(kocKanalDeposuProvider).hepsi()))!.single;
    expect(k.projeId, isNotNull);
    expect(jsonEncode(tr.istekler.single['system']), contains('Önce ipucu ver.'));
  });

  uiTest('model ve hızlı cevap yazma alanından seçilir; logo ayarları açar', (t) async {
    final kap = await ac(t);
    await t.tap(find.byKey(const Key('koc-model')));
    await settle(t);
    await t.tap(find.byKey(const Key('koc-model-opus')));
    await settle(t);
    expect(kap.read(kocAyarlarProvider).value!.model.anahtar, 'opus');
    await t.tap(find.byKey(const Key('koc-logo-ayarlar')));
    await settle(t);
    expect(find.text('sayfa-ayar'), findsOneWidget);
  });
}
