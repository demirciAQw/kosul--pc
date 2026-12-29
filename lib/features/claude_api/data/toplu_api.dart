import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/claude_error.dart';
import '../domain/claude_request.dart';

/// Claude'daki bir toplu işlem.
class TopluIs {
  const TopluIs({required this.id, required this.bitti, required this.olusturuldu, required this.istek});
  final String id;
  final bool bitti;
  final DateTime? olusturuldu;

  /// İçindeki istek sayısı.
  final int istek;
}

/// Claude'un toplu işlem (Message Batches) ve ücretsiz token sayımı çağrıları. Anahtarı kendisi okur;
/// çağıran kod (koç) anahtarı görmez. Testte sahtesi verilir.
abstract class TopluApi {
  Future<bool> anahtarVar();

  /// ÜCRETSİZ: isteğin kaç token tuttuğunu sorar.
  Future<int> say(Map<String, Object?> istek);

  /// ÜCRETLİ: toplu işlemi başlatır; [govde] telefondaki JSON dosyasıdır.
  Future<String> gonder(File govde, {void Function(int giden, int toplam)? ilerleme});

  Future<TopluIs> durum(String paket);
  Future<List<TopluIs>> liste();

  /// Sonuç satırları (JSONL).
  Future<List<String>> sonuc(String paket);
}

/// Yalnız `https://api.anthropic.com`; yönlendirme izlenmez (anahtar başka adrese gitmesin). Hata
/// nesnelerine gövde ya da anahtar girmez.
class IoTopluApi implements TopluApi {
  IoTopluApi(this._anahtar, {HttpClient Function()? istemci, this.durgun = const Duration(seconds: 60)}) : _istemci = istemci ?? HttpClient.new;
  final Future<ApiKey?> Function() _anahtar;
  final HttpClient Function() _istemci;
  final Duration durgun;

  static const _kok = 'https://api.anthropic.com/v1/messages';
  static final _kimlik = RegExp(r'^[A-Za-z0-9_-]{1,120}$');
  static const _parca = 32 * 1024;

  Future<T> _iste<T>(String yontem, String yol, Future<T> Function(HttpClientResponse r) oku, {Stream<List<int>>? govde, int uzunluk = 0, void Function(int, int)? ilerleme}) async {
    final key = await _anahtar();
    if (key == null) throw const ClaudeApiException(ClaudeErrorKind.invalidKey);
    final c = _istemci()..connectionTimeout = const Duration(seconds: 20);
    var kod = 'baglanti';
    try {
      final q = await c.openUrl(yontem, Uri.parse('$_kok$yol')).timeout(durgun);
      unawaited(q.done.then((_) {}, onError: (Object _) {}));
      q.followRedirects = false;
      q.headers.set('x-api-key', key.reveal());
      q.headers.set('anthropic-version', claudeApiVersion);
      if (govde != null) {
        q.headers.set('content-type', 'application/json');
        q.contentLength = uzunluk;
        kod = 'yukleme';
        var giden = 0;
        await for (final x in govde) {
          for (var i = 0; i < x.length; i += _parca) {
            q.add(x.sublist(i, i + _parca > x.length ? x.length : i + _parca));
            // Son parça da yola çıktıysa Claude isteği almış olabilir: "gitmedi" denemez.
            if (giden + i + _parca >= uzunluk) kod = 'yanit-bekleme';
            await q.flush().timeout(durgun);
          }
          giden += x.length;
          ilerleme?.call(giden, uzunluk);
        }
      }
      kod = 'yanit-bekleme';
      final r = await q.close().timeout(const Duration(minutes: 3));
      if (r.statusCode < 200 || r.statusCode >= 300) {
        String? red;
        if (r.statusCode == 400 || r.statusCode == 413) {
          final b = BytesBuilder(copy: false);
          await for (final x in r.timeout(durgun)) {
            b.add(x);
            if (b.length > 8192) break;
          }
          red = claudeRedKodu(utf8.decode(b.takeBytes(), allowMalformed: true));
        }
        throw ClaudeApiException.fromStatus(r.statusCode, kod: red, retryAfterHeader: r.headers.value('retry-after'));
      }
      kod = 'yanit';
      return await oku(r);
    } on TimeoutException {
      throw ClaudeApiException(ClaudeErrorKind.timeout, kod: kod);
    } on IOException {
      throw ClaudeApiException(ClaudeErrorKind.network, kod: kod);
    } on FormatException {
      throw const ClaudeApiException(ClaudeErrorKind.unknown, kod: 'yanit-bozuk');
    } finally {
      c.close(force: true);
    }
  }

  Future<Map<String, Object?>> _json(HttpClientResponse r) async {
    final j = jsonDecode(await r.timeout(durgun).transform(utf8.decoder).join());
    if (j is! Map) throw const FormatException();
    return j.cast<String, Object?>();
  }

  static TopluIs _paket(Map<String, Object?> j) {
    final id = j['id'], s = j['request_counts'];
    if (id is! String || !_kimlik.hasMatch(id)) throw const FormatException();
    return TopluIs(
      id: id,
      bitti: j['processing_status'] == 'ended',
      olusturuldu: DateTime.tryParse('${j['created_at']}'),
      istek: s is Map ? s.values.whereType<int>().fold(0, (a, b) => a + b) : 0,
    );
  }

  static void _denetle(String paket) {
    if (!_kimlik.hasMatch(paket)) throw const ClaudeApiException(ClaudeErrorKind.unknown, kod: 'paket');
  }

  @override
  Future<bool> anahtarVar() async => await _anahtar() != null;

  @override
  Future<int> say(Map<String, Object?> istek) {
    final b = utf8.encode(jsonEncode(istek));
    return _iste('POST', '/count_tokens', (r) async {
      final n = (await _json(r))['input_tokens'];
      if (n is! int) throw const FormatException();
      return n;
    }, govde: Stream.value(b), uzunluk: b.length);
  }

  @override
  Future<String> gonder(File govde, {void Function(int, int)? ilerleme}) async =>
      _iste('POST', '/batches', (r) async => _paket(await _json(r)).id, govde: govde.openRead(), uzunluk: await govde.length(), ilerleme: ilerleme);

  @override
  Future<TopluIs> durum(String paket) {
    _denetle(paket);
    return _iste('GET', '/batches/$paket', (r) async => _paket(await _json(r)));
  }

  @override
  Future<List<TopluIs>> liste() => _iste('GET', '/batches?limit=100', (r) async {
        final d = (await _json(r))['data'];
        return [if (d is List) for (final x in d) if (x is Map) _paket(x.cast<String, Object?>())];
      });

  @override
  Future<List<String>> sonuc(String paket) {
    _denetle(paket);
    return _iste('GET', '/batches/$paket/results', (r) async => [
          await for (final s in r.timeout(durgun).transform(utf8.decoder).transform(const LineSplitter()))
            if (s.trim().isNotEmpty) s,
        ]);
  }
}
