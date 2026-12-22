import '../../claude_api/data/claude_client.dart';
import '../../claude_api/domain/claude_error.dart';
import '../../claude_api/domain/claude_request.dart';
import '../domain/coach_model.dart';

/// Bir turda en çok bu kadar araç döngüsü (sonsuz döngüye karşı).
const kocAracDongusuSiniri = 8;

/// Claude ile koç. Sistem İKİ blok: [kurallar + cache_control ephemeral] + [Hakkımda + özet +
/// ek bağlam]. Anahtar [anahtar] işlevinden çağrı anında alınır; burada SAKLANMAZ.
///
/// Araç döngüsü: yanıt `tool_use` ile biterse araçlar çalışır, asistan turu (düşünme blokları
/// dahil) OLDUĞU GİBİ ve tüm `tool_result` blokları TEK kullanıcı mesajında geri gönderilir.
/// Araçlar yalnız `stop_reason == tool_use` iken ve girdileri sağlam ayrıştıysa çalışır.
class ClaudeCoachModel implements CoachModel {
  ClaudeCoachModel({required this.client, required this.anahtar, this.model = KocModelSecimi.sonnet, this.maxTokens = 4096, this.effort = 'medium'});

  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;
  final KocModelSecimi model;
  final int maxTokens;
  final String effort;

  @override
  String get kaynak => 'claude';

  /// İstek gövdesi (testte denetlenir). [ekMesajlar]: araç döngüsünün biriktirdiği turlar.
  ClaudeRequest istekKur(ApiKey key, KocIstek istek, {List<ClaudeChatMessage> ekMesajlar = const []}) => buildClaudeChatRequest(
        key: key,
        model: model.modelKimligi,
        system: [
          ClaudeSystemBlock(istek.kurallar, cache: true),
          ClaudeSystemBlock(istek.degisken),
        ],
        messages: [
          for (final t in istek.mesajlar) ClaudeChatMessage(t.rol, t.gorseller.isEmpty ? t.metin : gorselliIcerik(t.metin, t.gorseller)),
          ...ekMesajlar,
        ],
        tools: istek.araclar,
        maxTokens: maxTokens,
        effort: effort,
      );

  @override
  Future<KocYanit> yanitla(KocIstek istek, {void Function(String parca)? onText}) async {
    final key = await anahtar();
    if (key == null) throw const ClaudeApiException(ClaudeErrorKind.invalidKey);
    final ek = <ClaudeChatMessage>[];
    final metinler = <String>[];
    final islemler = <String>[];
    var input = 0, output = 0, cacheRead = 0, cacheCreation = 0;
    ClaudeReply? reply;
    for (var dongu = 0; dongu < kocAracDongusuSiniri; dongu++) {
      // İkinci ve sonraki parçalar ekranda yeni paragrafla başlasın.
      var ilk = true;
      reply = await client.send(istekKur(key, istek, ekMesajlar: ek), onText: (p) {
        if (ilk && metinler.isNotEmpty && onText != null) onText('\n\n');
        ilk = false;
        onText?.call(p);
      });
      final u = reply.usage;
      if (u != null) {
        input += u.inputTokens;
        output += u.outputTokens;
        cacheRead += u.cacheReadInputTokens;
        cacheCreation += u.cacheCreationInputTokens;
      }
      if (reply.text.trim().isNotEmpty) metinler.add(reply.text.trim());
      if (reply.stopReason != 'tool_use' || reply.toolUses.isEmpty) break;
      final sonuclar = <Map<String, Object?>>[];
      for (final t in reply.toolUses) {
        final KocAracCevabi c;
        if (t.inputError) {
          c = const KocAracCevabi('Araç girdisi bozuk JSON; tekrar dene.', hata: true);
        } else if (istek.aracCalistir == null) {
          c = const KocAracCevabi('Bu sohbette araç yok.', hata: true);
        } else {
          c = await istek.aracCalistir!(t.name, t.input);
        }
        if (!c.hata && c.ozet != null) islemler.add(c.ozet!);
        sonuclar.add({
          'type': 'tool_result',
          'tool_use_id': t.id,
          'content': c.gorseller.isEmpty ? c.metin : gorselliIcerik(c.metin, c.gorseller),
          if (c.hata) 'is_error': true,
        });
      }
      ek
        ..add(ClaudeChatMessage('assistant', reply.blocks))
        ..add(ClaudeChatMessage('user', sonuclar));
    }
    final r = reply!;
    return KocYanit(
      metin: metinler.join('\n\n'),
      model: r.model ?? model.modelKimligi,
      kaynak: kaynak,
      token: KocToken(input: input, output: output, cacheRead: cacheRead, cacheCreation: cacheCreation),
      reddedildi: r.refused,
      kesildi: r.truncated,
      islemler: islemler,
    );
  }
}

/// Arka plan işleri için tek seferlik Haiku isteği (bildirim çeşitleri gibi). Anahtar yalnız bu
/// dosyada görülür; koçun öbür kodu anahtarı bilmez. Anahtar yoksa null döner.
class ClaudeHaikuIstemcisi {
  ClaudeHaikuIstemcisi({required this.client, required this.anahtar});
  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;

  Future<({String metin, KocToken token})?> yaz({required String sistem, required String metin, int maxTokens = 1024}) async {
    final key = await anahtar();
    if (key == null) return null;
    final reply = await client.send(buildClaudeChatRequest(
      key: key,
      model: claudeHaikuModel,
      system: [ClaudeSystemBlock(sistem, cache: true)],
      messages: [ClaudeChatMessage('user', metin)],
      maxTokens: maxTokens,
      effort: 'low',
      fallback: false,
    ));
    final u = reply.usage;
    return (
      metin: reply.text,
      token: u == null ? const KocToken() : KocToken(input: u.inputTokens, output: u.outputTokens, cacheRead: u.cacheReadInputTokens, cacheCreation: u.cacheCreationInputTokens),
    );
  }
}
