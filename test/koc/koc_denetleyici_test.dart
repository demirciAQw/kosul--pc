import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/domain/coach_model.dart' show CoachModel, KocIstek, KocToken, KocYanit;
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_kullanim.dart';
import 'package:kocum/features/health/data/health_repository.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

class _Transport implements ClaudeTransport {
  _Transport(this.metin);
  String metin;
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    String ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';
    final body = ev('message_start', {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 100, 'output_tokens': 1, 'cache_creation_input_tokens': 10, 'cache_read_input_tokens': 5}}}) +
        ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': metin}}) +
        ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 20}});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(body)));
  }
}

void main() {
  late AppDatabase db;
  late _Transport tr;
  late ProviderContainer c;
  var simdi = DateTime(2026, 11, 29, 14);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    tr = _Transport('Merhaba Ahmet.');
    simdi = DateTime(2026, 11, 29, 14);
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      clockProvider.overrideWithValue(() => simdi = simdi.add(const Duration(seconds: 1))),
    ]);
    // Riverpod 3: dinleyicisiz sağlayıcı duraklar; hepsini dinle.
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocSohbetProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    c.listen(kocKullanimProvider, (_, __) {});
    c.listen(kocHakkimdaProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  KocSohbetDenetleyici ctl() => c.read(kocSohbetDenetleyiciProvider.notifier);
  Future<List<(String, String, String)>> mesajlar() async => [for (final m in await c.read(kocSohbetDeposuProvider).hepsi()) (m.rol, m.kaynak, m.metin)];

  test('normal gönderim: Ahmet + koç mesajı, kullanım toplanır, okuma günlüğü sohbet', () async {
    await ctl().gonder('Selam koç');
    expect(await mesajlar(), [('ahmet', 'ben', 'Selam koç'), ('koc', 'claude', 'Merhaba Ahmet.')]);
    final k = await c.read(kocKullanimDeposuProvider).bugun();
    expect((k.istek, k.input, k.output, k.cacheCreation, k.cacheRead), (1, 100, 20, 10, 5));
    await ctl().gonder('Bir daha');
    final k2 = await c.read(kocKullanimDeposuProvider).bugun();
    expect((k2.istek, k2.input, k2.output), (2, 200, 40));
    final komutlar = [for (final r in await db.select(db.kocOkumaGunlugu).get()) '${r.kanal}:${r.komut}'];
    expect(komutlar.where((e) => e == 'uygulama:sohbet'), hasLength(2));
    expect(komutlar.where((e) => e == 'uygulama:ozet'), hasLength(2));
    // İstek: sistem 2 blok, ilkinde cache_control, ikinci mesajda geçmiş var.
    final j = tr.istekler.last;
    expect((j['system'] as List).first['cache_control'], {'type': 'ephemeral'});
    expect((j['messages'] as List).last['content'], 'Bir daha');
    expect(c.read(kocSohbetDenetleyiciProvider).gonderiyor, isFalse);
  });

  test('sınır doluyken taşıyıcı HİÇ çağrılmaz; yerel "bugünlük yeter" mesajı', () async {
    await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(gunlukSinir: 100));
    await c.read(kocKullanimDeposuProvider).ekle(const KocToken(input: 100));
    await ctl().gonder('Devam edelim');
    expect(tr.istekler, isEmpty);
    expect(await mesajlar(), [('ahmet', 'ben', 'Devam edelim'), ('koc', 'yerel', bugunlukYeterMetni)]);
    await ctl().ikinciGorus();
    expect(tr.istekler, isEmpty);
    expect((await mesajlar()).last, ('ikinci_gorus', 'yerel', bugunlukYeterMetni));
  });

  test('Hakkımda önerisi ayıklanır ama ONAYSIZ yazılmaz; kabul/geç', () async {
    tr.metin = 'Yorum.\n<hakkimda tur="olgu">11. sınıf</hakkimda><hakkimda tur="oruntu">Pazar 40 dk (n=6)</hakkimda>';
    await ctl().gonder('Merhaba');
    expect((await mesajlar()).last.$3, 'Yorum.');
    expect(await db.select(db.kocHakkimda).get(), isEmpty);
    final oneriler = c.read(kocSohbetDenetleyiciProvider).oneriler;
    expect(oneriler, hasLength(2));
    await ctl().oneriKabul(oneriler.first);
    final h = await db.select(db.kocHakkimda).get();
    expect((h.single.metin, h.single.tur, h.single.kaynak), ('11. sınıf', 'olgu', 'koc'));
    ctl().oneriGec(oneriler.last);
    expect(c.read(kocSohbetDenetleyiciProvider).oneriler, isEmpty);
    expect(await db.select(db.kocHakkimda).get(), hasLength(1));
  });

  test('gizli mesaj ve gizli Hakkımda isteğe girmez', () async {
    final sohbet = c.read(kocSohbetDeposuProvider);
    final eski = await sohbet.ekle(rol: 'ahmet', metin: 'ÇOK-GIZLI-MESAJ');
    await c.read(kocGizliDeposuProvider).ekle('koc_sohbet', eski.id);
    final h = await c.read(kocHakkimdaDeposuProvider).ekle('GIZLI-HAKKIMDA');
    await c.read(kocGizliDeposuProvider).ekle('koc_hakkimda', h);
    await c.read(kocHakkimdaDeposuProvider).ekle('görünür satır');
    await ctl().gonder('Yeni soru');
    final govde = jsonEncode(tr.istekler.single);
    expect(govde, isNot(contains('ÇOK-GIZLI-MESAJ')));
    expect(govde, isNot(contains('GIZLI-HAKKIMDA')));
    expect(govde, contains('görünür satır'));
    expect(govde, contains('Yeni soru'));
  });

  test('ikinci görüş: geçmişsiz tek mesaj, farklı kademe, ana geçmişe istek olarak girmez', () async {
    await ctl().gonder('İlk soru');
    await ctl().gonder('Asıl soru');
    tr.istekler.clear();
    tr.metin = 'Bence farklı.';
    await ctl().ikinciGorus();
    final j = tr.istekler.single;
    expect(j['model'], 'claude-opus-5-5'); // ana: sonnet -> ikinci: opus
    expect((j['messages'] as List), [{'role': 'user', 'content': 'Asıl soru'}]);
    expect(jsonEncode(j), isNot(contains('İlk soru')));
    expect((await mesajlar()).last, ('ikinci_gorus', 'claude', 'Bence farklı.'));
    // Sonraki ana istekte ikinci görüş geçmişe girmez.
    tr.istekler.clear();
    tr.metin = 'Tamam.';
    await ctl().gonder('Teşekkürler');
    expect(jsonEncode(tr.istekler.single), isNot(contains('Bence farklı.')));
    final komutlar = [for (final r in await db.select(db.kocOkumaGunlugu).get()) r.komut];
    expect(komutlar, contains('ikinci_gorus'));
  });

  test('ikinci görüş: soru yoksa hata; Ollama ayarı yerel olmayan adreste istek atmaz', () async {
    await ctl().ikinciGorus();
    expect(c.read(kocSohbetDenetleyiciProvider).hata, contains('önce bir soru'));
    await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(ikinciGorus: IkinciGorusKaynagi.ollama, ollamaAdres: '8.8.8.8'));
    await ctl().gonder('Soru');
    tr.istekler.clear();
    await ctl().ikinciGorus();
    expect(tr.istekler, isEmpty);
    expect(c.read(kocSohbetDenetleyiciProvider).hata, contains('yerel ağ'));
  });

  test('API hatası: mesaj yazılmaz, hata gösterilir, Ahmet mesajı kalır', () async {
    c.dispose();
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore()),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
    ]);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    await ctl().gonder('Selam');
    expect(tr.istekler, isEmpty);
    expect(c.read(kocSohbetDenetleyiciProvider).hata, contains('API anahtarı'));
    expect(await mesajlar(), [('ahmet', 'ben', 'Selam')]);
  });

  test('uyku özete yalnız saglik.rapora_dahil açıksa girer; ekBaglam değişken bloğa', () async {
    for (var i = 1; i <= 7; i++) {
      await db.customStatement("INSERT INTO saglik_gunluk (id, gun, uyku_toplam_dk, kaynak, created_at, updated_at) VALUES (?, ?, 420, 'manuel', 1, 1)", ['h$i', '2026-11-2$i'.substring(0, 10)]);
    }
    await ctl().gonder('a');
    expect(jsonEncode(tr.istekler.last), isNot(contains('Uyku:')));
    await HealthRepository(db).setIncludeInReport(true);
    await ctl().gonder('b', ekBaglam: 'Saat 01:00, geç oldu.');
    final sys = jsonEncode(tr.istekler.last['system']);
    expect(sys, contains('Uyku:'));
    expect((tr.istekler.last['system'] as List)[1]['text'], contains('## Ek bağlam\nSaat 01:00, geç oldu.'));
    expect((tr.istekler.last['system'] as List)[0]['text'], isNot(contains('01:00')));
  });

  test('çift gönderim: iki hızlı çağrı tek istek, tek Ahmet mesajı', () async {
    final f1 = ctl().gonder('birinci');
    final f2 = ctl().gonder('ikinci');
    await Future.wait([f1, f2]);
    expect(tr.istekler, hasLength(1));
    expect([for (final m in await mesajlar()) m.$1], ['ahmet', 'koc']);
  });

  test('Ollama ikinci görüşüne uyku verisi gitmez (ayar açık olsa da); Claude ikinci görüşüne gider', () async {
    for (var i = 1; i <= 7; i++) {
      await db.customStatement("INSERT INTO saglik_gunluk (id, gun, uyku_toplam_dk, kaynak, created_at, updated_at) VALUES (?, ?, 420, 'manuel', 1, 1)", ['h$i', '2026-11-0$i']);
    }
    await HealthRepository(db).setIncludeInReport(true);
    final sahte = _Sahte();
    c.dispose();
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      ikinciGorusModelProvider.overrideWithValue(sahte),
    ]);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    c.listen(kocSohbetProvider, (_, __) {});
    c.listen(kocKullanimProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
    await ctl().gonder('Soru');
    await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(ikinciGorus: IkinciGorusKaynagi.ollama));
    await ctl().ikinciGorus();
    expect(sahte.istekler, hasLength(1));
    expect(sahte.istekler.single.degisken, isNot(contains('Uyku:')));
    await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari());
    await ctl().ikinciGorus();
    expect(sahte.istekler.last.degisken, contains('Uyku:'));
  });
}

class _Sahte implements CoachModel {
  final istekler = <KocIstek>[];
  @override
  String get kaynak => 'ollama';
  @override
  Future<KocYanit> yanitla(KocIstek istek, {void Function(String parca)? onText}) async {
    istekler.add(istek);
    return const KocYanit(metin: 'tamam', model: 'sahte', kaynak: 'ollama');
  }
}
