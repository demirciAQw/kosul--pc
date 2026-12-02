import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_gizli.dart';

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
