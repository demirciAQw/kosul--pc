import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/database/health_tables.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/ekran/domain/ekran_suresi.dart';
import 'package:kocum/features/ekran/ekran_providers.dart';
import 'package:kocum/features/ekran/presentation/ekran_suresi_karti.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_mesaj_gorunumu.dart';
import 'package:kocum/features/saglik/domain/saglik.dart';
import 'package:kocum/features/saglik/domain/saglik_kaynagi.dart';
import 'package:kocum/features/saglik/presentation/saglik_karti.dart';
import 'package:kocum/features/saglik/presentation/saglik_screen.dart';
import 'package:kocum/features/saglik/saglik_providers.dart';

import 'istek_yardimci.dart';

/// Koçun telefondan gelen verisi: ekran süresi, uyku, stres, hareket. Bütün değerler uydurmadır.
class _Tasiyici implements ClaudeTransport {
  final istekler = <Map<String, dynamic>>[];
  bool kop = false;
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    if (kop) {
      Stream<List<int>> kopuk() async* {
        yield utf8.encode('event: message_start\ndata: {"type":"message_start","message":{"model":"claude-sonnet-5-5"}}\n\n');
        throw const HttpException('Connection closed while receiving data');
      }

      return ClaudeHttpResponse(status: 200, headers: const {}, body: kopuk());
    }
    String ev(Map<String, Object?> o) => 'event: ${o['type']}\ndata: ${jsonEncode(o)}\n\n';
    return ClaudeHttpResponse(
      status: 200,
      headers: const {},
      body: Stream.value(utf8.encode([
        ev({'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 1, 'output_tokens': 1}}}),
        ev({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Tamam.'}}),
        ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 1}}),
      ].join())),
    );
  }
}

class _Ekran implements EkranSuresiKaynagi {
  bool izin = true;
  List<UygulamaSuresi> kullanimlar = const [UygulamaSuresi(ad: 'Instagram', dk: 75), UygulamaSuresi(ad: 'YouTube', dk: 20)];
  final okunan = <(DateTime, DateTime)>[];
  @override
  bool get destekleniyor => true;
  @override
  Future<bool> izinVarMi() async => izin;
  @override
  Future<bool> izinAc() async => true;
  @override
  Future<bool> uygulamaBilgisiAc() async => true;
  @override
  Future<List<UygulamaSuresi>?> kullanim(DateTime bas, DateTime bit) async {
    if (!izin) return null;
    okunan.add((bas, bit));
    return kullanimlar;
  }
}

class _Saglik implements SaglikKaynagi {
  Set<SaglikTuru> izinler = {};
  bool verir = true;
  final istenen = <Set<SaglikTuru>>[];
  final okunan = <Set<SaglikTuru>>[];
  SaglikOkuma okuma = const SaglikOkuma();
  @override
  bool get destekleniyor => true;
  @override
  Future<SaglikKaynakDurumu> durum() async => SaglikKaynakDurumu(hazirlik: SaglikHazirlik.hazir, izinler: izinler);
  @override
  Future<SaglikKaynakDurumu> izinIste(Set<SaglikTuru> turler) async {
    istenen.add(turler);
    if (verir) izinler = {...izinler, ...turler};
    return durum();
  }

  @override
  Future<SaglikOkuma?> oku(DateTime bas, DateTime bit, Set<SaglikTuru> turler) async {
    okunan.add(turler);
    return okuma;
  }

  @override
  Future<bool> izinAyariAc() async => true;
  @override
  Future<bool> magazaAc() async => true;
  @override
  Future<bool> saatUygulamasiAc() async => true;
}

