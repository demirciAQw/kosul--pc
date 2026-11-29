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
/// `output_tokens`'ı (toplam, kümülatif) ÜZERİNE YAZAR.
class ClaudeUsage {
  const ClaudeUsage({this.inputTokens = 0, this.outputTokens = 0, this.cacheCreationInputTokens = 0, this.cacheReadInputTokens = 0});
  final int inputTokens;
  final int outputTokens;
  final int cacheCreationInputTokens;
  final int cacheReadInputTokens;

  ClaudeUsage copyWith({int? inputTokens, int? outputTokens, int? cacheCreationInputTokens, int? cacheReadInputTokens}) => ClaudeUsage(
        inputTokens: inputTokens ?? this.inputTokens,
        outputTokens: outputTokens ?? this.outputTokens,
        cacheCreationInputTokens: cacheCreationInputTokens ?? this.cacheCreationInputTokens,
        cacheReadInputTokens: cacheReadInputTokens ?? this.cacheReadInputTokens,
      );

  @override
  String toString() => 'ClaudeUsage($inputTokens/$outputTokens/$cacheCreationInputTokens/$cacheReadInputTokens)';
}

int? _asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : null);

/// Akıştan yanıtı toplar. `thinking` blokları/deltaları YOK SAYILIR; yalnız
/// `text_delta` metni birikir.
class ClaudeStreamResult {
  String text = '';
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
            result.usage = ClaudeUsage(
              inputTokens: _asInt(u['input_tokens']) ?? 0,
              outputTokens: _asInt(u['output_tokens']) ?? 0,
              cacheCreationInputTokens: _asInt(u['cache_creation_input_tokens']) ?? 0,
              cacheReadInputTokens: _asInt(u['cache_read_input_tokens']) ?? 0,
            );
          }
        }
      case 'content_block_delta':
        final d = j['delta'];
        if (d is Map && d['type'] == 'text_delta' && d['text'] is String) {
          final t = d['text'] as String;
          result.text += t;
          return t;
        }
      case 'message_delta':
        final u = j['usage'];
        if (u is Map) {
          final out = _asInt(u['output_tokens']);
          if (out != null) result.usage = (result.usage ?? const ClaudeUsage()).copyWith(outputTokens: out);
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
