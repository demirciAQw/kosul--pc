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
/// yalnız [yuklemeDurgun] boyunca HİÇ ilerlemeyen yükleme kesilir. Hatada soket kapatılır.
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

  /// Açık bağlantı bu süre boşta kalırsa kapanır. Koçun araç adımları art arda istek gönderir;
  /// aynı bağlantı kullanılınca her adımda yeniden TLS kurulmaz.
  static const bosta = Duration(seconds: 15);

  HttpClient? _client;
  final _saat = Stopwatch()..start();
  Duration _sonKullanim = Duration.zero;

  HttpClient _al(Duration connectTimeout) {
    // Uygulama arkada dondurulduysa eski bağlantı ölmüş olabilir: yenisi açılır.
    if (_client != null && _saat.elapsed - _sonKullanim > bosta) _birak();
    return (_client ??= _istemci()..idleTimeout = bosta)..connectionTimeout = connectTimeout;
  }

  /// Bağlantı havuzunu bırakır; süren başka istekler tamamlanır.
  void _birak() {
    _client?.close();
    _client = null;
  }

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    if (request.url.scheme != 'https' || request.url.host != 'api.anthropic.com') {
      throw StateError('Yalnızca api.anthropic.com');
    }
    var kod = 'baglanti';
    HttpClientRequest? req;
    try {
      req = await _al(connectTimeout).postUrl(request.url).timeout(connectTimeout * 2);
      // Kesilen istekte `done` da hata verir; asıl hata aşağıda yakalanır.
      unawaited(req.done.then((_) {}, onError: (Object _) {}));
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
      final sub = res.listen(controller.add, onError: (Object e, StackTrace s) {
        _birak();
        controller.addError(e, s);
        controller.close();
      }, onDone: () {
        _sonKullanim = _saat.elapsed;
        controller.close();
      }, cancelOnError: true);
      // Dinleyen bırakınca (hata, zaman aşımı) yarım yanıtın soketi de kapanır.
      controller.onCancel = sub.cancel;
      return ClaudeHttpResponse(status: res.statusCode, headers: headers, body: controller.stream);
    } on TimeoutException {
      req?.abort();
      _birak();
      throw ClaudeApiException(ClaudeErrorKind.timeout, kod: kod);
    } on IOException {
      _birak();
      throw ClaudeApiException(ClaudeErrorKind.network, kod: kod);
    } catch (_) {
      req?.abort();
      _birak();
      rethrow;
    }
  }
}

/// Parçalar arası sessizlik [idle]'ı aşarsa TimeoutException ile biter.
///
/// Sessizlik saat farkıyla değil sayaç adımıyla ölçülür: uygulama arkada DONDURULDUYSA geçen süre
/// sayılmaz (dönünce bekleyen veri okunur, istek boşuna kesilmez). Donma anlaşılınca (iki adım arası
/// 15 sn'den uzun) bağlantı ölmüş olabilir: veri gelmesi için yalnız [uyanma] kadar beklenir.
Stream<List<int>> sessizlikBekcisi(Stream<List<int>> source, Duration idle,
    {Duration uyanma = const Duration(seconds: 30), int Function()? simdiMs}) {
  final saat = Stopwatch()..start();
  final simdi = simdiMs ?? () => saat.elapsedMilliseconds;
  final out = StreamController<List<int>>();
  StreamSubscription<List<int>>? sub;
  Timer? timer;
  final adim = (idle.inMilliseconds ~/ 20).clamp(1, 5000);
  var kalan = idle.inMilliseconds;
  out.onListen = () {
    var son = simdi();
    timer = Timer.periodic(Duration(milliseconds: adim), (t) {
      final s = simdi();
      final gecen = s - son;
      son = s;
      kalan -= adim;
      if (gecen > adim + 15000) kalan = math.min(kalan, uyanma.inMilliseconds);
      if (kalan > 0) return;
      t.cancel();
      sub?.cancel();
      out.addError(TimeoutException('sessizlik'));
      out.close();
    });
    sub = source.listen(
      (c) {
        kalan = idle.inMilliseconds;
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

/// [iptal] tamamlanınca kaynağı bırakır ve [ClaudeIptalEdildi] ile biter.
Stream<List<int>> _iptalliAkis(Stream<List<int>> kaynak, Future<void>? iptal) {
  if (iptal == null) return kaynak;
  final out = StreamController<List<int>>();
  StreamSubscription<List<int>>? sub;
  out.onListen = () {
    sub = kaynak.listen(out.add, onError: out.addError, onDone: out.close);
    iptal.then((_) {
      if (out.isClosed) return;
      sub?.cancel();
      out.addError(const ClaudeIptalEdildi());
      out.close();
    });
  };
  out.onCancel = () => sub?.cancel();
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

  /// Cevap istemeyen (`max_tokens: 0`, akışsız) istek: yalnız önbellek süresini tazeler. Dönen: kullanım.
  Future<ClaudeUsage> tazele(ClaudeRequest request) async {
    final res = await _post(request);
    final b = BytesBuilder(copy: false);
    try {
      await for (final c in res.body.timeout(const Duration(seconds: 30))) {
        b.add(c);
        if (b.length > 65536) break;
      }
      final j = jsonDecode(utf8.decode(b.takeBytes()));
      if (j is Map && j['usage'] is Map) return claudeKullanimi(j['usage'] as Map);
    } on TimeoutException {
      throw const ClaudeApiException(ClaudeErrorKind.timeout, kod: 'akis-sessiz');
    } on IOException {
      throw const ClaudeApiException(ClaudeErrorKind.stream, kod: 'akis-koptu');
    } on FormatException {
      // Aşağıda.
    }
    throw const ClaudeApiException(ClaudeErrorKind.stream, kod: 'akis-bozuk');
  }

  /// Yanıtı akıtır; [onText] her yeni metin parçasında çağrılır.
  Future<ClaudeReply> ask(ApiKey key, String prompt, {void Function(String delta)? onText}) =>
      send(buildClaudeRequest(key: key, prompt: prompt), onText: onText);

  /// [iptal] tamamlanınca bekleme biter; sonradan gelen yanıtın bağlantısı da kapatılır.
  Future<ClaudeHttpResponse> _iptalliPost(ClaudeRequest r, Future<void> iptal) {
    final c = Completer<ClaudeHttpResponse>();
    _post(r).then((res) {
      if (c.isCompleted) {
        unawaited(res.body.listen((_) {}, onError: (_) {}).cancel());
      } else {
        c.complete(res);
      }
    }, onError: (Object e, StackTrace s) {
      if (!c.isCompleted) c.completeError(e, s);
    });
    iptal.then((_) {
      if (!c.isCompleted) c.completeError(const ClaudeIptalEdildi());
    });
    return c.future;
  }

  /// Hazır isteği (ör. [buildClaudeChatRequest]) gönderir ve akışı toplar. [iptal] tamamlanırsa
  /// bağlantı kapanır ve [ClaudeIptalEdildi] atılır.
  Future<ClaudeReply> send(ClaudeRequest request, {void Function(String delta)? onText, Future<void>? iptal}) async {
    final res = iptal == null ? await _post(request) : await _iptalliPost(request, iptal);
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
      await for (final chunk in _iptalliAkis(sessizlikBekcisi(res.body, idleTimeout), iptal).transform(utf8.decoder)) {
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
