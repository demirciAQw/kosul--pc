import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_arac_tanimlari.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

class FakeTransport implements ClaudeTransport {
  FakeTransport(this.yanitlar);
  final List<String> yanitlar;
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    final body = yanitlar[istekler.length - 1];
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(body)));
  }
}

String sse(List<Map<String, Object?>> events) => [for (final e in events) 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n'].join();

/// İlk yanıt: düşünme bloğu + metin + araç çağrısı (girdi parça parça).
final aracYaniti = sse([
  {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 100, 'output_tokens': 1}}},
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking', 'thinking': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'signature_delta', 'signature': 'IMZA'}},
  {'type': 'content_block_stop', 'index': 0},
  {'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'text_delta', 'text': 'Ekliyorum.'}},
  {'type': 'content_block_stop', 'index': 1},
  {'type': 'content_block_start', 'index': 2, 'content_block': {'type': 'tool_use', 'id': 'toolu_1', 'name': 'yapilacak_ekle', 'input': {}}},
  {'type': 'content_block_delta', 'index': 2, 'delta': {'type': 'input_json_delta', 'partial_json': '{"baslik": "Kimya 20 so'}},
  {'type': 'content_block_delta', 'index': 2, 'delta': {'type': 'input_json_delta', 'partial_json': 'ru", "tur": "odev"}'}},
  {'type': 'content_block_stop', 'index': 2},
  {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 30}},
  {'type': 'message_stop'},
]);

final sonYanit = sse([
  {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 150, 'output_tokens': 1}}},
  {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
  {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'Ödevi listene ekledim.'}},
  {'type': 'content_block_stop', 'index': 0},
  {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 12}},
  {'type': 'message_stop'},
]);

