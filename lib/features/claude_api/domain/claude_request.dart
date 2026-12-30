import 'dart:convert';

/// Claude (Anthropic Messages API) istek oluşturucu. Saf Dart.
///
/// Kasıtlı olarak GÖNDERİLMEYENLER: `thinking` (Opus 5.5'te varsayılan adaptive;
/// `disabled` ve `budget_tokens` 400 verir), `temperature`, `top_p`, `top_k`.
const claudeEndpoint = 'https://api.anthropic.com/v1/messages';
const claudeApiVersion = '2026-10-21';
const claudeModel = 'claude-opus-5-5';

/// Koç sohbeti modelleri (ayarlardan seçilir; Sonnet varsayılan).
const claudeSonnetModel = 'claude-sonnet-5-5';
const claudeOpusModel = 'claude-opus-5-5';
const claudeFableModel = 'claude-fable-5-2';

/// Arka plan işleri (bildirim metinleri, etiket önerisi). Haiku'da sunucu tarafı
/// `fallbacks` yoktur; istek onsuz gider.
const claudeHaikuModel = 'claude-haiku-5-5';
const claudeFallbackBeta = 'server-side-fallback-2026-07-01';
const claudeDefaultMaxTokens = 64000;

/// Anahtarı sarar: `toString`/JSON/günlük hiçbir yerde değeri vermez.
class ApiKey {
  const ApiKey(this._value);
  final String _value;

  /// Yalnızca istek başlığına yazılırken çağrılır.
  String reveal() => _value;

  /// Ekranda tek gösterilebilen biçim: `sk-ant-…` + son 4 hane.
  String get masked {
    final tail = _value.length >= 4 ? _value.substring(_value.length - 4) : '';
    return 'sk-ant-…$tail';
  }

  @override
  String toString() => 'ApiKey(***)';

  @override
  bool operator ==(Object other) => other is ApiKey && other._value == _value;

  @override
  int get hashCode => _value.hashCode;
}

/// Yapıştırılan anahtarı temizler/denetler. Geçersizse null.
ApiKey? parseApiKey(String raw) {
  final t = raw.trim();
  if (t.length < 20 || t.length > 400) return null;
  if (!t.startsWith('sk-ant-')) return null;
  if (RegExp(r'[^\x21-\x7e]').hasMatch(t)) return null; // boşluk/denetim/Unicode yok
  return ApiKey(t);
}

class ClaudeRequest {
  const ClaudeRequest({required this.url, required this.headers, required this.body});
  final Uri url;
  final Map<String, String> headers;
  final String body;

  /// Anahtarı ve gövdeyi (kullanıcı verisi) yazmaz.
  @override
  String toString() => 'ClaudeRequest(${url.host}${url.path})';
}

ClaudeRequest buildClaudeRequest({
  required ApiKey key,
  required String prompt,
  int maxTokens = claudeDefaultMaxTokens,
  bool stream = true,
  String effort = 'high',
  bool fallback = true,
}) {
  final body = <String, Object?>{
    'model': claudeModel,
    'max_tokens': maxTokens,
    'stream': stream,
    'output_config': {'effort': effort},
    if (fallback) 'fallbacks': 'default',
    'messages': [
      {'role': 'user', 'content': prompt},
    ],
  };
  return ClaudeRequest(
    url: Uri.parse(claudeEndpoint),
    headers: {
      'content-type': 'application/json',
      'x-api-key': key.reveal(),
      'anthropic-version': claudeApiVersion,
      if (fallback) 'anthropic-beta': claudeFallbackBeta,
    },
    body: jsonEncode(_tamDeger(body)),
  );
}

/// Önbellek işareti: 5 dakika (yazması 1,25 kat) ya da [birSaat] (yazması 2 kat, okuması aynı).
Map<String, Object?> onbellekIsareti({bool birSaat = false}) => {'type': 'ephemeral', if (birSaat) 'ttl': '1h'};

/// Sistem isteminin bir bloğu. [cache] önbellek işareti koyar; [birSaat] onu bir saat tutar.
class ClaudeSystemBlock {
  const ClaudeSystemBlock(this.text, {this.cache = false, this.birSaat = false});
  final String text;
  final bool cache;
  final bool birSaat;
}

/// Sohbet mesajı: [role] `user` | `assistant` | `system`. [content] düz metin ya da
/// içerik blokları listesi (araç döngüsü: `tool_use` / `tool_result`). `system`: konuşmanın ortasında
/// uygulamanın verdiği bağlam; yalnız bir `user` mesajının ardından gelebilir ve metindir.
class ClaudeChatMessage {
  const ClaudeChatMessage(this.role, this.content);
  final String role;
  final Object content;
}

/// İstemci aracı tanımı. Konuşma boyunca DEĞİŞTİRİLMEZ (araç listesi değişirse
/// önbellek ve önceki düşünme blokları geçersiz olur).
class ClaudeToolDef {
  const ClaudeToolDef({required this.name, required this.description, required this.inputSchema});
  final String name;
  final String description;
  final Map<String, Object?> inputSchema;

  Map<String, Object?> toJson() => {'name': name, 'description': description, 'input_schema': inputSchema};
}

