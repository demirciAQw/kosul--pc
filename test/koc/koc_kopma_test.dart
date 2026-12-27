import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_error.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_arac_tanimlari.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

/// Sırayla verilen davranışlar: tam yanıt, yarıda kopan akış ya da bağlanamama.
sealed class Davranis {}

class Tam extends Davranis {
  Tam(this.govde);
  final String govde;
}

class Kopuk extends Davranis {
  Kopuk(this.parca);
  final String parca;
}

class Baglanamaz extends Davranis {}

class SahneTransport implements ClaudeTransport {
  SahneTransport(this.sahne);
  final List<Davranis> sahne;
  final istekler = <Map<String, dynamic>>[];

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    final d = sahne[istekler.length - 1];
    const h = {'request-id': 'req_test1'};
    return switch (d) {
      Tam(:final govde) => ClaudeHttpResponse(status: 200, headers: h, body: Stream.value(utf8.encode(govde))),
      Kopuk(:final parca) => ClaudeHttpResponse(status: 200, headers: h, body: _kopuk(parca)),
      Baglanamaz() => throw const SocketException('bağlanamadı'),
    };
  }

  static Stream<List<int>> _kopuk(String parca) async* {
    yield utf8.encode(parca);
    throw const HttpException('Connection closed while receiving data');
  }
}

