import 'dart:convert';

import 'claude_error.dart';

/// Sunucu-gönderimli olay (SSE) satırları.
class SseEvent {
  const SseEvent(this.event, this.data);
  final String event;
  final String data;
}

/// Artımlı SSE ayrıştırıcı: parçalar satır ortasında bölünebilir; CRLF/LF/CR;
/// çok satırlı `data:` "\n" ile birleşir; `:` ile başlayan satır yorumdur.
class SseParser {
  String _buf = '';
  var _event = '';
  final _data = <String>[];
  var _sawCr = false;

  List<SseEvent> add(String chunk) {
    final out = <SseEvent>[];
    var text = _buf + chunk;
    _buf = '';
    if (_sawCr && text.startsWith('\n')) text = text.substring(1);
    _sawCr = false;
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c != '\n' && c != '\r') continue;
      _line(text.substring(start, i), out);
      if (c == '\r') {
        if (i + 1 < text.length) {
          if (text[i + 1] == '\n') i++;
        } else {
          _sawCr = true;
        }
      }
      start = i + 1;
    }
    _buf = text.substring(start);
    return out;
  }

  /// Akış bitti: tamamlanmamış son olay (boş satırsız) da verilir.
  List<SseEvent> close() {
    final out = <SseEvent>[];
    if (_buf.isNotEmpty) {
      _line(_buf, out);
      _buf = '';
    }
    _line('', out);
    return out;
  }

  void _line(String line, List<SseEvent> out) {
    if (line.isEmpty) {
      if (_data.isNotEmpty || _event.isNotEmpty) out.add(SseEvent(_event, _data.join('\n')));
      _event = '';
      _data.clear();
      return;
    }
    if (line.startsWith(':')) return;
    final i = line.indexOf(':');
    final field = i < 0 ? line : line.substring(0, i);
    var value = i < 0 ? '' : line.substring(i + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') {
      _event = value;
    } else if (field == 'data') {
      _data.add(value);
    }
  }
}

/// Token kullanımı. `message_start` dört alanı verir; `message_delta` yalnız
/// toplamları (kümülatif) ÜZERİNE YAZAR; sunucu aracı (web araması) çalıştıysa girdi de büyür.
class ClaudeUsage {
  const ClaudeUsage({this.inputTokens = 0, this.outputTokens = 0, this.cacheCreationInputTokens = 0, this.cacheReadInputTokens = 0, this.webSearches = 0, this.cacheCreation1hInputTokens});
  final int inputTokens;
  final int outputTokens;
  final int cacheCreationInputTokens;
  final int cacheReadInputTokens;

  /// Önbelleğe yazılanın bir saat tutulan kısmı (beş dakikalıktan pahalıdır); sunucu ayırmadıysa null.
  final int? cacheCreation1hInputTokens;

  /// Yapılan web araması (ayrıca ücretli).
  final int webSearches;

  ClaudeUsage copyWith({int? inputTokens, int? outputTokens, int? cacheCreationInputTokens, int? cacheReadInputTokens, int? webSearches, int? cacheCreation1hInputTokens}) => ClaudeUsage(
        inputTokens: inputTokens ?? this.inputTokens,
        outputTokens: outputTokens ?? this.outputTokens,
        cacheCreationInputTokens: cacheCreationInputTokens ?? this.cacheCreationInputTokens,
        cacheReadInputTokens: cacheReadInputTokens ?? this.cacheReadInputTokens,
        webSearches: webSearches ?? this.webSearches,
        cacheCreation1hInputTokens: cacheCreation1hInputTokens ?? this.cacheCreation1hInputTokens,
      );

  @override
  String toString() => 'ClaudeUsage($inputTokens/$outputTokens/$cacheCreationInputTokens/$cacheReadInputTokens)';
}

int? _asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : null);
int? _birSaatlik(Map<Object?, Object?> u) => u['cache_creation'] is Map ? _asInt((u['cache_creation'] as Map)['ephemeral_1h_input_tokens']) : null;

/// `usage` nesnesi (akışın ilk olayı ya da akışsız yanıt).
ClaudeUsage claudeKullanimi(Map<Object?, Object?> u) => ClaudeUsage(
      inputTokens: _asInt(u['input_tokens']) ?? 0,
      outputTokens: _asInt(u['output_tokens']) ?? 0,
      cacheCreationInputTokens: _asInt(u['cache_creation_input_tokens']) ?? 0,
      cacheReadInputTokens: _asInt(u['cache_read_input_tokens']) ?? 0,
      cacheCreation1hInputTokens: _birSaatlik(u),
    );

/// Araç çağrısı (`tool_use` bloğu). [input] akış bitince ayrıştırılır;
/// JSON bozuksa [inputError] true olur ve araç ÇALIŞTIRILMAZ.
class ClaudeToolUse {
  const ClaudeToolUse({required this.id, required this.name, required this.input, this.inputError = false});
  final String id;
  final String name;
  final Map<String, Object?> input;
  final bool inputError;
}

