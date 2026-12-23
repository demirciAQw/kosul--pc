import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_mesaj_cesidi.dart';
import 'claude_coach_model.dart';

/// Günde iki kez, planlanan bildirim metinlerini Haiku ile çeşitlendirir. Anahtar yoksa,
/// istek başarısızsa ya da yanıt kural dışıysa hiçbir şey yazılmaz: şablon metni gider.
class KocMesajCesitlendirici {
  KocMesajCesitlendirici({required this.db, required this.haiku, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final ClaudeHaikuIstemcisi haiku;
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
    final yanit = await haiku.yaz(
      sistem: kocMesajCesitIstemi,
      metin: kocMesajCesitKullaniciMetni(benzersiz, sonGonderilenler.take(12).toList()),
    );
    if (yanit == null) return null;
    final cesit = kocMesajCesitAyristir(yanit.metin, benzersiz);
    // Ayrıştırılamasa da zaman yazılır: başarısız istek tekrar tekrar gitmesin.
    await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocMesajCesitAnahtari, metaValue: kocMesajCesitYaz(simdi, cesit)));
    return yanit.token;
  }
}