class _Medya implements MediaStorage {
  _Medya(this.kok);
  final Directory kok;
  @override
  File resolve(String relativePath) => File('${kok.path}/$relativePath');
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

final simdi = DateTime(2026, 3, 11, 11, 46);
const ek = 'koc/2026/03/uyku.png';

void main() {
  late AppDatabase db;
  late _Tasiyici tr;
  late _Ekran ekran;
  late _Saglik saglik;
  late Directory kok;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    tr = _Tasiyici();
    ekran = _Ekran();
    saglik = _Saglik();
    kok = Directory.systemTemp.createTempSync('koc_saglik');
    File('${kok.path}/$ek')
      ..createSync(recursive: true)
      ..writeAsBytesSync(const [0x89, 0x50, 0x4E, 0x47, 0]);
  });
  tearDown(() async {
    await db.close();
    kok.deleteSync(recursive: true);
  });

  List<Object> ustler() => [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-x'))),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => simdi),
        kocMesajVarsayilanAcikProvider.overrideWithValue(true),
        mediaStorageProvider.overrideWithValue(_Medya(kok)),
        ekranSuresiKaynagiProvider.overrideWithValue(ekran),
        saglikKaynagiProvider.overrideWithValue(saglik),
      ];

  ProviderContainer kap([List<Object> ek = const []]) {
    final c = ProviderContainer(overrides: [...ustler(), ...ek].cast());
    addTearDown(c.dispose);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    return c;
  }

  Future<String> sor(ProviderContainer c, [String m = 'Telefonda ne kadar kaldım?']) async {
    await c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m);
    return baglami(tr.istekler.last);
  }

  group('ekran süresi koça gider', () {
    test('etüt ve oturum olmasa da günün uygulama uygulama süresi, mesaj anında ölçülerek', () async {
      final c = kap();
      final b = await sor(c);
      expect(b, contains('- 11.3 (00:00–11:46, gün sürüyor): 1 sa 35 dk; Instagram 1 sa 15 dk, YouTube 20 dk'));
      expect(b, contains('- 10.3: 1 sa 35 dk; Instagram 1 sa 15 dk'));
      expect(ekran.okunan, hasLength(olculenGecmisGun + 1));
      // Tamamlanan günler yeniden okunmaz; bugün okunur.
      await sor(c, 'Şimdi?');
      expect(ekran.okunan, hasLength(olculenGecmisGun + 2));
      expect(ekran.okunan.last, (DateTime(2026, 3, 11), simdi));
    });

    test('izin kapalıysa koç bunu bilir ve hiçbir şey okunmaz', () async {
      ekran.izin = false;
      expect(await sor(kap()), contains(ekranIzinYokMetni));
      expect(ekran.okunan, isEmpty);
    });

    test('kaydı kalmamış geçmiş gün "0 dk" diye yazılmaz', () async {
      ekran.kullanimlar = const [];
      final b = await sor(kap());
      expect(b, contains('- 11.3 (00:00–11:46, gün sürüyor): 0 dk'));
      expect(b, isNot(contains('- 10.3')));
    });
  });

  group('uyku, stres, hareket koça gider', () {
    test('kapalı başlar: veri olsa da istekte yoktur, Health Connect okunmaz', () async {
      final c = kap();
      await c.read(saglikDeposuProvider).ekrandanYaz(const SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: 401));
      saglik.izinler = SaglikTuru.values.toSet();
      expect(await c.read(saglikEsitleProvider)(), isFalse);
      expect(saglik.okunan, isEmpty);
      final b = await sor(c);
      expect(b, isNot(contains('## Uyku, stres ve hareket')));
      expect(jsonEncode(tr.istekler.last), isNot(contains('6 sa 41 dk')));
    });

    test('açılınca izinli türler okunur ve bağlama girer; kapatılınca çıkar', () async {
      final c = kap();
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari(uyku: true, hareket: true));
      saglik.izinler = {SaglikTuru.uyku, SaglikTuru.adim};
      saglik.okuma = SaglikOkuma(
        uyku: [HamUyku(bas: DateTime(2026, 3, 11, 0, 10), bit: DateTime(2026, 3, 11, 7), dk: 401, paket: 'com.huawei.health')],
        adim: const [('2026-03-11', 1200)],
      );
      expect(await c.read(saglikEsitleProvider)(), isTrue);
      expect(saglik.okunan.single, {SaglikTuru.uyku, SaglikTuru.adim});
      final b = await sor(c, 'Uykum nasıldı');
      expect(b, contains('- 2026-03-11 Çar (bugün, şu ana kadar): uyku 6 sa 41 dk (00:10–07:00) [Health Connect]; 1.200 adım'));
      // Ekran görüntüsünden okunanın sohbetteki satırı da paylaşım kapanınca gitmez.
      await c.read(kocSohbetDeposuProvider).ekle(rol: 'koc', metin: '• ${saglikIslemOneki}11 Mart, uyku 6 sa 41 dk\n• Yapılacaklara ekledim: test', kaynak: kocIslemKaynagi);
      await sor(c, 'Bir');
      expect(jsonEncode(tr.istekler.last), contains(saglikIslemOneki));
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari());
      await sor(c, 'İki');
      final hepsi = jsonEncode(tr.istekler.last);
      expect(hepsi, isNot(contains('6 sa 41 dk')));
      expect(hepsi, contains('Yapılacaklara ekledim: test'));
    });

    test('yarım kalan istek, paylaşım kapatıldıysa yeniden gitmez', () async {
      final c = kap([
        coachModelProvider.overrideWithValue(
            ClaudeCoachModel(client: ClaudeClient(transport: tr), anahtar: () async => const ApiKey('sk-ant-x'), bekle: (_) async {})),
      ]);
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari(uyku: true));
      tr.kop = true;
      await sor(c);
      expect(c.read(kocSohbetDenetleyiciProvider).yenidenDenenir, isTrue);
      final once = tr.istekler.length;
      tr.kop = false;
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari());
      await c.read(kocSohbetDenetleyiciProvider.notifier).yenidenDene();
      expect(tr.istekler, hasLength(once));
    });
  });

  group('uyku_stres_yaz', () {
    late ProviderContainer c;
    Future<KocAracCevabi> calistir(Map<String, Object?> g) =>
        c.read(kocAracYurutucuProvider).calistir('uyku_stres_yaz', {'ek': ek, 'gun': '2026-03-11', ...g}, oturum: 't');

    setUp(() async {
      c = kap();
      await c.read(kocSohbetDeposuProvider).ekle(rol: 'ogrenci', metin: 'uykum', ekler: const [ek]);
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari(uyku: true));
    });

    test('okuduğunu tarihi ve kaynağıyla yazar, öğrenciye gösterir', () async {
      final r = await calistir({'uyku': '06:41', 'yatti': '23:50', 'kalkti': '06:45', 'stres_ortalama': 34});
      expect(r.hata, isFalse, reason: r.metin);
      expect(r.ozet, 'Ekran görüntüsünden okudum: 11 Mart, uyku 6 sa 41 dk (23:50–06:45), stres ortalama 34');
      final g = (await c.read(saglikDeposuProvider).son()).single;
      expect((g.gun, g.kaynak, g.uykuDk, g.stresOrt), ('2026-03-11', healthSourceScreenshot, 401, 34.0));
      expect(g.uykuBas, DateTime(2026, 3, 10, 23, 50));
    });

    test('tutmayan ya da eksik okuma yazılmaz', () async {
      for (final g in <Map<String, Object?>>[
        {},
        {'uyku': '6,5'},
        {'uyku': '09:00', 'yatti': '01:00', 'kalkti': '06:00'},
        {'stres_ortalama': 60, 'stres_en_yuksek': 40},
        {'gun': '2026-03-12', 'uyku': '06:00'},
        {'ek': 'koc/2026/03/yok.png', 'uyku': '06:00'},
      ]) {
        expect((await calistir(g)).hata, isTrue, reason: '$g');
      }
      expect(await c.read(saglikDeposuProvider).son(), isEmpty);
    });

    test('elle düzeltilen gün korunur; paylaşım kapalıyken yalnız verilen uyku yazılır, stres yazılmaz', () async {
      await c.read(saglikDeposuProvider).duzelt('2026-03-11', uykuDk: 390);
      expect((await calistir({'uyku': '06:41'})).metin, contains('elle düzeltmişti'));
      expect(saglikSec(await c.read(saglikDeposuProvider).son()).single.uyku!.uykuDk, 390);
      await c.read(saglikDeposuProvider).ayarYaz(const SaglikAyari());
      expect((await calistir({'stres_ortalama': 40})).hata, isTrue);
      expect((await calistir({'gun': '2026-03-10', 'uyku': '06:00', 'verim': 84, 'stres_ortalama': 40})).hata, isFalse);
      final g = (await c.read(saglikDeposuProvider).son()).firstWhere((x) => x.gun == '2026-03-10');
      expect((g.kaynak, g.uykuDk, g.uykuVerim, g.stresOrt), (healthSourceSaid, 360, 84, null));
    });

    test('söylenen uyku görüntüsüz yazılır', () async {
      final r = await c.read(kocAracYurutucuProvider).calistir('uyku_stres_yaz', {'gun': '2026-03-11', 'uyku': '07:30'}, oturum: 't');
      expect((r.hata, r.ozet), (false, 'Uykunu kaydettim: 11 Mart, uyku 7 sa 30 dk'));
      expect((await c.read(saglikDeposuProvider).son()).single.kaynak, healthSourceSaid);
      expect((await c.read(kocAracYurutucuProvider).calistir('uyku_stres_yaz', {'gun': '2026-03-11', 'stres_ortalama': 40}, oturum: 't')).hata, isTrue);
    });
  });

  group('ekranlar', () {
    Future<void> bekle(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> ac(WidgetTester t, Widget w) async {
      t.view.physicalSize = const Size(420, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: ustler().cast(),
        child: MaterialApp(home: w is Scaffold || w is SaglikScreen ? w : Scaffold(body: SingleChildScrollView(child: w))),
      ));
      await bekle(t);
    }

    Future<void> kapat(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('hareket açılınca yalnız hareket izni istenir ve veri alınır', (t) async {
      await ac(t, const SaglikKarti());
      await t.tap(find.byKey(const Key('saglik-hareket')));
      await bekle(t);
      expect(saglik.istenen, [{SaglikTuru.adim, SaglikTuru.egzersiz}]);
      expect(saglik.okunan, [{SaglikTuru.adim, SaglikTuru.egzersiz}]);
      expect(find.byKey(const Key('saglik-izin')), findsNothing);
      expect(find.byKey(const Key('saglik-saat-yardim')), findsNothing);
      await kapat(t);
    });

    testWidgets('izin verilmezse yol gösterilir; saat uykusu yoksa ekran görüntüsü yolu anlatılır', (t) async {
      saglik.verir = false;
      await ac(t, const SaglikKarti());
      await t.tap(find.byKey(const Key('saglik-uyku')));
      await bekle(t);
      expect(find.textContaining('İzin verilmedi'), findsOneWidget);
      expect(find.text('Health Connect\'i aç'), findsOneWidget);
      saglik.verir = true;
      await t.tap(find.text('İzin ver'));
      await bekle(t);
      expect(find.byKey(const Key('saglik-izin')), findsNothing);
      await t.tap(find.byKey(const Key('saglik-saat-yardim')));
      await bekle(t);
      expect(find.textContaining('uyku ekranının görüntüsünü koça at'), findsOneWidget);
      await kapat(t);
    });

    testWidgets('kayıtlar: güne dokunup uyku düzeltilir', (t) async {
      await t.runAsync(() => db.into(db.saglikGunluk).insert(SaglikGunlukCompanion.insert(
          id: 'a', gun: '2026-03-11', kaynak: healthSourceScreenshot, createdAt: simdi, updatedAt: simdi, uykuToplamDk: const Value(401), stresOrtalama: const Value(34))));
      await ac(t, const SaglikScreen());
      expect(find.textContaining('6 sa 41 dk'), findsOneWidget);
      await t.tap(find.byKey(const Key('saglik-gun-2026-03-11')));
      await bekle(t);
      await t.enterText(find.byKey(const Key('saglik-dakika')), '10');
      await t.tap(find.byKey(const Key('saglik-kaydet')));
      await bekle(t);
      expect(find.textContaining('6 sa 10 dk'), findsOneWidget);
      expect(find.textContaining('elle düzeltildi'), findsOneWidget); // stres ekran görüntüsünden kalır
      await kapat(t);
    });

    testWidgets('ekran süresi kartı: izin yokken yardım hep ulaşılır, varken bugünü gösterir', (t) async {
      ekran.izin = false;
      await ac(t, const EkranSuresiKarti());
      expect(find.byKey(const Key('ekran-izin-yardim')), findsNothing);
      await t.tap(find.byKey(const Key('ekran-yardim-ac')));
      await t.pump();
      expect(find.byKey(const Key('ekran-izin-yardim')), findsOneWidget);
      await kapat(t);
      ekran.izin = true;
      await ac(t, const EkranSuresiKarti());
      expect(find.text('Bugün 1 sa 35 dk: Instagram 1 sa 15 dk, YouTube 20 dk'), findsOneWidget);
      await kapat(t);
    });

    testWidgets('işlem kartı: okunan uyku için Düzelt, geri alınacak iş yoksa Geri al yok', (t) async {
      var duzelt = 0;
      await ac(t, KocIslemKarti(metin: '• ${saglikIslemOneki}11 Mart, uyku 6 sa 41 dk', onGeriAl: null, onDuzelt: () => duzelt++));
      expect(find.text('Geri al'), findsNothing);
      await t.tap(find.text('Düzelt'));
      expect(duzelt, 1);
      await kapat(t);
    });
  });
}