/// Akıştan yanıtı toplar. [text] yalnız `text_delta` metnidir (ekranda gösterilen).
/// [blocks] yanıtın TÜM içerik bloklarıdır (thinking imzasıyla, text, tool_use);
/// araç döngüsünde asistan turu olduğu gibi geri gönderilir.
class ClaudeStreamResult {
  String text = '';
  final blocks = <Map<String, Object?>>[];
  final _json = <int, StringBuffer>{};
  final _indexToBlock = <int, int>{};

  /// Bu yanıttaki araç çağrıları (sırayla).
  List<ClaudeToolUse> get toolUses => [
        for (final b in blocks)
          if (b['type'] == 'tool_use' && b['id'] is String && b['name'] is String)
            ClaudeToolUse(
              id: b['id'] as String,
              name: b['name'] as String,
              input: b['input'] is Map ? Map<String, Object?>.from(b['input'] as Map) : const {},
              inputError: b['_hata'] == true,
            ),
      ];

  /// Geri gönderilecek bloklar (iç işaretler çıkarılmış).
  List<Map<String, Object?>> get replayBlocks => [
        for (final b in blocks) {for (final e in b.entries) if (!e.key.startsWith('_')) e.key: e.value},
      ];
  String? stopReason;
  String? stopCategory;
  ClaudeApiException? error;

  /// Akıştan okunan kullanım ve model (yoksa null).
  ClaudeUsage? usage;
  String? model;

  bool get refused => stopReason == 'refusal';
  bool get truncated => stopReason == 'max_tokens';
}

class ClaudeStreamReducer {
  final result = ClaudeStreamResult();

  /// Yeni eklenen metin (varsa) döner.
  String? handle(SseEvent e) {
    if (e.data.isEmpty) return null;
    final Object? j;
    try {
      j = jsonDecode(e.data);
    } on FormatException {
      return null;
    }
    if (j is! Map) return null;
    final type = j['type'] ?? e.event;
    switch (type) {
      case 'message_start':
        final m = j['message'];
        if (m is Map) {
          if (m['model'] is String) result.model = m['model'] as String;
          final u = m['usage'];
          if (u is Map) {
            result.usage = claudeKullanimi(u);
          }
        }
      case 'content_block_start':
        final idx = _asInt(j['index']);
        final cb = j['content_block'];
        if (idx != null && cb is Map) {
          result._indexToBlock[idx] = result.blocks.length;
          result.blocks.add(Map<String, Object?>.from(cb));
          if (cb['type'] == 'tool_use' || cb['type'] == 'server_tool_use') result._json[idx] = StringBuffer();
        }
      case 'content_block_delta':
        final d = j['delta'];
        final idx = _asInt(j['index']);
        final bi = idx == null ? null : result._indexToBlock[idx];
        final block = bi == null ? null : result.blocks[bi];
        if (d is Map) {
          switch (d['type']) {
            case 'text_delta':
              if (d['text'] is String) {
                final t = d['text'] as String;
                result.text += t;
                if (block != null) block['text'] = '${block['text'] ?? ''}$t';
                return t;
              }
            case 'thinking_delta':
              if (block != null && d['thinking'] is String) block['thinking'] = '${block['thinking'] ?? ''}${d['thinking']}';
            case 'signature_delta':
              if (block != null && d['signature'] is String) block['signature'] = d['signature'];
            case 'citations_delta':
              if (block != null && d['citation'] is Map) block['citations'] = [...(block['citations'] is List ? block['citations'] as List : const []), d['citation']];
            case 'input_json_delta':
              if (idx != null && d['partial_json'] is String) result._json[idx]?.write(d['partial_json']);
          }
        }
      case 'content_block_stop':
        final idx = _asInt(j['index']);
        final bi = idx == null ? null : result._indexToBlock[idx];
        final buf = idx == null ? null : result._json.remove(idx);
        if (bi != null && buf != null) {
          final raw = buf.toString().trim();
          try {
            final ilk = result.blocks[bi]['input'];
            final v = raw.isEmpty ? (ilk is Map ? ilk : <String, Object?>{}) : jsonDecode(raw);
            if (v is Map) {
              result.blocks[bi]['input'] = Map<String, Object?>.from(v);
            } else {
              result.blocks[bi]['_hata'] = true;
            }
          } on FormatException {
            result.blocks[bi]['_hata'] = true;
          }
        }
      case 'message_delta':
        final u = j['usage'];
        if (u is Map) {
          final web = u['server_tool_use'];
          result.usage = (result.usage ?? const ClaudeUsage()).copyWith(
            inputTokens: _asInt(u['input_tokens']),
            outputTokens: _asInt(u['output_tokens']),
            cacheCreationInputTokens: _asInt(u['cache_creation_input_tokens']),
            cacheReadInputTokens: _asInt(u['cache_read_input_tokens']),
            webSearches: web is Map ? _asInt(web['web_search_requests']) : null,
            cacheCreation1hInputTokens: _birSaatlik(u),
          );
        }
        final d = j['delta'];
        if (d is Map) {
          final r = d['stop_reason'];
          if (r is String) result.stopReason = r;
          final sd = d['stop_details'];
          if (sd is Map && sd['category'] is String) result.stopCategory = sd['category'] as String;
        }
      case 'error':
        final err = j['error'];
        final et = err is Map && err['type'] is String ? err['type'] as String : null;
        result.error = ClaudeApiException.fromStreamError(et);
    }
    return null;
  }
}