String sse(List<Map<String, Object?>> events) => [for (final e in events) 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n'].join();

final _bas = {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 100, 'output_tokens': 1}}};
final _metinBas = [
  _bas,
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Bakıyorum.'}},
  {'type': 'content_block_stop', 'index': 0},
];
final _aracBas = [
  {'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'tool_use', 'id': 'toolu_1', 'name': 'takvim_toplu_ekle', 'input': {}}},
  {'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'input_json_delta', 'partial_json': '{"ogeler": [{"tur": "ders", "baslik": "Fizik", '}},
];
final _aracSon = [
  {'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'input_json_delta', 'partial_json': '"gunler": [2], "baslangic": "10:00", "bitis": "10:40", "kaynak": "fotograf"}]}'}},
  {'type': 'content_block_stop', 'index': 1},
  {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 30}},
  {'type': 'message_stop'},
];

final aracYaniti = sse([..._metinBas, ..._aracBas, ..._aracSon]);
final aractanOnceKopuk = sse([_bas, ..._metinBas.sublist(1, 3)]);
final aracAkarkenKopuk = sse([..._metinBas, ..._aracBas]);
final sonYanit = sse([
  _bas,
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Programın takvimde.'}},
  {'type': 'content_block_stop', 'index': 0},
  {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 10}},
  {'type': 'message_stop'},
]);
final sonYanitYarim = sse([
  _bas,
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Program'}},
]);

/// Ekrandaki akan metni taklit eder (sağlayıcı gibi: parça ekler, sıfırlamada değiştirir).
class Ekran {
  String akan = '';
  final adimlar = <String?>[];
  void metin(String p) => akan += p;
  void sifirla(String m) => akan = m;
  void adim(String? a) => adimlar.add(a);
}

void main() {
  late List<Map<String, Object?>> calisan;
  late ClaudeCoachModel model;
  late SahneTransport tr;
  final beklemeler = <Duration>[];

  KocIstek istek() => KocIstek(
        kurallar: 'K',
        degisken: 'D',
        mesajlar: const [KocTur('user', 'bu ders programım')],
        araclar: kocAracTanimlari,
        aracCalistir: (ad, g) async {
          calisan.add(g);
          return const KocAracCevabi('Eklenen: 1, zaten vardı: 0.', ozet: 'Takvime 1 kalem ekledim');
        },
      );

  void kur(List<Davranis> sahne, {List<Duration> deneme = const [Duration(seconds: 1), Duration(seconds: 3)]}) {
    calisan = [];
    beklemeler.clear();
    tr = SahneTransport(sahne);
    model = ClaudeCoachModel(
      client: ClaudeClient(transport: tr),
      anahtar: () async => key,
      otomatikDeneme: deneme,
      bekle: (d) async => beklemeler.add(d),
    );
  }

  test('araç çağrısından ÖNCE kopma: kendiliğinden yeniden dener, yarım metin ekrandan geri alınır, araç bir kez', () async {
    kur([Kopuk(aractanOnceKopuk), Tam(aracYaniti), Tam(sonYanit)]);
    final e = Ekran();
    final y = await model.yanitla(istek(), onText: e.metin, onSifirla: e.sifirla, onAdim: e.adim);
    expect(tr.istekler, hasLength(3));
    expect(beklemeler, [const Duration(seconds: 1)]);
    expect(calisan, hasLength(1));
    expect(y.metin, 'Bakıyorum.\n\nProgramın takvimde.');
    expect(e.akan, 'Bakıyorum.\n\nProgramın takvimde.');
    expect(y.islemler, ['Takvime 1 kalem ekledim']);
    expect(e.adimlar, contains('Bağlantı koptu, yeniden deniyor…'));
    expect(e.adimlar, contains('Takvimi düzenliyor…'));
  });

  test('araç girdisi akarken kopma: yarım araç ÇALIŞMAZ, yeniden gelen tam girdiyle bir kez çalışır', () async {
    kur([Kopuk(aracAkarkenKopuk), Tam(aracYaniti), Tam(sonYanit)]);
    final y = await model.yanitla(istek());
    expect(calisan, hasLength(1));
    expect((calisan.single['ogeler'] as List).single, containsPair('baslik', 'Fizik'));
    expect(y.metin, 'Bakıyorum.\n\nProgramın takvimde.');
  });

  test('araç çalıştıktan SONRA kopma: Yeniden dene kaldığı döngüden sürer, araç yeniden çalışmaz', () async {
    kur([Tam(aracYaniti), Kopuk(sonYanitYarim), Kopuk(sonYanitYarim), Kopuk(sonYanitYarim), Tam(sonYanit)]);
    final e = Ekran();
    KocDevam? devam;
    try {
      await model.yanitla(istek(), onText: e.metin, onSifirla: e.sifirla);
      fail('yarıda kalmalıydı');
    } on KocYarimKaldi catch (x) {
      devam = x.devam;
      expect((x.neden as ClaudeApiException).kind, ClaudeErrorKind.stream);
      expect((x.neden as ClaudeApiException).message, isNot(contains('internet')));
    }
    expect(tr.istekler, hasLength(4), reason: '1 tam + 1 kopan + 2 kendiliğinden deneme');
    expect(calisan, hasLength(1));
    expect(devam!.dongu, 1);
    expect(devam.islemler, ['Takvime 1 kalem ekledim']);
    expect(e.akan, 'Bakıyorum.', reason: 'yarım "Program" ekrandan geri alındı');

    final y = await model.yanitla(istek(), devam: devam, onText: e.metin, onSifirla: e.sifirla);
    expect(calisan, hasLength(1), reason: 'çalışmış araç yeniden çalışmaz');
    expect(tr.istekler, hasLength(5));
    // Sürdürülen istek, kopan istekle aynı geçmişi taşır (tool_result dahil).
    expect(tr.istekler[4]['messages'], tr.istekler[1]['messages']);
    final son = (tr.istekler[4]['messages'] as List).last as Map;
    expect((son['content'] as List).single, containsPair('type', 'tool_result'));
    expect(y.metin, 'Bakıyorum.\n\nProgramın takvimde.');
    expect(e.akan, 'Bakıyorum.\n\nProgramın takvimde.');
    expect(y.islemler, ['Takvime 1 kalem ekledim']);
  });

  test('hiç bağlanamazsa: denemelerden sonra yarıda kalır, hata "bağlanılamadı" der', () async {
    kur([Baglanamaz(), Baglanamaz(), Baglanamaz()]);
    try {
      await model.yanitla(istek());
      fail('yarıda kalmalıydı');
    } on KocYarimKaldi catch (x) {
      final n = x.neden as ClaudeApiException;
      expect(n.kind, ClaudeErrorKind.network);
      expect(n.message, contains('bağlanılamadı'));
      expect(x.devam.dongu, 0);
    }
    expect(tr.istekler, hasLength(3));
    expect(calisan, isEmpty);
  });

  test('yeniden denenmeyen hata (401) olduğu gibi döner, tekrar istek gitmez', () async {
    calisan = [];
    final t = _Durumlu(401);
    final m = ClaudeCoachModel(client: ClaudeClient(transport: t), anahtar: () async => key, bekle: (_) async {});
    await expectLater(m.yanitla(istek()), throwsA(isA<ClaudeApiException>().having((e) => e.kind, 'kind', ClaudeErrorKind.invalidKey)));
    expect(t.sayi, 1);
  });

  test('akış kopması "stream" türünde ve istek kimliğiyle gelir; bağlanamamak "network"', () async {
    final kop = SahneTransport([Kopuk(aractanOnceKopuk)]);
    try {
      await ClaudeClient(transport: kop).send(buildClaudeChatRequest(key: key, model: 'm', system: const [], messages: const [ClaudeChatMessage('user', 'x')]));
      fail('x');
    } on ClaudeApiException catch (e) {
      expect(e.kind, ClaudeErrorKind.stream);
      expect(e.requestId, 'req_test1');
      expect(e.message, contains('koptu'));
    }
  });

  test('koç isteği: kurallar ve son soru önbellekte; yalnız okuma araçları gider', () async {
    kur([Tam(sonYanit)]);
    await model.yanitla(istek());
    final j = tr.istekler.single;
    expect((j['system'] as List).first['cache_control'], isNotNull);
    expect(j['max_tokens'], 16000);
    final araclar = [for (final t in j['tools'] as List) t['name']];
    expect(araclar, contains('veri_ara'));
    expect(araclar, isNot(contains('takvim_toplu_ekle')));
  });

  test('adım etiketleri gizli kayıtları ele vermez', () {
    for (final a in ['cizelge_yaz', 'cizelge_duzelt', 'takip_ekle', 'okulda_islenen_yaz', 'veri_ara']) {
      expect(kocAdimEtiketi(a), 'Düşünüyor…', reason: a);
    }
    expect(kocAdimEtiketi('takvim_toplu_ekle'), 'Takvimi düzenliyor…');
  });
}

class _Durumlu implements ClaudeTransport {
  _Durumlu(this.durum);
  final int durum;
  var sayi = 0;
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    sayi++;
    return ClaudeHttpResponse(status: durum, headers: const {}, body: const Stream.empty());
  }
}
