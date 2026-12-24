import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_error.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_arac_tanimlari.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

String sse(List<Map<String, Object?>> events) => [for (final e in events) 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n'].join();

final _bas = {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 9, 'output_tokens': 1}}};
final _son = sse([
  _bas,
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Programını gördüm.'}},
  {'type': 'content_block_stop', 'index': 0},
  {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}},
  {'type': 'message_stop'},
]);

String _arac(Map<String, Object?> girdi) => sse([
      _bas,
      {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'tool_use', 'id': 'toolu_1', 'name': 'takvim_toplu_ekle', 'input': {}}},
      {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'input_json_delta', 'partial_json': jsonEncode(girdi)}},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 5}},
      {'type': 'message_stop'},
    ]);

class _Sahte implements ClaudeTransport {
  _Sahte(this.yanitlar);
  final List<Object> yanitlar;
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    final y = yanitlar[istekler.length - 1];
    if (y is Exception) throw y;
    if (y is ClaudeHttpResponse) return y;
    return ClaudeHttpResponse(status: 200, headers: const {'request-id': 'req_f'}, body: Stream.value(utf8.encode(y as String)));
  }
}

/// api.anthropic.com adresini yerel sunucuya bağlayan gerçek taşıyıcı.
IoClaudeTransport _yerel(int port, {Duration durgun = const Duration(seconds: 5), Duration bekleme = const Duration(seconds: 5)}) => IoClaudeTransport(
      istemci: () => HttpClient()..connectionFactory = (uri, proxyHost, proxyPort) => Socket.startConnect(InternetAddress.loopbackIPv4, port),
      yuklemeDurgun: durgun,
      yanitBekleme: bekleme,
    );

ClaudeRequest _istek(String metin) =>
    buildClaudeChatRequest(key: key, model: claudeSonnetModel, system: const [ClaudeSystemBlock('K')], messages: [ClaudeChatMessage('user', metin)]);

