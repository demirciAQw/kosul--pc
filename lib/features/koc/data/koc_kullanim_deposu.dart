import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_kullanim.dart';
import '../domain/koc_veri.dart';

KocKullanimGunu _gun(KocKullanimRow r) =>
    KocKullanimGunu(gun: r.id, istek: r.istek, input: r.input, output: r.output, cacheRead: r.cacheRead, cacheCreation: r.cacheCreation);

/// Günlük token sayacı (`koc_kullanim`, YEREL: deftere/eşitlemeye girmez).
class KocKullanimDeposu {
  KocKullanimDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Bir isteğin kullanımını bugünün satırına ekler (tek atomik UPSERT).
  Future<void> ekle(KocToken t) async {
    final now = _clock();
    await _db.customInsert(
      'INSERT INTO koc_kullanim (id, istek, input, output, cache_read, cache_creation, updated_at) VALUES (?, 1, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET istek = istek + 1, input = input + excluded.input, output = output + excluded.output, '
      'cache_read = cache_read + excluded.cache_read, cache_creation = cache_creation + excluded.cache_creation, updated_at = excluded.updated_at',
      variables: [
        Variable.withString(gunAnahtari(now)),
        Variable.withInt(t.input),
        Variable.withInt(t.output),
        Variable.withInt(t.cacheRead),
        Variable.withInt(t.cacheCreation),
        Variable.withInt(now.millisecondsSinceEpoch ~/ 1000),
      ],
      updates: {_db.kocKullanim},
    );
  }

  Future<KocKullanimGunu> bugun() async {
    final id = gunAnahtari(_clock());
    final r = await (_db.select(_db.kocKullanim)..where((k) => k.id.equals(id))).getSingleOrNull();
    return r == null ? KocKullanimGunu(gun: id) : _gun(r);
  }

  Stream<KocKullanimGunu> izle() {
    final id = gunAnahtari(_clock());
    return (_db.select(_db.kocKullanim)..where((k) => k.id.equals(id))).watchSingleOrNull().map((r) => r == null ? KocKullanimGunu(gun: id) : _gun(r));
  }
}
