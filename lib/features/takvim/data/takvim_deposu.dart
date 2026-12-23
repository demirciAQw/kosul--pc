import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/takvim.dart';

TakvimKalemi _kalem(TakvimKalemiRow r) => TakvimKalemi(
      id: r.id,
      tur: TakvimTuru.coz(r.tur),
      baslik: r.baslik,
      gunler: r.gunler,
      baslangicDk: r.baslangicDk,
      bitisDk: r.bitisDk,
      yer: r.yer,
      kaynak: r.kaynak,
    );

/// Haftalık takvim (`takvim_kalemleri`, deftere girer: koçun yazdıkları geri alınabilir).
class TakvimDeposu {
  TakvimDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  Stream<List<TakvimKalemi>> izle() => (_db.select(_db.takvimKalemleri)..orderBy([(t) => OrderingTerm.asc(t.baslangicDk)]))
      .watch()
      .map((rows) => [for (final r in rows) _kalem(r)]);

  Future<List<TakvimKalemi>> hepsi() async => [for (final r in await _db.select(_db.takvimKalemleri).get()) _kalem(r)];

  Future<TakvimKalemi?> bul(String id) async {
    final r = await (_db.select(_db.takvimKalemleri)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _kalem(r);
  }

  static void _denetle(String baslik, int gunler, int bas, int bit) {
    if (baslik.trim().isEmpty) throw ArgumentError('Başlık boş olamaz.');
    if (gunler & herGun == 0) throw ArgumentError('En az bir gün seçilmeli.');
    if (bas < 0 || bas >= 1440 || bit < 0 || bit > 1440) throw ArgumentError('Saat geçersiz.');
    if (bas == bit) throw ArgumentError('Başlangıç ve bitiş aynı olamaz.');
  }

  Future<String> ekle({
    required TakvimTuru tur,
    required String baslik,
    required int gunler,
    required int baslangicDk,
    required int bitisDk,
    String? yer,
    String kaynak = 'ben',
  }) async {
    _denetle(baslik, gunler, baslangicDk, bitisDk);
    final id = _ids.next();
    final t = _clock();
    await _db.into(_db.takvimKalemleri).insert(TakvimKalemleriCompanion.insert(
          id: id,
          tur: tur.anahtar,
          baslik: baslik.trim(),
          gunler: gunler & herGun,
          baslangicDk: baslangicDk,
          bitisDk: bitisDk % 1440,
          yer: Value(yer?.trim().isEmpty ?? true ? null : yer!.trim()),
          kaynak: Value(kaynak),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  /// Verilen alanları değiştirir; kalem yoksa false.
  Future<bool> guncelle(String id, {TakvimTuru? tur, String? baslik, int? gunler, int? baslangicDk, int? bitisDk, String? Function()? yer}) async {
    final eski = await bul(id);
    if (eski == null) return false;
    _denetle(baslik ?? eski.baslik, gunler ?? eski.gunler, baslangicDk ?? eski.baslangicDk, bitisDk ?? eski.bitisDk);
    await (_db.update(_db.takvimKalemleri)..where((t) => t.id.equals(id))).write(TakvimKalemleriCompanion(
          tur: tur == null ? const Value.absent() : Value(tur.anahtar),
          baslik: baslik == null ? const Value.absent() : Value(baslik.trim()),
          gunler: gunler == null ? const Value.absent() : Value(gunler & herGun),
          baslangicDk: baslangicDk == null ? const Value.absent() : Value(baslangicDk),
          bitisDk: bitisDk == null ? const Value.absent() : Value(bitisDk % 1440),
          yer: yer == null ? const Value.absent() : Value(yer()),
          updatedAt: Value(_clock()),
        ));
    return true;
  }

  /// Yalnız kullanıcı eylemiyle (koç silmez, önerir).
  Future<void> sil(String id) => (_db.delete(_db.takvimKalemleri)..where((t) => t.id.equals(id))).go();
}
