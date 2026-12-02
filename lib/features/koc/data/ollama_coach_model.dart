import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../sync/domain/network_rules.dart';
import '../domain/coach_model.dart';

enum OllamaHataTuru { adres, ag, zamanAsimi, durum, yanit }

/// Yerel model hatası. İleti SABİT: istek/yanıt metni ya da adres taşımaz.
class OllamaHatasi implements Exception {
  const OllamaHatasi(this.tur, {this.durum});
  final OllamaHataTuru tur;
  final int? durum;

  String get mesaj => switch (tur) {
        OllamaHataTuru.adres => 'Ollama adresi geçersiz: yalnızca yerel ağ adresi (ör. 192.168.1.20) olabilir.',
        OllamaHataTuru.ag => 'Ollama\'ya ulaşılamadı. Bilgisayar açık ve aynı ağda mı?',
        OllamaHataTuru.zamanAsimi => 'Ollama zamanında yanıt vermedi.',
        OllamaHataTuru.durum => 'Ollama hata döndü (${durum ?? '?'}).',
        OllamaHataTuru.yanit => 'Ollama yanıtı okunamadı.',
      };

  @override
  String toString() => 'OllamaHatasi(${tur.name}${durum == null ? '' : ', $durum'})';
}

/// Yerel ağdaki Ollama: `POST http://<ip>:11434/api/chat`, `stream: false`. YALNIZ yerel ağ IPv4
/// (düz HTTP; veri ağdan açık gider, o yüzden başka adrese izin verilmez). 60 sn zaman aşımı.
class OllamaCoachModel implements CoachModel {
  OllamaCoachModel({required this.adres, required this.model, this.allowLoopback = false, this.timeout = const Duration(seconds: 60)});

  final String adres;
  final String model;

  /// Yalnız test: 127.0.0.1'e izin verir.
  final bool allowLoopback;
  final Duration timeout;

  @override
  String get kaynak => 'ollama';

  @override
  Future<KocYanit> yanitla(KocIstek istek, {void Function(String parca)? onText}) async {
    final a = parseComputerAddress(adres, defaultPort: 11434, allowLoopback: allowLoopback);
    if (a == null) throw const OllamaHatasi(OllamaHataTuru.adres);
    final body = jsonEncode({
      'model': model,
      'stream': false,
      'messages': [
        {'role': 'system', 'content': '${istek.kurallar}\n\n${istek.degisken}'},
        for (final t in istek.mesajlar) {'role': t.rol, 'content': t.metin},
      ],
    });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.postUrl(Uri(scheme: 'http', host: a.host, port: a.port, path: '/api/chat')).timeout(timeout);
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(body));
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        unawaited(res.listen((_) {}, onError: (_) {}).cancel());
        throw OllamaHatasi(OllamaHataTuru.durum, durum: res.statusCode);
      }
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      final j = jsonDecode(text);
      final m = j is Map ? j['message'] : null;
      final c = m is Map ? m['content'] : null;
      if (c is! String) throw const OllamaHatasi(OllamaHataTuru.yanit);
      onText?.call(c);
      int sayi(Object? v) => v is int ? v : 0;
      return KocYanit(
        metin: c,
        model: model,
        kaynak: kaynak,
        token: KocToken(input: sayi((j as Map)['prompt_eval_count']), output: sayi(j['eval_count'])),
      );
    } on OllamaHatasi {
      rethrow;
    } on TimeoutException {
      throw const OllamaHatasi(OllamaHataTuru.zamanAsimi);
    } on SocketException {
      throw const OllamaHatasi(OllamaHataTuru.ag);
    } on HttpException {
      throw const OllamaHatasi(OllamaHataTuru.ag);
    } on FormatException {
      throw const OllamaHatasi(OllamaHataTuru.yanit);
    } finally {
      client.close(force: true);
    }
  }
}
