import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/koc_arka_plan.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/yapilacaklar/yapilacak_providers.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

String _sse(List<Map<String, Object?>> events) => [for (final e in events) 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n'].join();
final _bas = {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 10, 'output_tokens': 1}}};

String _metin(String m) => _sse([
      _bas,
      {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
      {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': m}},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}},
    ]);

/// Düşünme bloğu + iki yapılacak (aynı anda iki araç).
final _ikiArac = _sse([
  _bas,
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking', 'thinking': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'signature_delta', 'signature': 'IMZA'}},
  {'type': 'content_block_stop', 'index': 0},
  for (final (i, b) in const [(1, 'Kimya'), (2, 'Fizik')]) ...[
    {'type': 'content_block_start', 'index': i, 'content_block': {'type': 'tool_use', 'id': 'toolu_$i', 'name': 'yapilacak_ekle', 'input': {}}},
    {'type': 'content_block_delta', 'index': i, 'delta': {'type': 'input_json_delta', 'partial_json': jsonEncode({'baslik': b, 'tur': 'odev'})}},
    {'type': 'content_block_stop', 'index': i},
  ],
  {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 20}},
]);

const _kopuk = '';

class _Transport implements ClaudeTransport {
  _Transport(this.yanitlar);
  final List<String> yanitlar;
  final istekler = <Map<String, dynamic>>[];
  Completer<void>? bekle;

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    await bekle?.future;
    final y = istekler.length <= yanitlar.length ? yanitlar[istekler.length - 1] : _kopuk;
    if (y == _kopuk) throw const SocketException('koptu');
    return ClaudeHttpResponse(status: 200, headers: const {'request-id': 'req_b'}, body: Stream.value(utf8.encode(y)));
  }
}

