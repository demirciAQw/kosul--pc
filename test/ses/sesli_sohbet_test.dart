// Sesli sohbet: dinler, koça gönderir, cevabı akarken cümle cümle okur, yeniden dinler. Sahte ses, sahte Claude.
import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/ses/presentation/sesli_sohbet_screen.dart';
import 'package:kocum/features/ses/ses_motoru.dart';
import 'package:kocum/features/ses/sesli_sohbet.dart';

import 'ses_yardimci.dart';

class _Tasiyici implements ClaudeTransport {
  final istekler = <String>[];
  var akis = StreamController<List<int>>();
  void _yaz(Map<String, Object?> o) => akis.add(utf8.encode('event: ${o['type']}\ndata: ${jsonEncode(o)}\n\n'));
  void metin(String s) => _yaz({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': s}});
  Future<void> bitir() async {
    _yaz({'type': 'content_block_stop', 'index': 0});
    _yaz({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 9}});
    _yaz({'type': 'message_stop'});
    await akis.close();
  }

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(request.body);
    akis = StreamController<List<int>>();
    _yaz({'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 10, 'output_tokens': 1}}});
    _yaz({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: akis.stream);
  }
}

void main() {
  late AppDatabase db;
  late _Tasiyici tr;
  late SahteSes ses;
  late ProviderContainer c;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    tr = _Tasiyici();
    ses = SahteSes();
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-api03-DENEME-1234567890abcd'))),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      clockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 14)),
      sesMotoruProvider.overrideWithValue(ses),
    ]);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(sesliSohbetProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });
  SesliDurum d() => c.read(sesliSohbetProvider);
  SesliSohbet s() => c.read(sesliSohbetProvider.notifier);
  Future<void> bekle(bool Function() f) async {
    for (var i = 0; i < 300 && !f(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(f(), isTrue, reason: '${d().adim} ${ses.okunan} ${d().hata}');
  }

  test('bir tur: söz gider, cevap akarken okunur, bitince yeniden dinler; yazı sohbette kalır', () async {
    await s().ac();
    expect(d().adim, SesliAdim.dinliyor);
    ses.olay(const SesKismi('limiti'));
    expect(d().duyulan, 'limiti');
    ses.olay(const SesSon('limiti nasıl çalışayım'));
    expect(d().adim, SesliAdim.dusunuyor);
    await bekle(() => tr.istekler.isNotEmpty);
    expect(tr.istekler.single, contains(jsonEncode(sesliBaglam).replaceAll('"', '')));
    tr.metin('Önce tanımı oku. Sonra on soru');
    await bekle(() => ses.okunan.length == 1);
    expect(ses.okunan.single.$1, 'Önce tanımı oku.');
    expect(d().adim, SesliAdim.konusuyor);
    tr.metin(' çöz.');
    await tr.bitir();
    await bekle(() => ses.okunan.length == 2);
    expect(ses.okunan.last.$1, 'Sonra on soru çöz.');
    ses.okundu();
    expect((d().adim, d().okunan), (SesliAdim.konusuyor, 'Sonra on soru çöz.'));
    final once = ses.dinleme;
    ses.okundu();
    await bekle(() => d().adim == SesliAdim.dinliyor);
    expect(ses.dinleme, once + 1);
    expect([for (final m in await c.read(kocSohbetDeposuProvider).hepsi()) (m.rol, m.metin)], [('ogrenci', 'limiti nasıl çalışayım'), ('koc', 'Önce tanımı oku. Sonra on soru çöz.')]);
  });

  test('yazılı mesaja sesli eki girmez', () async {
    final f = c.read(kocSohbetDenetleyiciProvider.notifier).gonder('limiti nasıl çalışayım');
    await bekle(() => tr.istekler.isNotEmpty);
    expect(tr.istekler.single, isNot(contains('Sesli konuşuyorsunuz')));
    tr.metin('Tamam.');
    await tr.bitir();
    await f;
  });

  test('sözü kesilince susar, hemen dinler; kesilen cevabın kalanı okunmaz', () async {
    await s().ac();
    ses.olay(const SesSon('bana uzun uzun anlat'));
    await bekle(() => tr.istekler.isNotEmpty);
    tr.metin('Birinci cümle. İkinci cümle. Üç');
    await bekle(() => ses.okunan.length == 2);
    await s().dokun();
    expect(ses.cagrilar, contains('sus'));
    expect(d().adim, SesliAdim.dinliyor);
    final n = ses.okunan.length;
    unawaited(tr.akis.close());
    await bekle(() => !c.read(kocSohbetDenetleyiciProvider).gonderiyor);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ses.okunan, hasLength(n));
    expect(d().adim, SesliAdim.dinliyor);
  });

  test('telefonun kendi cevabı da okunur, istek gitmez', () async {
    await s().ac();
    ses.olay(const SesSon('ödevlerim neler'));
    await bekle(() => ses.okunan.isNotEmpty);
    expect(ses.okunan.single.$1, contains('Açık ödevin'));
    expect(tr.istekler, isEmpty);
  });

  test('iki sessizlikte durur; ağ hatası söylenir; Türkçe ses yoksa cevap ekranda kalır', () async {
    await s().ac();
    ses.olay(const SesHata(SesHatasi.bos));
    await bekle(() => d().adim == SesliAdim.dinliyor && ses.dinleme == 2);
    ses.olay(const SesHata(SesHatasi.bos));
    await bekle(() => d().adim == SesliAdim.durakladi);
    expect(d().hata, isNull);
    await s().dokun();
    ses.olay(const SesHata(SesHatasi.ag));
    await bekle(() => d().adim == SesliAdim.durakladi);
    expect(d().hata, SesHatasi.ag.metin);
    await s().dokun();
    ses.olay(const SesSon('ödevlerim neler'));
    await bekle(() => ses.okunan.isNotEmpty);
    ses.okundu(dilYok: true);
    await bekle(() => d().adim == SesliAdim.durakladi);
    expect((d().sesYok, d().okunan), (true, ses.okunan.single.$1));
  });

  testWidgets('ekran: durum yazar, arkaya gidince mikrofon kapanır, kapanınca ses bırakılır', (t) async {
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SesliSohbetScreen())));
    await t.pump();
    await t.pump();
    expect(find.text('Dinliyorum'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(find.text('Mikrofon kapalı'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }
    expect(ses.cagrilar, containsAllInOrder(['sus', 'birak', 'ekran:false']));
    expect(d().adim, SesliAdim.kapali);
  });
}
