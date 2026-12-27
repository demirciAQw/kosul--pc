// Koçun yönergesi: değişen metin isteğe girer, güncelleme ve teknik kurallar ondan etkilenmez, Sıfırla özgüne döner.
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
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/domain/koc_sistem_istemi.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_yonerge_screen.dart';

class _Tasiyici implements ClaudeTransport {
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    String ev(Object o) => 'event: ${(o as Map)['type']}\ndata: ${jsonEncode(o)}\n\n';
    return ClaudeHttpResponse(
        status: 200,
        headers: const {},
        body: Stream.value(utf8.encode(ev({'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 1, 'output_tokens': 1}}}) +
            ev({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Tamam.'}}) +
            ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 1}}))));
  }
}

Future<AppDatabase> _ac() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

void main() {
  test('depo: boş ve çok uzun metin yazılmaz; özgünün aynısı kayıt bırakmaz', () async {
    final d = KocAyarDeposu(await _ac());
    expect(await d.yonergeOku(), isNull);
    await d.yonergeYaz('  Bana sert davran. ');
    expect(await d.yonergeOku(), 'Bana sert davran.');
    expect(() => d.yonergeYaz('  '), throwsArgumentError);
    expect(() => d.yonergeYaz('x' * (kocYonergeEnUzun + 1)), throwsArgumentError);
    await d.yonergeYaz('$kocYonergeOzgun\n');
    expect(await d.yonergeOku(), isNull);
    await d.yonergeYaz('y');
    await d.yonergeSifirla();
    expect(await d.yonergeOku(), isNull);
    expect(kocYonergeOzgun.length, lessThan(kocYonergeEnUzun));
  });

  test('sohbet isteği: önce özgün, değişince öğrencinin metni, sıfırlanınca yine özgün; teknik kurallar hep var', () async {
    final db = await _ac();
    final tr = _Tasiyici();
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd'))),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 28, 18)),
    ]);
    addTearDown(c.dispose);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
    Future<String> sistem(String m) async {
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m);
      return [for (final b in tr.istekler.last['system'] as List) (b as Map)['text']].join('\n');
    }

    final ilk = await sistem('a');
    expect(ilk, contains(kocYonergeIngilizce));
    await c.read(kocAyarDeposuProvider).yonergeYaz('Bana emoji ile yaz.');
    final ikinci = await sistem('b');
    expect(ikinci, contains('Bana emoji ile yaz.'));
    expect(ikinci, isNot(contains(kocYonergeIngilizce)));
    expect(ikinci, contains(kocTeknikKurallar.trim()));
    await c.read(kocAyarDeposuProvider).yonergeSifirla();
    expect(await sistem('c'), contains(kocYonergeIngilizce));
  });

  testWidgets('ekran: metin görünür ve değişir; Sıfırla bir kez sorar; kaydetmeden çıkış sorulur', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    late AppDatabase db;
    await t.runAsync(() async => db = await _ac());
    final d = KocAyarDeposu(db);
    Future<void> otur() async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<String?> kayit() async {
      String? s;
      await t.runAsync(() async => s = await d.yonergeOku());
      return s;
    }

    await t.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const KocYonergeScreen())), child: const Text('aç')))),
      ),
    ));
    await t.tap(find.text('aç'));
    await otur();
    TextField alan() => t.widget<TextField>(find.byKey(const Key('yonerge-metin')));
    expect(alan().controller!.text, kocYonergeOzgun);
    expect(t.widget<TextButton>(find.byKey(const Key('yonerge-sifirla'))).onPressed, isNull, reason: 'değişmemişken sıfırlanacak bir şey yok');

    alan().controller!.text = 'Kısa yaz.';
    await otur();
    await t.ensureVisible(find.byKey(const Key('yonerge-kaydet')));
    await t.tap(find.byKey(const Key('yonerge-kaydet')));
    await otur();
    expect(await kayit(), 'Kısa yaz.');

    alan().controller!.text = 'Yarım kalan';
    await otur();
    final NavigatorState nav = t.state(find.byType(Navigator).first);
    await nav.maybePop();
    await otur();
    expect(find.text('Kaydetmeden çıkılsın mı?'), findsOneWidget);
    await t.tap(find.text('Vazgeç'));
    await otur();

    await t.tap(find.byKey(const Key('yonerge-sifirla')));
    await otur();
    expect(await kayit(), 'Kısa yaz.', reason: 'onaydan önce silinmez');
    await t.tap(find.byKey(const Key('yonerge-onay')));
    await otur();
    expect(await kayit(), isNull);
    expect(alan().controller!.text, kocYonergeOzgun);
    await t.pumpWidget(const SizedBox());
    await otur(); // sorgu akışları sahte saatte kapanır; beklenmezse veritabanı kapanamaz
  });
}
