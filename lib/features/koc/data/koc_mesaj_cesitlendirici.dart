import '../../../core/database/app_database.dart';
import '../../claude_api/data/claude_client.dart';
import '../../claude_api/domain/claude_request.dart';
import '../domain/coach_model.dart';
import '../domain/koc_mesaj_cesidi.dart';

/// Günde iki kez, planlanan bildirim metinlerini Haiku ile çeşitlendirir. Anahtar yoksa,
/// istek başarısızsa ya da yanıt kural dışıysa hiçbir şey yazılmaz: şablon metni gider.
class KocMesajCesitlendirici {
  KocMesajCesitlendirici({required this.db, required this.client, required this.anahtar, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;
  final DateTime Function() _clock;

  Future<String?> _ham() async =>
      (await (db.select(db.appMeta)..where((m) => m.metaKey.equals(kocMesajCesitAnahtari))).getSingleOrNull())?.metaValue;

  Future<Map<String, String>> oku() async => kocMesajCesitOku(await _ham()).cesit;

  /// Son üretimden [kocMesajCesitAraligi] geçtiyse üretir. Ürettiyse kullanılan token döner.
  Future<KocToken?> gerekirseUret({required List<String> metinler, required List<String> sonGonderilenler}) async {
    final eski = kocMesajCesitOku(await _ham());
    final simdi = _clock();
    if (eski.zaman != null && simdi.difference(eski.zaman!) < kocMesajCesitAraligi) return null;
    final benzersiz = metinler.toSet().toList();
    if (benzersiz.isEmpty) return null;
    final key = await anahtar();
    if (key == null) return null;
    final reply = await client.send(buildClaudeChatRequest(
      key: key,
      model: claudeHaikuModel,
      system: const [ClaudeSystemBlock(kocMesajCesitIstemi, cache: true)],
      messages: [ClaudeChatMessage('user', kocMesajCesitKullaniciMetni(benzersiz, sonGonderilenler.take(12).toList()))],
      maxTokens: 1024,
      effort: 'low',
      fallback: false,
    ));
    final cesit = kocMesajCesitAyristir(reply.text, benzersiz);
    // Ayrıştırılamasa da zaman yazılır: başarısız istek tekrar tekrar gitmesin.
    await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocMesajCesitAnahtari, metaValue: kocMesajCesitYaz(simdi, cesit)));
    final u = reply.usage;
    return u == null ? const KocToken() : KocToken(input: u.inputTokens, output: u.outputTokens, cacheRead: u.cacheReadInputTokens, cacheCreation: u.cacheCreationInputTokens);
  }
}
