import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_hedef.dart';

class KocKanal {
  const KocKanal({required this.id, required this.baslik, required this.guncellendi, this.arsiv = false});
  final String id;
  final String baslik;
  final DateTime guncellendi;
  final bool arsiv;
}

/// Ana kanal dışındaki sohbetler (`koc_kanallar`). Silinmez; arşivlenir.
class KocKanalDeposu {
  KocKanalDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  Stream<List<KocKanal>> izle() => (_db.select(_db.kocKanallar)
        ..where((k) => k.arsiv.equals(false))
        ..orderBy([(k) => OrderingTerm.desc(k.updatedAt)]))
      .watch()
      .map((rows) => [for (final r in rows) KocKanal(id: r.id, baslik: r.baslik, guncellendi: r.updatedAt, arsiv: r.arsiv)]);

  Future<String> ekle(String baslik) async {
    final id = _ids.next();
    final t = _clock();
    final b = baslik.trim().isEmpty ? 'Yeni sohbet' : baslik.trim();
    await _db.into(_db.kocKanallar).insert(KocKanallarCompanion.insert(id: id, baslik: b, createdAt: t, updatedAt: t));
    return id;
  }

  Future<void> adlandir(String id, String baslik) => (_db.update(_db.kocKanallar)..where((k) => k.id.equals(id)))
      .write(KocKanallarCompanion(baslik: Value(baslik.trim()), updatedAt: Value(_clock())));

  Future<void> dokun(String id) =>
      (_db.update(_db.kocKanallar)..where((k) => k.id.equals(id))).write(KocKanallarCompanion(updatedAt: Value(_clock())));

  Future<void> arsivle(String id) => (_db.update(_db.kocKanallar)..where((k) => k.id.equals(id)))
      .write(KocKanallarCompanion(arsiv: const Value(true), updatedAt: Value(_clock())));
}

/// Hedef (`app_meta` `koc.hedef`; cihaza özel, yedeğe girer).
class KocHedefDeposu {
  KocHedefDeposu(this._db);
  final AppDatabase _db;

  Future<KocHedef> oku() async =>
      KocHedef.ayristir((await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocHedefAnahtari))).getSingleOrNull())?.metaValue);

  Stream<KocHedef> izle() => (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocHedefAnahtari)))
      .watchSingleOrNull()
      .map((r) => KocHedef.ayristir(r?.metaValue));

  Future<void> yaz(KocHedef h) =>
      _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocHedefAnahtari, metaValue: h.toJson()));
}
