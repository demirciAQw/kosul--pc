import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../domain/claude_error.dart';
import '../domain/claude_request.dart';
import '../domain/sse.dart';

/// HTTP yanıtı (başlıklar küçük harfli). Testte sahte verilir.
class ClaudeHttpResponse {
  ClaudeHttpResponse({required this.status, required this.headers, required this.body});
  final int status;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

abstract class ClaudeTransport {
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout});
}

/// `dart:io` HttpClient: yeni paket yok. Yönlendirme izlenmez (anahtar başka
/// adrese gitmesin); yalnızca https.
///
/// Gövde parça parça yazılır: yavaş ama ilerleyen bir yükleme (fotoğraf) süreye takılmaz,
/// yalnız [yuklemeDurgun] boyunca HİÇ ilerlemeyen yükleme kesilir. Her hatada soket kapatılır.
class IoClaudeTransport implements ClaudeTransport {
  IoClaudeTransport({
    HttpClient Function()? istemci,
    this.yuklemeDurgun = const Duration(seconds: 45),
    this.yanitBekleme = const Duration(seconds: 120),
  }) : _istemci = istemci ?? HttpClient.new;

  final HttpClient Function() _istemci;

  /// Yüklemede iki parça arası en çok bekleme.
  final Duration yuklemeDurgun;

  /// Gövde bittikten sonra yanıt başlığı için en çok bekleme.
  final Duration yanitBekleme;

  static const _parca = 32 * 1024;

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    if (request.url.scheme != 'https' || request.url.host != 'api.anthropic.com') {
      throw StateError('Yalnızca api.anthropic.com');
    }
    final client = _istemci()..connectionTimeout = connectTimeout;
    var kod = 'baglanti';
    try {
      final req = await client.postUrl(request.url).timeout(connectTimeout * 2);
      req.followRedirects = false;
      request.headers.forEach(req.headers.set);
      // Sıkıştırılmış akış olayları bekletebilir; düz istenir.
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final Uint8List govde = utf8.encode(request.body);
      req.contentLength = govde.length;
      kod = 'yukleme';
      for (var i = 0; i < govde.length; i += _parca) {
        req.add(Uint8List.sublistView(govde, i, math.min(i + _parca, govde.length)));
        await req.flush().timeout(yuklemeDurgun);
      }
      kod = 'yanit-bekleme';
      final res = await req.close().timeout(yanitBekleme);
      final headers = <String, String>{};
      res.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(','));
      final controller = StreamController<List<int>>();
      // Dinleyen bırakınca (hata, zaman aşımı, bitiş) soket de kapanır.
      controller.onCancel = () => client.close(force: true);
      res.listen(controller.add, onError: (Object e, StackTrace s) {
        controller.addError(e, s);
        controller.close();
      }, onDone: controller.close, cancelOnError: true);
      return ClaudeHttpResponse(status: res.statusCode, headers: headers, body: controller.stream);
    } on TimeoutException {
      client.close(force: true);
      throw ClaudeApiException(ClaudeErrorKind.timeout, kod: kod);
    } on IOException {
      client.close(force: true);
      throw ClaudeApiException(ClaudeErrorKind.network, kod: kod);
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }
}

/// Parçalar arası sessizlik [idle]'ı aşarsa TimeoutException ile biter.
/// (`Stream.timeout` yerine elle: sahte zamanlı testlerde de güvenilir.)
Stream<List<int>> _idleGuard(Stream<List<int>> source, Duration idle) {
  final out = StreamController<List<int>>();
  StreamSubscription<List<int>>? sub;
  Timer? timer;
  void arm() {
    timer?.cancel();
    timer = Timer(idle, () {
      sub?.cancel();
      out.addError(TimeoutException('sessizlik'));
      out.close();
    });
  }

  out.onListen = () {
    arm();
    sub = source.listen(
      (c) {
        arm();
        out.add(c);
      },
      onError: out.addError,
      onDone: () {
        timer?.cancel();
        out.close();
      },
    );
  };
  out.onCancel = () {
    timer?.cancel();
    return sub?.cancel();
  };
  return out.stream;
}

final _safeId = RegExp(r'^[A-Za-z0-9_\-]{1,100}$');
String? _requestId(Map<String, String> h) {
  final v = h['request-id'];
  return v != null && _safeId.hasMatch(v) ? v : null;
}

/// 400/413 gövdesinden yalnız SABİT bir neden kodu çıkarır; gövde metni hiçbir yere taşınmaz.
/// En çok 8 KB ve 5 sn okunur.
Future<String?> _redKodu(Stream<List<int>> body) async {
  final b = BytesBuilder(copy: false);
  try {
    await for (final c in body.timeout(const Duration(seconds: 5))) {
      b.add(c);
      if (b.length > 8192) break;
    }
  } catch (_) {
    // Okunabilen kadarıyla.
  }
  return claudeRedKodu(utf8.decode(b.takeBytes(), allowMalformed: true));
}

/// Akışın son durumu.
class ClaudeReply {
  const ClaudeReply({required this.text, this.stopReason, this.stopCategory, this.usage, this.model, this.blocks = const [], this.toolUses = const []});
  final String text;

  /// Asistan turunun tüm blokları (araç döngüsünde olduğu gibi geri gönderilir).
  final List<Map<String, Object?>> blocks;