void main() {
  test('araç döngüsü: asistan turu (imzalı düşünme dahil) aynen, tool_result tek mesajda; işlem satırı döner', () async {
    final tr = FakeTransport([aracYaniti, sonYanit]);
    final calisan = <(String, Map<String, Object?>)>[];
    final model = ClaudeCoachModel(client: ClaudeClient(transport: tr), anahtar: () async => key);
    final akan = StringBuffer();
    final y = await model.yanitla(
      KocIstek(
        kurallar: 'K',
        degisken: 'D',
        mesajlar: const [KocTur('user', 'yarın kimya ödevim var')],
        araclar: kocOkumaAraclari,
        aracCalistir: (ad, g) async {
          calisan.add((ad, g));
          return const KocAracCevabi('Eklendi: y1', ozet: 'Yapılacaklara ekledim: Kimya 20 soru');
        },
      ),
      onText: akan.write,
    );
    expect(calisan.single.$1, 'yapilacak_ekle');
    expect(calisan.single.$2, {'baslik': 'Kimya 20 soru', 'tur': 'odev'});
    expect(tr.istekler, hasLength(2));
    expect((tr.istekler.first['tools'] as List).map((t) => t['name']), contains('soru_listele'));
    // Sona işaret yalnız araç adımında konur.
    expect(tr.istekler.first.containsKey('cache_control'), isFalse);
    expect(tr.istekler[1]['cache_control'], {'type': 'ephemeral'});
    final ikinci = tr.istekler[1]['messages'] as List;
    final asistan = ikinci[ikinci.length - 2] as Map;
    expect(asistan['role'], 'assistant');
    expect((asistan['content'] as List).first, {'type': 'thinking', 'thinking': '', 'signature': 'IMZA'});
    expect((asistan['content'] as List).last, {'type': 'tool_use', 'id': 'toolu_1', 'name': 'yapilacak_ekle', 'input': {'baslik': 'Kimya 20 soru', 'tur': 'odev'}});
    final sonuc = ikinci.last as Map;
    expect(sonuc['role'], 'user');
    expect(sonuc['content'], [
      {'type': 'tool_result', 'tool_use_id': 'toolu_1', 'content': 'Eklendi: y1'},
    ]);
    expect(y.metin, 'Ekliyorum.\n\nÖdevi listene ekledim.');
    expect(akan.toString(), 'Ekliyorum.\n\nÖdevi listene ekledim.');
    expect(y.islemler, ['Yapılacaklara ekledim: Kimya 20 soru']);
    expect(y.token.input, 250);
    expect(y.token.output, 42);
  });

  test('bozuk araç girdisi çalıştırılmaz, is_error döner', () async {
    final bozuk = aracYaniti.replaceFirst('ru\\", \\"tur\\": \\"odev\\"}', 'ru');
    final tr = FakeTransport([bozuk, sonYanit]);
    var cagrildi = false;
    final model = ClaudeCoachModel(client: ClaudeClient(transport: tr), anahtar: () async => key);
    await model.yanitla(KocIstek(
      kurallar: 'K',
      degisken: 'D',
      mesajlar: const [KocTur('user', 'x')],
      araclar: kocOkumaAraclari,
      aracCalistir: (ad, g) async {
        cagrildi = true;
        return const KocAracCevabi('?');
      },
    ));
    expect(cagrildi, isFalse);
    final sonuc = (tr.istekler[1]['messages'] as List).last as Map;
    expect(((sonuc['content'] as List).single as Map)['is_error'], isTrue);
  });

  test('tarih ve zaman ayrıştırma', () {
    expect(tarihCoz('2026-12-23'), DateTime(2026, 12, 23));
    expect(tarihCoz('2026-02-30'), isNull);
    expect(tarihCoz('23.12.2026'), isNull);
    expect(zamanCoz('2026-12-23T19:30'), DateTime(2026, 12, 23, 19, 30));
    expect(zamanCoz('2026-12-23 07:05'), DateTime(2026, 12, 23, 7, 5));
    expect(zamanCoz('2026-12-23T25:00'), isNull);
  });

  test('araç listesi sabit ve silme aracı yok', () {
    final adlar = [for (final t in kocAracTanimlari) t.name];
    expect(adlar.toSet(), hasLength(adlar.length));
    expect(adlar.where((a) => a.contains('sil') && a != 'silme_oner'), isEmpty);
    for (final t in kocAracTanimlari) {
      expect(t.inputSchema['additionalProperties'], false, reason: t.name);
    }
  });

  test('görseller: son kullanıcı turu ve araç sonucu içerik listesi olarak gider', () async {
    final tr = FakeTransport([aracYaniti, sonYanit]);
    final model = ClaudeCoachModel(client: ClaudeClient(transport: tr), anahtar: () async => key);
    const g = KocGorsel(mediaType: 'image/jpeg', base64: 'QUJD', etiket: 'Ekli fotoğraf: koc/a.jpg');
    await model.yanitla(KocIstek(
      kurallar: 'K',
      degisken: 'D',
      mesajlar: const [KocTur('user', 'şu soru', gorseller: [g])],
      araclar: kocOkumaAraclari,
      aracCalistir: (ad, girdi) async => const KocAracCevabi('soru', gorseller: [KocGorsel(mediaType: 'image/webp', base64: 'WFla')]),
    ));
    final ilk = (tr.istekler.first['messages'] as List).first as Map;
    expect(ilk['content'], [
      {'type': 'text', 'text': 'Ekli fotoğraf: koc/a.jpg'},
      {'type': 'image', 'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': 'QUJD'}},
      {'type': 'text', 'text': 'şu soru', 'cache_control': {'type': 'ephemeral'}},
    ]);
    final sonuc = ((tr.istekler[1]['messages'] as List).last as Map)['content'] as List;
    expect((sonuc.single as Map)['content'], [
      {'type': 'image', 'source': {'type': 'base64', 'media_type': 'image/webp', 'data': 'WFla'}},
      {'type': 'text', 'text': 'soru'},
    ]);
  });
}
