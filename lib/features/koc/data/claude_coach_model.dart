import '../../claude_api/data/claude_client.dart';
import '../../claude_api/domain/claude_error.dart';
import '../../claude_api/domain/claude_request.dart';
import '../domain/coach_model.dart';

/// Claude ile koç. Sistem İKİ blok: [kurallar + cache_control ephemeral] + [Hakkımda + özet +
/// ek bağlam]. Anahtar [anahtar] işlevinden çağrı anında alınır; burada SAKLANMAZ.
class ClaudeCoachModel implements CoachModel {
  ClaudeCoachModel({required this.client, required this.anahtar, this.model = KocModelSecimi.sonnet, this.maxTokens = 2048, this.effort = 'medium'});

  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;
  final KocModelSecimi model;
  final int maxTokens;
  final String effort;

  @override
  String get kaynak => 'claude';

  /// İstek gövdesi (testte denetlenir).
  ClaudeRequest istekKur(ApiKey key, KocIstek istek) => buildClaudeChatRequest(
        key: key,
        model: model.modelKimligi,
        system: [
          ClaudeSystemBlock(istek.kurallar, cache: true),
          ClaudeSystemBlock(istek.degisken),
        ],
        messages: [for (final t in istek.mesajlar) ClaudeChatMessage(t.rol, t.metin)],
        maxTokens: maxTokens,
        effort: effort,
      );

  @override
  Future<KocYanit> yanitla(KocIstek istek, {void Function(String parca)? onText}) async {
    final key = await anahtar();
    if (key == null) throw const ClaudeApiException(ClaudeErrorKind.invalidKey);
    final reply = await client.send(istekKur(key, istek), onText: onText);
    final u = reply.usage;
    return KocYanit(
      metin: reply.text,
      model: reply.model ?? model.modelKimligi,
      kaynak: kaynak,
      token: u == null
          ? const KocToken()
          : KocToken(input: u.inputTokens, output: u.outputTokens, cacheRead: u.cacheReadInputTokens, cacheCreation: u.cacheCreationInputTokens),
      reddedildi: reply.refused,
      kesildi: reply.truncated,
    );
  }
}