/// Çok mesajlı, sistem bloklu istek (koç sohbeti). [buildClaudeRequest] gibi
/// `thinking`/`temperature`/`top_p`/`top_k` GÖNDERMEZ. `cache_control` yalnız
/// `cache: true` verilen [system] bloklarına konur (bir istekte en çok 4 önbellek noktası olur).
/// [serverTools]: Claude'un kendi çalıştırdığı araçlar (web araması). [toolsOff]: araç listesi aynen
/// gider (önbellek bozulmaz) ama bu istekte araç çağrılamaz. [eager]: verilmezse akışta açık.
ClaudeRequest buildClaudeChatRequest({
  required ApiKey key,
  required String model,
  required List<ClaudeSystemBlock> system,
  required List<ClaudeChatMessage> messages,
  List<ClaudeToolDef> tools = const [],
  int maxTokens = 2048,
  bool stream = true,
  String effort = 'medium',
  bool fallback = true,
  bool cacheMessages = false,
  List<Map<String, Object?>> serverTools = const [],
  bool toolsOff = false,
  bool? eager,
}) {
  final body = <String, Object?>{
    'model': model,
    'max_tokens': maxTokens,
    'stream': stream,
    'output_config': {'effort': effort},
    if (fallback) 'fallbacks': 'default',
    // Üst düzey otomatik önbellek: kırılma noktası son önbelleğe alınabilir bloğa kayar
    // (sistemdeki işaretle birlikte en çok 2 nokta).
    if (cacheMessages) 'cache_control': {'type': 'ephemeral'},
    // `eager_input_streaming`: araç girdisi yazıldıkça akar. Yoksa API bir alanın (ör. ders
    // programındaki bütün `ogeler` listesi) tamamı bitene kadar hiçbir şey göndermez ve sessiz
    // kalan bağlantı mobil ağda kopabilir. Karşılığında girdiyi UYGULAMA denetler (aracGirdiHatasi).
    if (tools.isNotEmpty || serverTools.isNotEmpty)
      'tools': [
        for (final t in tools) {...t.toJson(), if (eager ?? stream) 'eager_input_streaming': true},
        ...serverTools,
      ],
    if (toolsOff && tools.isNotEmpty) 'tool_choice': {'type': 'none'},
    if (system.isNotEmpty)
      'system': [
        for (var i = 0; i < system.length; i++)
          {
            'type': 'text',
            'text': system[i].text,
            if (system[i].cache) 'cache_control': onbellekIsareti(birSaat: system[i].birSaat),
          },
      ],
    'messages': [
      for (final m in messages) {'role': m.role, 'content': m.content},
    ],
  };
  return ClaudeRequest(
    url: Uri.parse(claudeEndpoint),
    headers: {
      'content-type': 'application/json',
      'x-api-key': key.reveal(),
      'anthropic-version': claudeApiVersion,
      if (fallback) 'anthropic-beta': claudeFallbackBeta,
    },
    body: jsonEncode(_tamDeger(body)),
  );
}

/// Araç girdisini şemaya göre denetler (`eager_input_streaming` açıkken API denetlemez). Sorun
/// yoksa null, varsa kısa Türkçe neden. Desteklenen: type, required, properties, items, enum.
String? aracGirdiHatasi(Map<String, Object?> sema, Object? deger, [String yol = 'girdi']) {
  final uygun = switch (sema['type']) {
    'object' => deger is Map,
    'array' => deger is List,
    'string' => deger is String,
    'integer' => deger is num && deger == deger.roundToDouble(),
    'number' => deger is num,
    'boolean' => deger is bool,
    _ => true,
  };
  if (!uygun) return '$yol: ${sema['type']} olmalı';
  final secenekler = sema['enum'];
  if (secenekler is List && !secenekler.contains(deger)) return '$yol: ${secenekler.join(', ')} değerlerinden biri olmalı';
  if (deger is Map) {
    for (final k in (sema['required'] as List? ?? const [])) {
      if (deger[k] == null) return '$yol.$k gerekli';
    }
    final alanlar = sema['properties'];
    if (alanlar is Map) {
      for (final e in alanlar.entries) {
        final v = deger[e.key];
        if (v == null || e.value is! Map) continue;
        final h = aracGirdiHatasi((e.value as Map).cast<String, Object?>(), v, '$yol.${e.key}');
        if (h != null) return h;
      }
    }
  }
  final oge = sema['items'];
  if (deger is List && oge is Map) {
    for (var i = 0; i < deger.length; i++) {
      final h = aracGirdiHatasi(oge.cast<String, Object?>(), deger[i], '$yol[${i + 1}]');
      if (h != null) return h;
    }
  }
  return null;
}

/// Emojinin ortasından kesilmiş metinde kalan yarım karakter JSON'da geçersizdir ve sunucu bütün
/// isteği reddeder: yerine U+FFFD konur. Sağlam metin aynen döner.
String tamMetin(String s) {
  bool ust(int c) => c & 0xFC00 == 0xD800;
  bool alt(int c) => c & 0xFC00 == 0xDC00;
  List<int>? k;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c & 0xF800 != 0xD800) continue;
    if (ust(c) && i + 1 < s.length && alt(s.codeUnitAt(i + 1))) {
      i++;
    } else {
      (k ??= List.of(s.codeUnits))[i] = 0xFFFD;
    }
  }
  return k == null ? s : String.fromCharCodes(k);
}

Object? _tamDeger(Object? v) => switch (v) {
      final String s => tamMetin(s),
      final Map m => m['type'] == 'base64' ? m : {for (final e in m.entries) e.key: _tamDeger(e.value)},
      final List l => [for (final x in l) _tamDeger(x)],
      _ => v,
    };
