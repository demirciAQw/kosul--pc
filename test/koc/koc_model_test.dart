import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_error.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/claude_api/domain/sse.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';

const secret = 'sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd';
const key = ApiKey(secret);

class FakeTransport implements ClaudeTransport {
  FakeTransport(this.respond);
  final FutureOr<ClaudeHttpResponse> Function(ClaudeRequest r) respond;
  final requests = <ClaudeRequest>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    requests.add(request);
    return respond(request);
  }
}

String sse(List<(String, Object)> events) => [for (final e in events) 'event: ${e.$1}\ndata: ${jsonEncode(e.$2)}\n\n'].join();

ClaudeHttpResponse ok(String body) => ClaudeHttpResponse(status: 200, headers: const {'request-id': 'req_abc'}, body: Stream.value(utf8.encode(body)));

final akis = sse([
  ('message_start', {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 120, 'output_tokens': 1, 'cache_creation_input_tokens': 700, 'cache_read_input_tokens': 33}}}),
  ('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Selam '}}),
  ('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'dostum'}}),
  ('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 42}}),
  ('message_stop', {'type': 'message_stop'}),
]);

KocIstek istek() => const KocIstek(kurallar: 'KURALLAR', degisken: 'DEGISKEN', mesajlar: [KocTur('user', 'merhaba'), KocTur('assistant', 'selam'), KocTur('user', 'soru')]);