  /// Araç çağrıları; yalnız `stopReason == 'tool_use'` iken çalıştırılır.
  final List<ClaudeToolUse> toolUses;

  /// Akıştan okunan token kullanımı ve yanıtlayan model (yoksa null).
  final ClaudeUsage? usage;
  final String? model;
  final String? stopReason;
  final String? stopCategory;
  bool get refused => stopReason == 'refusal';
  bool get truncated => stopReason == 'max_tokens';
}

class ClaudeClient {
  ClaudeClient({ClaudeTransport? transport, this.idleTimeout = const Duration(seconds: 240)})
      : _transport = transport ?? IoClaudeTransport();

  final ClaudeTransport _transport;

  /// Akışta iki parça arası en çok bu kadar sessizlik. Model düşünürken ya da büyük bir araç
  /// girdisi yazarken uzun süre veri gelmeyebilir; 90 sn sağlam isteği de kesiyordu.
  final Duration idleTimeout;

  /// Son güvenlik sınırı; asıl süreler [IoClaudeTransport]'ta aşama aşama tutulur.
  static const _gonderimSiniri = Duration(minutes: 10);

  Future<ClaudeHttpResponse> _post(ClaudeRequest r) async {
    try {
      final res = await _transport.send(r, connectTimeout: const Duration(seconds: 15)).timeout(_gonderimSiniri);
      if (res.status < 200 || res.status >= 300) {
        // Gövde metni saklanmaz; 400/413'te yalnız sabit neden kodu çıkarılır, öbürlerinde okunmaz.
        String? kod;
        if (res.status == 400 || res.status == 413) {
          kod = await _redKodu(res.body);
        } else {
          unawaited(res.body.listen((_) {}, onError: (_) {}).cancel());
        }
        throw ClaudeApiException.fromStatus(res.status,
            kod: kod, requestId: _requestId(res.headers), retryAfterHeader: res.headers['retry-after']);
      }
      return res;
    } on ClaudeApiException {
      rethrow;
    } on TimeoutException {
      throw const ClaudeApiException(ClaudeErrorKind.timeout);
    } on SocketException {
      throw const ClaudeApiException(ClaudeErrorKind.network);
    } on HandshakeException {
      throw const ClaudeApiException(ClaudeErrorKind.network);
    } on IOException {
      throw const ClaudeApiException(ClaudeErrorKind.network);
    } on StateError {
      throw const ClaudeApiException(ClaudeErrorKind.unknown);
    }
  }

  /// "Bağlantıyı dene": küçük istek (max_tokens 16). Yanıt metni OKUNMAZ.
  Future<void> testConnection(ApiKey key) async {
    final req = buildClaudeRequest(key: key, prompt: 'Merhaba', maxTokens: 16, stream: false, effort: 'low');
    final res = await _post(req);
    unawaited(res.body.listen((_) {}, onError: (_) {}).cancel());
  }

  /// Yanıtı akıtır; [onText] her yeni metin parçasında çağrılır.
  Future<ClaudeReply> ask(ApiKey key, String prompt, {void Function(String delta)? onText}) =>
      send(buildClaudeRequest(key: key, prompt: prompt), onText: onText);

  /// Hazır isteği (ör. [buildClaudeChatRequest]) gönderir ve akışı toplar.
  Future<ClaudeReply> send(ClaudeRequest request, {void Function(String delta)? onText}) async {
    final res = await _post(request);
    final rid = _requestId(res.headers);
    final parser = SseParser();
    final reducer = ClaudeStreamReducer();
    Future<void> feed(Iterable<SseEvent> events) async {
      for (final e in events) {
        final t = reducer.handle(e);
        if (t != null) onText?.call(t);
        final err = reducer.result.error;
        if (err != null) {
          throw ClaudeApiException(err.kind, requestId: rid, retryAfter: err.retryAfter);
        }
      }
    }

    try {
      await for (final chunk in _idleGuard(res.body, idleTimeout).transform(utf8.decoder)) {
        await feed(parser.add(chunk));
      }
      await feed(parser.close());
    } on ClaudeApiException {
      rethrow;
    } on TimeoutException {
      throw ClaudeApiException(ClaudeErrorKind.timeout, requestId: rid, kod: 'akis-sessiz');
    } on IOException {
      // Claude isteği kabul etti (request-id var), bağlantı yanıt gelirken koptu: "internet yok"
      // değil. Socket, Http ve TLS hataları burada.
      throw ClaudeApiException(ClaudeErrorKind.stream, requestId: rid, kod: 'akis-koptu');
    } on FormatException {
      throw ClaudeApiException(ClaudeErrorKind.stream, requestId: rid, kod: 'akis-bozuk');
    }
    final r = reducer.result;
    // Hata vermeden erken biten akış tam yanıt sayılmaz (yarım metin ya da yarım araç girdisi).
    if (r.stopReason == null) {
      throw ClaudeApiException(ClaudeErrorKind.stream, requestId: rid, kod: 'akis-eksik');
    }
    return ClaudeReply(
        text: r.text,
        stopReason: r.stopReason,
        stopCategory: r.stopCategory,
        usage: r.usage,
        model: r.model,
        blocks: r.replayBlocks,
        toolUses: r.toolUses);
  }
}