class _ArkaPlan implements KocArkaPlan {
  final cagrilar = <String>[];
  @override
  void basla() => cagrilar.add('basla');
  @override
  void bitir() => cagrilar.add('bitir');
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late File dosya;
  late DateTime simdi;
  final kaplar = <ProviderContainer>[];

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    dir = Directory.systemTemp.createTempSync('koc_bekleyen');
    dosya = File('${dir.path}/koc_bekleyen.json');
    simdi = DateTime(2026, 12, 24, 20);
  });
  tearDown(() async {
    for (final c in kaplar) {
      c.dispose();
    }
    kaplar.clear();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  /// Yeni "uygulama açılışı": aynı veritabanı ve dosya, sıfırdan bellek.
  Future<ProviderContainer> ac(_Transport t, {KocArkaPlan arka = const KocArkaPlanYok()}) async {
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: t)),
      coachModelProvider.overrideWith((ref) => ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key, bekle: (_) async {})),
      clockProvider.overrideWithValue(() => simdi = simdi.add(const Duration(seconds: 1))),
      kocBekleyenDosyaProvider.overrideWithValue(dosya),
      kocArkaPlanProvider.overrideWithValue(arka),
    ]);
    kaplar.add(c);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
    return c;
  }

  KocSohbetDenetleyici ctl(ProviderContainer c) => c.read(kocSohbetDenetleyiciProvider.notifier);
  Future<List<(String, String)>> mesajlar(ProviderContainer c) async => [for (final m in await c.read(kocSohbetDeposuProvider).hepsi()) if (m.kaynak != kocIslemKaynagi) (m.rol, m.metin)];

  test('arkadayken kopan cevap öne dönünce KENDİLİĞİNDEN sürer; mesaj iki kez yazılmaz', () async {
    final t = _Transport([_kopuk, _kopuk, _kopuk, _metin('Buradayım.')]);
    final c = await ac(t);
    await ctl(c).gonder('Selam');
    expect(c.read(kocSohbetDenetleyiciProvider).yenidenDenenir, isTrue);
    expect(dosya.existsSync(), isTrue);
    await ctl(c).oneGeldi();
    expect(await mesajlar(c), [('ogrenci', 'Selam'), ('koc', 'Buradayım.')]);
    final d = c.read(kocSohbetDenetleyiciProvider);
    expect((d.hata, d.yenidenDenenir, d.gonderiyor), (null, false, false));
    expect(d.sure!.istek, 4);
    expect(dosya.existsSync(), isFalse);
    await ctl(c).oneGeldi(); // bekleyen yok
    expect(t.istekler, hasLength(4));
  });

  test('sürekli hata: kendiliğinden en çok 3 kez denenir', () async {
    final t = _Transport(const []);
    final c = await ac(t);
    await ctl(c).gonder('Selam');
    for (var i = 0; i < 6; i++) {
      await ctl(c).oneGeldi();
    }
    expect(t.istekler, hasLength(3 * (1 + 3)));
    expect(c.read(kocSohbetDenetleyiciProvider).yenidenDenenir, isTrue);
  });

  test('araçlardan sonra uygulama KAPANDI: açılışta sürer, araçlar yeniden çalışmaz, istek aynı geçmişle gider', () async {
    final t1 = _Transport([_ikiArac]);
    final c1 = await ac(t1);
    await ctl(c1).gonder('Kimya ve fizik ödevim var');
    expect(await c1.read(yapilacakDeposuProvider).hepsi(), hasLength(2));
    expect(dosya.readAsStringSync(), isNot(contains('SIRRIN')));

    final t2 = _Transport([_metin('İkisini de listene ekledim.')]);
    final c2 = await ac(t2);
    await ctl(c2).oneGeldi();
    expect(t2.istekler, hasLength(1));
    expect(t2.istekler.single['messages'], t1.istekler.last['messages']);
    expect(t2.istekler.single['system'], t1.istekler.last['system']);
    expect(await c2.read(yapilacakDeposuProvider).hepsi(), hasLength(2));
    expect(await mesajlar(c2), [('ogrenci', 'Kimya ve fizik ödevim var'), ('koc', 'İkisini de listene ekledim.')]);
    expect(dosya.existsSync(), isFalse);
  });

  test('iki aracın ARASINDA kapandı: yalnız kalan araç çalışır', () async {
    final t1 = _Transport([_ikiArac]);
    final c1 = await ac(t1);
    await ctl(c1).gonder('Ödevlerim var');
    // Diskteki hali ikinci araçtan önceye al.
    final j = jsonDecode(dosya.readAsStringSync()) as Map<String, dynamic>;
    final d = j['devam'] as Map<String, dynamic>;
    final ek = d['ek'] as List;
    final sonuclar = (ek[1]['icerik'] as List).cast<Map<String, dynamic>>();
    d
      ..['asistan'] = ek[0]['icerik']
      ..['araclar'] = [
        {'id': 'toolu_1', 'ad': 'yapilacak_ekle', 'girdi': {'baslik': 'Kimya', 'tur': 'odev'}, 'hata': false},
        {'id': 'toolu_2', 'ad': 'yapilacak_ekle', 'girdi': {'baslik': 'Fizik', 'tur': 'odev'}, 'hata': false},
      ]
      ..['sonuclar'] = {'toolu_1': sonuclar[0]}
      ..['ek'] = <Object?>[]
      ..['dongu'] = 0;
    dosya.writeAsStringSync(jsonEncode(j));

    final t2 = _Transport([_metin('Tamam.')]);
    final c2 = await ac(t2);
    await ctl(c2).oneGeldi();
    final basliklar = [for (final y in await c2.read(yapilacakDeposuProvider).hepsi()) y.baslik]..sort();
    expect(basliklar, ['Fizik', 'Fizik', 'Kimya'], reason: 'Kimya yeniden çalışmadı');
    final son = ((t2.istekler.single['messages'] as List).last as Map)['content'] as List;
    expect(son.map((s) => (s as Map)['tool_use_id']), ['toolu_1', 'toolu_2']);
  });

  test('cevap yazılmış ama dosya kalmışsa ikinci cevap istenmez', () async {
    final t1 = _Transport(const []);
    final c1 = await ac(t1);
    await ctl(c1).gonder('Selam');
    final j = jsonDecode(dosya.readAsStringSync()) as Map<String, dynamic>;
    await c1.read(kocSohbetDeposuProvider).ekle(rol: 'koc', metin: 'Cevap', kaynak: 'claude', id: j['cevap'] as String);
    final t2 = _Transport([_metin('İkinci')]);
    final c2 = await ac(t2);
    await ctl(c2).oneGeldi();
    expect(t2.istekler, isEmpty);
    expect(dosya.existsSync(), isFalse);
  });

  test('sonradan bir kayıt gizlendiyse saklanan istek GİTMEZ', () async {
    final c1 = await ac(_Transport(const []));
    await ctl(c1).gonder('Selam');
    await c1.read(kocGizliDeposuProvider).ekle('question_cards', 'q1');
    final t2 = _Transport([_metin('x')]);
    final c2 = await ac(t2);
    await ctl(c2).oneGeldi();
    expect(t2.istekler, isEmpty);
    expect(dosya.existsSync(), isFalse);
  });

  test('uygulama açıkken gizlenen kayıt ya da silinen mesaj: yarım istek yeniden GİTMEZ', () async {
    for (final gizle in [true, false]) {
      final t = _Transport(const []);
      final c = await ac(t);
      await ctl(c).gonder('Selam');
      final m = (await c.read(kocSohbetDeposuProvider).hepsi()).last;
      if (gizle) {
        await c.read(kocGizliDeposuProvider).ekle('koc_sohbet', m.id);
      } else {
        await c.read(kocSohbetDeposuProvider).sil(m.id);
      }
      await ctl(c).oneGeldi();
      expect(t.istekler, hasLength(3), reason: 'yalnız ilk gönderimin denemeleri');
      expect(c.read(kocSohbetDenetleyiciProvider).yenidenDenenir, isFalse);
      expect(dosya.existsSync(), isFalse);
    }
  });

  test('30 dakikadan eski: kendiliğinden gitmez, Yeniden dene ile sürer', () async {
    final c1 = await ac(_Transport(const []));
    await ctl(c1).gonder('Selam');
    simdi = simdi.add(const Duration(hours: 1));
    final t2 = _Transport([_metin('Geç oldu ama buradayım.')]);
    final c2 = await ac(t2);
    await ctl(c2).oneGeldi();
    expect(t2.istekler, isEmpty);
    expect(c2.read(kocSohbetDenetleyiciProvider).yenidenDenenir, isTrue);
    await ctl(c2).yenidenDene();
    expect((await mesajlar(c2)).last, ('koc', 'Geç oldu ama buradayım.'));
  });

  test('bozuk dosya sohbeti bozmaz', () async {
    dosya.writeAsStringSync('{bozuk');
    final t = _Transport([_metin('Merhaba.')]);
    final c = await ac(t);
    await ctl(c).oneGeldi();
    expect(t.istekler, isEmpty);
    await ctl(c).gonder('Selam');
    expect((await mesajlar(c)).last, ('koc', 'Merhaba.'));
  });

  test('servis yalnız cevap beklenirken açılır, cevap gelince kapanır', () async {
    final arka = _ArkaPlan();
    final t = _Transport([_metin('Tamam.')])..bekle = Completer<void>();
    final c = await ac(t, arka: arka);
    ctl(c).arkayaGidiyor();
    expect(arka.cagrilar, isEmpty);
    final f = ctl(c).gonder('Selam');
    ctl(c).arkayaGidiyor();
    expect(arka.cagrilar, ['basla']);
    t.bekle!.complete();
    await f;
    expect(arka.cagrilar.last, 'bitir');
  });

  test('Hızlı cevap: effort low; varsayılan medium', () async {
    final t = _Transport([_metin('a'), _metin('b')]);
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: t)),
    ]);
    kaplar.add(c);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    final a = await c.read(kocAyarlarProvider.future);
    await ctl(c).gonder('bir');
    await c.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(hizli: true));
    await ctl(c).gonder('iki');
    expect(t.istekler.map((i) => (i['output_config'] as Map)['effort']), ['medium', 'low']);
    expect((await c.read(kocAyarDeposuProvider).oku()).hizli, isTrue);
  });

  group('bağlantı', () {
    test('art arda istekler aynı bağlantıyı kullanır', () async {
      final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => srv.close(force: true));
      final kapilar = <int>{};
      srv.listen((r) async {
        kapilar.add(r.connectionInfo!.remotePort);
        await r.drain<void>();
        r.response.add(utf8.encode(_metin('ok')));
        await r.response.close();
      });
      final istemci = ClaudeClient(
          transport: IoClaudeTransport(istemci: () => HttpClient()..connectionFactory = (u, h, p) => Socket.startConnect(InternetAddress.loopbackIPv4, srv.port)));
      final istek = buildClaudeChatRequest(key: key, model: claudeSonnetModel, system: const [ClaudeSystemBlock('K')], messages: const [ClaudeChatMessage('user', 'x')]);
      for (var i = 0; i < 3; i++) {
        expect((await istemci.send(istek)).text, 'ok');
      }
      expect(kapilar, hasLength(1));
    });

    test('dondurulma: geçen süre sessizlik sayılmaz, dönünce kısa süre beklenir', () async {
      var saat = 0;
      final kaynak = StreamController<List<int>>();
      final gelen = <int>[];
      final hata = Completer<Object>();
      // adım 5 ms (100 / 20); donma eşiği 15 sn.
      sessizlikBekcisi(kaynak.stream, const Duration(milliseconds: 100), uyanma: const Duration(milliseconds: 40), simdiMs: () => saat)
          .listen((c) => gelen.addAll(c), onError: (Object e) => hata.complete(e));
      kaynak.add([1]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      saat += 10 * 60 * 1000; // 10 dakika dondu
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(hata.isCompleted, isFalse, reason: 'dönünce hemen kesilmez');
      kaynak.add([2]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(gelen, [1, 2]);
      expect(await hata.future.timeout(const Duration(seconds: 5)), isA<TimeoutException>());
      await kaynak.close();
    });
  });
}