Future<ClaudeApiException> _hata(Future<Object?> f) async {
  try {
    await f;
  } on ClaudeApiException catch (e) {
    return e;
  }
  fail('hata bekleniyordu');
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('koc_foto'));
  tearDown(() => dir.deleteSync(recursive: true));

  const jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4];

  KocIstek istek(List<KocGorsel> g, {List<Map<String, Object?>>? calisan}) => KocIstek(
        kurallar: 'K',
        degisken: 'D',
        mesajlar: [KocTur('user', 'bu benim haftalık ders programım', gorseller: g)],
        araclar: kocAracTanimlari,
        aracCalistir: (ad, girdi) async {
          calisan?.add(girdi);
          return const KocAracCevabi('Eklenen: 1');
        },
      );

  ClaudeCoachModel model(ClaudeTransport t) => ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key, bekle: (_) async {});

  test('fotoğraf istekte: gerçek tür (.png adlı JPEG), görsel metinden önce, içerik bozulmadan', () async {
    final f = File('${dir.path}/ekran.png')..writeAsBytesSync(jpeg);
    final eksik = <String>[];
    final g = await kocEkYukle(f, yol: 'koc/2026/12/ekran.png', eksik: eksik);
    expect(eksik, isEmpty);
    final t = _Sahte([_son]);
    final y = await model(t).yanitla(istek([g!]));
    expect(y.metin, 'Programını gördüm.');
    final icerik = (t.istekler.single['messages'] as List).single['content'] as List;
    expect(icerik.map((b) => b['type']), ['text', 'image', 'text']);
    expect(icerik[1]['source'], {'type': 'base64', 'media_type': 'image/jpeg', 'data': base64Encode(jpeg)});
    expect(icerik.last['text'], 'bu benim haftalık ders programım');
  });

  test('gorselTuruBayttan', () {
    expect(gorselTuruBayttan(jpeg), 'image/jpeg');
    expect(gorselTuruBayttan(const [0x89, 0x50, 0x4E, 0x47, 0]), 'image/png');
    expect(gorselTuruBayttan(ascii.encode('GIF89a')), 'image/gif');
    expect(gorselTuruBayttan(ascii.encode('RIFF1234WEBPVP8 ')), 'image/webp');
    expect(gorselTuruBayttan(const [1, 2]), isNull);
  });

  test('araçlar yazıldıkça akar (eager_input_streaming); akışsız istekte alan yok', () {
    final akan = jsonDecode(model(_Sahte(const [])).istekKur(key, istek(const [])).body) as Map<String, dynamic>;
    expect((akan['tools'] as List).every((t) => t['eager_input_streaming'] == true), isTrue);
    final duz = jsonDecode(buildClaudeChatRequest(
      key: key, model: claudeSonnetModel, system: const [], messages: const [ClaudeChatMessage('user', 'x')], tools: kocAracTanimlari, stream: false,
    ).body) as Map<String, dynamic>;
    expect((duz['tools'] as List).any((t) => (t as Map).containsKey('eager_input_streaming')), isFalse);
  });

  test('şemaya uymayan araç girdisi çalıştırılmaz, koça nedeni döner', () async {
    final calisan = <Map<String, Object?>>[];
    final t = _Sahte([
      _arac({'ogeler': [{'tur': 'ders', 'baslik': 'Fizik', 'gunler': 'pazartesi', 'baslangic': '10:00', 'bitis': '10:40', 'kaynak': 'fotograf'}]}),
      _son,
    ]);
    await model(t).yanitla(istek(const [], calisan: calisan));
    expect(calisan, isEmpty);
    final sonuc = ((t.istekler[1]['messages'] as List).last['content'] as List).single as Map;
    expect(sonuc['is_error'], isTrue);
    expect(sonuc['content'], contains('girdi.ogeler[1].gunler'));
  });

  test('hata vermeden erken biten akış tam yanıt sayılmaz', () async {
    final yarim = sse([_bas, {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Prog'}}]);
    final e = await _hata(ClaudeClient(transport: _Sahte([yarim])).send(_istek('x')));
    expect(e.kind, ClaudeErrorKind.stream);
    expect(e.kod, 'akis-eksik');
    expect(e.message, contains('kod: akis-eksik, istek: req_f'));
  });

  test('yeniden denerken asıl neden yazar', () async {
    final adimlar = <String?>[];
    final t = _Sahte([
      const ClaudeApiException(ClaudeErrorKind.timeout, kod: 'yukleme'),
      ClaudeHttpResponse(status: 529, headers: const {}, body: const Stream.empty()),
      _son,
    ]);
    await model(t).yanitla(istek(const []), onAdim: adimlar.add);
    expect(adimlar, containsAllInOrder(['Yükleme takıldı, yeniden deniyor…', 'Claude şu an yoğun, yeniden deniyor…']));
  });

  test('400: yalnız sabit neden kodu, gövde metni ve anahtar sızmaz', () async {
    for (final (govde, kod) in [
      ('Your credit balance is too low SIRRIN', 'kredi'),
      ('messages.0.content.1.image.source: Image does not match media type SIRRIN', 'gorsel'),
      ('bilinmeyen SIRRIN', null),
    ]) {
      final t = _Sahte([ClaudeHttpResponse(status: 400, headers: const {'request-id': 'req_4'}, body: Stream.value(utf8.encode(govde)))]);
      final e = await _hata(ClaudeClient(transport: t).send(_istek('x')));
      expect(e.kind, ClaudeErrorKind.badRequest);
      expect(e.kod, kod);
      expect('${e.message}|$e', isNot(contains('SIRRIN')));
    }
  });

  group('gerçek soket', () {
    test('yavaş ama ilerleyen büyük yükleme tamamlanır; uzunluk bildirilir', () async {
      final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => srv.close(force: true));
      var gelen = 0;
      int? bildirilen;
      String? kodlama;
      srv.listen((r) async {
        bildirilen = r.contentLength;
        kodlama = r.headers.value('accept-encoding');
        await for (final c in r) {
          gelen += c.length;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        r.response.headers.set('request-id', 'req_yavas');
        r.response.add(utf8.encode(_son));
        await r.response.close();
      });
      final i = _istek('x' * (8 * 1024 * 1024));
      final y = await ClaudeClient(transport: _yerel(srv.port)).send(i);
      expect(y.text, 'Programını gördüm.');
      expect(gelen, utf8.encode(i.body).length);
      expect(bildirilen, gelen);
      expect(kodlama, 'identity');
    });

    test('hiç ilerlemeyen yükleme "yukleme" koduyla kesilir', () async {
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final acik = <Socket>[];
      addTearDown(() async {
        for (final s in acik) {
          s.destroy();
        }
        await srv.close();
      });
      srv.listen(acik.add); // bağlanır ama hiç okumaz
      final e = await _hata(ClaudeClient(transport: _yerel(srv.port, durgun: const Duration(milliseconds: 500))).send(_istek('x' * (32 * 1024 * 1024))));
      expect(e.kind, ClaudeErrorKind.timeout);
      expect(e.kod, 'yukleme');
      expect(e.message, contains('yüklenemedi'));
    });

    test('yanıt akarken kopma: akis-koptu ve istek kimliği', () async {
      final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => srv.close(force: true));
      srv.listen((r) async {
        await r.drain<void>();
        r.response.headers.set('request-id', 'req_kopan');
        r.response.contentLength = 100000;
        final s = await r.response.detachSocket();
        s.add(utf8.encode(sse([_bas])));
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        s.destroy();
      });
      final e = await _hata(ClaudeClient(transport: _yerel(srv.port)).send(_istek('foto')));
      expect(e.kind, ClaudeErrorKind.stream);
      expect(e.kod, 'akis-koptu');
      expect(e.requestId, 'req_kopan');
    });
  });
}
