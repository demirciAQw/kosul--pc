import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_gizli.dart';
import 'koc_soru_defteri.dart' show yaziliSoruAnahtari, yaziliSoruOneki;

/// "Koçtan gizle" kayıtları (`koc_gizli`, senkron). CLI/MCP yalnız [ekle]'yi kullanır;
/// [kaldir] yalnız uygulamada (kullanıcı eylemi) çağrılır.
class KocGizliDeposu {
  KocGizliDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Gizlenebilir olmayan tablo için [ArgumentError]. Zaten gizliyse bir şey yapmaz.
  Future<void> ekle(String tablo, String satirId) async {
    if (!gizlenebilirTablolar.contains(tablo)) throw ArgumentError.value(tablo, 'tablo', 'gizlenemez');
    if (satirId.isEmpty) throw ArgumentError.value(satirId, 'satirId');
    await _db.into(_db.kocGizli).insert(
          KocGizliCompanion.insert(id: gizliId(tablo, satirId), tablo: tablo, satirId: satirId, createdAt: _clock()),
          mode: InsertMode.insertOrIgnore,
        );
    if (tablo == 'koc_sohbet') await _sorulariniGizle(satirId);
  }

  /// Gizlenen mesajdaki fotoğraftan ya da yazıdan çıkan soru kartları da koçtan gizlenir (aynı ek
  /// görünen başka bir mesajda da varsa kart kalır).
  Future<void> _sorulariniGizle(String mesajId) async {
    final satirlar = await _db
        .customSelect(
          'SELECT o.id, o.ek, m.metin FROM soru_ozetleri o, koc_sohbet m WHERE m.id = ?1 AND o.ek IS NOT NULL '
          "AND (instr(m.ekler, '\"' || o.ek || '\"') > 0 OR o.ek LIKE 'metin:%') "
          "AND NOT EXISTS (SELECT 1 FROM koc_sohbet x WHERE x.id != ?1 AND instr(x.ekler, '\"' || o.ek || '\"') > 0 "
          "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || x.id))",
          variables: [Variable.withString(mesajId)],
        )
        .get();
    for (final r in satirlar) {
      final ek = r.read<String>('ek');
      if (ek.startsWith(yaziliSoruOneki) && !yaziliSoruAnahtari(r.read<String>('metin')).contains(ek.substring(yaziliSoruOneki.length))) continue;
      await ekle('question_cards', r.read<String>('id'));
    }
  }

  Future<void> kaldir(String tablo, String satirId) =>
      (_db.delete(_db.kocGizli)..where((g) => g.id.equals(gizliId(tablo, satirId)))).go();

  Future<GizliKume> hepsi() async {
    final rows = await _db.select(_db.kocGizli).get();
    return GizliKume({for (final r in rows) r.id});
  }

  Future<bool> gizliMi(String tablo, String satirId) async =>
      (await (_db.select(_db.kocGizli)..where((g) => g.id.equals(gizliId(tablo, satirId)))).getSingleOrNull()) != null;

  Stream<GizliKume> izle() => _db.select(_db.kocGizli).watch().map((rows) => GizliKume({for (final r in rows) r.id}));

  Future<List<KocGizliRow>> liste() => (_db.select(_db.kocGizli)..orderBy([(g) => OrderingTerm.desc(g.createdAt)])).get();

  Future<int> sayi() async => (await _db.select(_db.kocGizli).get()).length;
}
