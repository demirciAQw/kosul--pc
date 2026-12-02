import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_error.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/claude_api/domain/sse.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/data/ollama_coach_model.dart';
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
  ('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Ahmet'}}),
  ('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 42}}),
  ('message_stop', {'type': 'message_stop'}),
]);

KocIstek istek() => const KocIstek(kurallar: 'KURALLAR', degisken: 'DEGISKEN', mesajlar: [KocTur('user', 'merhaba'), KocTur('assistant', 'selam'), KocTur('user', 'soru')]);

void main() {
  group('buildClaudeChatRequest', () {
    test('model sabitleri', () {
      expect((claudeSonnetModel, claudeOpusModel, claudeFableModel), ('claude-sonnet-5-5', 'claude-opus-5-5', 'claude-fable-5-2'));
    });

    test('system blokları, yalnız ilkinde cache_control, çok mesaj; thinking/temperature/top_p/top_k YOK', () {
      final r = buildClaudeChatRequest(
        key: key,
        model: claudeSonnetModel,
        system: const [ClaudeSystemBlock('A', cache: true), ClaudeSystemBlock('B', cache: true)],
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
      expect(red.result.text, 'Selam Ahmet');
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
      expect(r.text, 'Selam Ahmet');
      expect(r.usage!.cacheCreationInputTokens, 700);
      expect(r.model, 'claude-sonnet-5-5');
    });

    test('ilk sistem bloğu cache_control ephemeral; ikincisi değil; modele göre kimlik', () async {
      final t = FakeTransport((_) => ok(akis));
      final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key, model: KocModelSecimi.opus);
      final y = await m.yanitla(istek());
      final j = jsonDecode(t.requests.single.body) as Map<String, dynamic>;
      final sys = j['system'] as List;
      expect(sys, hasLength(2));
      expect(sys[0]['cache_control'], {'type': 'ephemeral'});
      expect(sys[0]['text'], 'KURALLAR');
      expect(sys[1].containsKey('cache_control'), isFalse);
      expect(sys[1]['text'], 'DEGISKEN');
      expect(j['model'], 'claude-opus-5-5');
      expect((j['messages'] as List).map((e) => e['content']), ['merhaba', 'selam', 'soru']);
      expect(j.containsKey('thinking'), isFalse);
      expect(j.containsKey('temperature'), isFalse);
      expect(y.metin, 'Selam Ahmet');
      expect((y.token.input, y.token.output, y.token.cacheCreation, y.token.cacheRead), (120, 42, 700, 33));
      expect(y.kaynak, 'claude');
      expect(y.reddedildi, isFalse);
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

  group('OllamaCoachModel', () {
    late HttpServer sunucu;
    late List<Map<String, dynamic>> gelen;
    var durum = 200;
    var yanit = <String, Object?>{'message': {'role': 'assistant', 'content': 'yerel cevap'}, 'prompt_eval_count': 11, 'eval_count': 22};

    setUp(() async {
      gelen = [];
      durum = 200;
      sunucu = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      sunucu.listen((r) async {
        gelen.add({'yol': r.uri.path, 'yontem': r.method, 'govde': jsonDecode(await utf8.decoder.bind(r).join())});
        r.response.statusCode = durum;
        r.response.write(jsonEncode(yanit));
        await r.response.close();
      });
    });
    tearDown(() => sunucu.close(force: true));

    test('POST /api/chat stream:false, sistem+mesajlar, kullanım okunur', () async {
      final m = OllamaCoachModel(adres: '127.0.0.1:${sunucu.port}', model: 'llama3.1', allowLoopback: true);
      final y = await m.yanitla(istek());
      expect(y.metin, 'yerel cevap');
      expect((y.token.input, y.token.output, y.kaynak, y.model), (11, 22, 'ollama', 'llama3.1'));
      final g = gelen.single;
      expect((g['yol'], g['yontem']), ('/api/chat', 'POST'));
      final b = g['govde'] as Map;
      expect(b['stream'], false);
      expect(b['model'], 'llama3.1');
      final ms = b['messages'] as List;
      expect(ms.first['role'], 'system');
      expect(ms.first['content'], contains('KURALLAR'));
      expect(ms.first['content'], contains('DEGISKEN'));
      expect(ms.skip(1).map((e) => e['role']), ['user', 'assistant', 'user']);
    });

    test('yerel olmayan adres ve geri döngü (izinsiz) reddedilir; istek atılmaz', () async {
      for (final adres in ['8.8.8.8', 'ornek.com', '100.64.1.2', '127.0.0.1:${sunucu.port}', '']) {
        await expectLater(
          OllamaCoachModel(adres: adres, model: 'm').yanitla(istek()),
          throwsA(isA<OllamaHatasi>().having((e) => e.tur, 'tur', OllamaHataTuru.adres)),
          reason: adres,
        );
      }
      expect(gelen, isEmpty);
    });

    test('HTTP hatası ve bozuk yanıt sabit iletiyle; yanıt gövdesi sızmaz', () async {
      final m = OllamaCoachModel(adres: '127.0.0.1:${sunucu.port}', model: 'x', allowLoopback: true);
      durum = 500;
      await expectLater(m.yanitla(istek()), throwsA(isA<OllamaHatasi>().having((e) => e.durum, 'durum', 500)));
      durum = 200;
      yanit = {'message': 'bozuk'};
      await expectLater(m.yanitla(istek()), throwsA(isA<OllamaHatasi>().having((e) => e.tur, 'tur', OllamaHataTuru.yanit)));
      yanit = {'message': {'content': 'ok'}};
    });

    test('ulaşılamayan adres ağ hatası', () async {
      final port = sunucu.port;
      await sunucu.close(force: true);
      await expectLater(
        OllamaCoachModel(adres: '127.0.0.1:$port', model: 'x', allowLoopback: true).yanitla(istek()),
        throwsA(isA<OllamaHatasi>().having((e) => e.tur, 'tur', OllamaHataTuru.ag)),
      );
    });
  });
}