void main() {
  group('buildClaudeChatRequest', () {
    test('model sabitleri', () {
      expect((claudeSonnetModel, claudeOpusModel, claudeFableModel), ('claude-sonnet-5-5', 'claude-opus-5-5', 'claude-fable-5-2'));
    });

    test('system blokları, istenen blokta cache_control, çok mesaj; thinking/temperature/top_p/top_k YOK', () {
      final r = buildClaudeChatRequest(
        key: key,
        model: claudeSonnetModel,
        system: const [ClaudeSystemBlock('A', cache: true), ClaudeSystemBlock('B')],
        messages: const [ClaudeChatMessage('user', 'u1'), ClaudeChatMessage('assistant', 'a1'), ClaudeChatMessage('user', 'u2')],
      );
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      expect(j['model'], 'claude-sonnet-5-5');
      final sys = j['system'] as List;
      expect(sys[0], {'type': 'text', 'text': 'A', 'cache_control': {'type': 'ephemeral'}});
      expect(sys[1], {'type': 'text', 'text': 'B'});
      expect((j['messages'] as List).map((m) => m['role']), ['user', 'assistant', 'user']);
      for (final yasak in ['thinking', 'temperature', 'top_p', 'top_k']) {
        expect(j.containsKey(yasak), isFalse, reason: yasak);
      }
      expect(j['stream'], isTrue);
      expect(j['output_config'], {'effort': 'medium'});
      // Mevcut davranış: yedek (fallback) başlığı ve alanı buildClaudeRequest ile aynı.
      expect(j['fallbacks'], 'default');
      expect(r.headers['anthropic-beta'], claudeFallbackBeta);
      expect(r.headers['anthropic-version'], claudeApiVersion);
      expect(r.headers['x-api-key'], secret);
      expect(r.toString(), isNot(contains(secret)));
    });

    test('önbelleksiz blok ve yedek kapalı', () {
      final r = buildClaudeChatRequest(
          key: key, model: claudeOpusModel, system: const [ClaudeSystemBlock('A')], messages: const [ClaudeChatMessage('user', 'x')], fallback: false, effort: 'low');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      expect((j['system'] as List).single.containsKey('cache_control'), isFalse);
      expect(j.containsKey('fallbacks'), isFalse);
      expect(r.headers.containsKey('anthropic-beta'), isFalse);
      expect(j['output_config'], {'effort': 'low'});
    });

    test('mevcut buildClaudeRequest DEĞİŞMEDİ: tek user mesajı, system yok', () {
      final j = jsonDecode(buildClaudeRequest(key: key, prompt: 'p').body) as Map<String, dynamic>;
      expect(j.containsKey('system'), isFalse);
      expect(j['model'], claudeModel);
      expect((j['messages'] as List).single, {'role': 'user', 'content': 'p'});
    });
  });

  group('SSE kullanım', () {
    test('message_start dört alanı verir; message_delta output_tokens üzerine yazar', () {
      final red = ClaudeStreamReducer();
      final p = SseParser();
      for (final e in p.add(akis)) {
        red.handle(e);
      }
      final u = red.result.usage!;
      expect((u.inputTokens, u.outputTokens, u.cacheCreationInputTokens, u.cacheReadInputTokens), (120, 42, 700, 33));
      expect(red.result.model, 'claude-sonnet-5-5');
      expect(red.result.text, 'Selam dostum');
    });

    test('usage olmayan akışta null; yalnız delta usage varsa output', () {
      final red = ClaudeStreamReducer();
      red.handle(const SseEvent('message_delta', '{"type":"message_delta","delta":{},"usage":{"output_tokens":9}}'));
      expect(red.result.usage!.outputTokens, 9);
      expect(red.result.usage!.inputTokens, 0);
      expect(ClaudeStreamReducer().result.usage, isNull);
    });
  });

  group('ClaudeClient.send ve ClaudeCoachModel', () {
    test('reply usage ve model taşır; ask hâlâ çalışır', () async {
      final t = FakeTransport((_) => ok(akis));
      final c = ClaudeClient(transport: t);
      final r = await c.ask(key, 'x');
      expect(r.text, 'Selam dostum');
      expect(r.usage!.cacheCreationInputTokens, 700);
      expect(r.model, 'claude-sonnet-5-5');
    });

    test('düzen: kurallar üstte önbellekli, değişen bağlam son sorudan sonra; modele göre kimlik', () async {
      final t = FakeTransport((_) => ok(akis));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key, model: KocModelSecimi.opus);
      final y = await m.yanitla(istek());
      final j = jsonDecode(t.requests.single.body) as Map<String, dynamic>;
      final sys = j['system'] as List;
      expect(sys, [
        {'type': 'text', 'text': 'KURALLAR', 'cache_control': {'type': 'ephemeral'}},
      ]);
      expect(j['model'], 'claude-opus-5-5');
      expect(j['messages'], [
        {'role': 'user', 'content': 'merhaba'},
        {'role': 'assistant', 'content': 'selam'},
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'soru', 'cache_control': {'type': 'ephemeral'}},
          ],
        },
        {'role': 'system', 'content': 'DEGISKEN'},
      ]);
      expect(j.containsKey('cache_control'), isFalse);
      expect(j.containsKey('thinking'), isFalse);
      expect(j.containsKey('temperature'), isFalse);
      expect(y.metin, 'Selam dostum');
      expect((y.token.input, y.token.output, y.token.cacheCreation, y.token.cacheRead), (120, 42, 700, 33));
      expect(y.kaynak, 'claude');
      expect(y.reddedildi, isFalse);
    });

    test('önbellek: ikinci turun başı birinci turunkiyle bayt bayt aynı; en çok 4 işaret', () {
      final m = ClaudeCoachModel(client: ClaudeClient(), anahtar: () async => key);
      Map<String, dynamic> kur(List<KocTur> t, String d) =>
          jsonDecode(m.istekKur(key, KocIstek(kurallar: 'K', degisken: d, yavas: 'Y', birSaat: true, proje: 'P', mesajlar: t)).body) as Map<String, dynamic>;
      final bir = kur(const [KocTur('user', 'a')], 'saat 10');
      final iki = kur(const [KocTur('user', 'a'), KocTur('assistant', 'b'), KocTur('user', 'c')], 'saat 11');
      expect(iki['system'], bir['system']);
      Object isaretsiz(Object c) => c is List ? [for (final b in c) {...(b as Map)}..remove('cache_control')] : [{'type': 'text', 'text': c}];
      expect(isaretsiz((iki['messages'] as List).first['content'] as Object), isaretsiz((bir['messages'] as List).first['content'] as Object));
      // Proje sonu, seyrek bağlam ve son soru; hepsi bir saatlik.
      expect([for (final b in iki['system'] as List) (b as Map)['text']], ['K', 'P', 'Y']);
      expect([for (final b in iki['system'] as List) (b as Map)['cache_control']], [null, {'type': 'ephemeral', 'ttl': '1h'}, {'type': 'ephemeral', 'ttl': '1h'}]);
      expect(RegExp('cache_control').allMatches(jsonEncode(iki)).length, 3);
    });

    test('model konuşma içi system mesajını kabul etmezse eski düzenle bir kez daha gider', () async {
      var n = 0;
      final t = FakeTransport((_) => n++ == 0
          ? ClaudeHttpResponse(status: 400, headers: const {}, body: Stream.value(utf8.encode('{"type":"error","error":{"type":"invalid_request_error","message":"role \'system\' is not supported on this model"}}')))
          : ok(akis));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key);
      expect((await m.yanitla(istek())).metin, 'Selam dostum');
      final j = jsonDecode(t.requests.last.body) as Map<String, dynamic>;
      expect((j['system'] as List).last, {'type': 'text', 'text': 'DEGISKEN'});
      expect((j['messages'] as List).map((e) => e['role']), ['user', 'assistant', 'user']);
      await m.yanitla(istek()); // bundan sonra doğrudan eski düzen
      expect(t.requests, hasLength(3));
    });

    test('durdur: akış yarıda kesilir, bağlantı kapanır, yeniden denenmez', () async {
      var kapandi = false;
      final govde = StreamController<List<int>>(onCancel: () => kapandi = true);
      final t = FakeTransport((_) => ClaudeHttpResponse(status: 200, headers: const {}, body: govde.stream));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key);
      final iptal = KocIptal();
      final yazi = StringBuffer();
      final f = m.yanitla(istek(), iptal: iptal, onText: (p) {
        yazi.write(p);
        iptal.iste();
      });
      govde.add(utf8.encode(akis.split('event: content_block_delta').take(2).join('event: content_block_delta')));
      await expectLater(f, throwsA(isA<KocDurduruldu>()));
      expect(yazi.toString(), 'Selam ');
      expect(kapandi, isTrue);
      expect(t.requests, hasLength(1));
      await govde.close();
    });

    test('durdur: yanıt başlamadan da beklemez', () async {
      final bekleyen = Completer<ClaudeHttpResponse>();
      final t = FakeTransport((_) => bekleyen.future);
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key);
      final iptal = KocIptal();
      final f = m.yanitla(istek(), iptal: iptal);
      iptal.iste();
      await expectLater(f, throwsA(isA<KocDurduruldu>()));
      bekleyen.complete(ok(akis));
    });

    test('anahtar yoksa istek GİTMEZ ve geçersiz anahtar hatası', () async {
      final t = FakeTransport((_) => ok(akis));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => null);
      await expectLater(m.yanitla(istek()), throwsA(isA<ClaudeApiException>().having((e) => e.kind, 'kind', ClaudeErrorKind.invalidKey)));
      expect(t.requests, isEmpty);
    });

    test('hata iletisi anahtarı ve metni sızdırmaz', () async {
      final t = FakeTransport((_) => ClaudeHttpResponse(status: 401, headers: const {}, body: Stream.value(utf8.encode('{"error":"$secret"}'))));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key);
      try {
        await m.yanitla(istek());
        fail('hata bekleniyordu');
      } on ClaudeApiException catch (e) {
        expect(e.toString(), isNot(contains(secret)));
        expect(e.message, isNot(contains(secret)));
      }
    });
  });

}
