import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/calisma_saatleri.dart';

OturumPlani _p(OturumPlaniRow r) => OturumPlani(
      id: r.id,
      gun: r.gun,
      baslangicDk: r.baslangicDk,
      bitisDk: r.bitisDk,
      takvimId: r.takvimId,
      ne: r.ne,
      ders: r.ders,
      kitapId: r.kitapId,
      durum: PlanDurumu.coz(r.durum) ?? PlanDurumu.planli,
      sonuc: r.sonuc,
      kaynak: r.kaynak,
    );

/// Çalışma saatlerinin içeriği ve sonucu (`oturum_planlari`, deftere girer).
class OturumPlaniDeposu {
  OturumPlaniDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  /// [bas]: YYYY-AA-GG ve sonrası.
  SimpleSelectStatement<$OturumPlanlariTable, OturumPlaniRow> _sorgu(String bas) => _db.select(_db.oturumPlanlari)
    ..where((t) => t.gun.isBiggerOrEqualValue(bas))
    ..orderBy([(t) => OrderingTerm.asc(t.gun), (t) => OrderingTerm.asc(t.baslangicDk)]);

  Stream<List<OturumPlani>> izle({required String bas}) => _sorgu(bas).watch().map((l) => [for (final r in l) _p(r)]);
  Future<List<OturumPlani>> hepsi({required String bas}) async => [for (final r in await _sorgu(bas).get()) _p(r)];

  Future<OturumPlani?> bul(String id) async {
    final r = await (_db.select(_db.oturumPlanlari)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _p(r);
  }

  /// Bir çalışma saatinin satırını yazar: etüt için gün başına tek satır vardır, varsa güncellenir.
  /// Null verilen alan değişmez.
  Future<String> yaz({
    String? id,
    required String gun,
    String? takvimId,
    int? baslangicDk,
    int? bitisDk,
    String? ne,
    String? Function()? ders,
    String? Function()? kitapId,
    PlanDurumu? durum,
    String? sonuc,
    String kaynak = 'ben',
  }) async {
    final t = _clock();
    final eski = id != null
        ? await (_db.select(_db.oturumPlanlari)..where((x) => x.id.equals(id))).getSingleOrNull()
        : takvimId == null
            ? null
            : (await (_db.select(_db.oturumPlanlari)..where((x) => x.gun.equals(gun) & x.takvimId.equals(takvimId))).get()).firstOrNull;
    if (eski != null) {
      await (_db.update(_db.oturumPlanlari)..where((x) => x.id.equals(eski.id))).write(OturumPlanlariCompanion(
        gun: Value(gun),
        baslangicDk: baslangicDk == null ? const Value.absent() : Value(baslangicDk),
        bitisDk: bitisDk == null ? const Value.absent() : Value(bitisDk),
        ne: ne == null ? const Value.absent() : Value(ne.trim()),
        ders: ders == null ? const Value.absent() : Value(ders()),
        kitapId: kitapId == null ? const Value.absent() : Value(kitapId()),
        durum: durum == null ? const Value.absent() : Value(durum.anahtar),
        sonuc: sonuc == null ? const Value.absent() : Value(sonuc.trim()),
        updatedAt: Value(t),
      ));
      return eski.id;
    }
    if (baslangicDk == null || bitisDk == null) throw ArgumentError('Başlangıç ve bitiş saati gerekli.');
    if (baslangicDk < 0 || baslangicDk >= 1440 || bitisDk < 0 || bitisDk > 1440 || baslangicDk == bitisDk) throw ArgumentError('Saat geçersiz.');
    final yeni = _ids.next();
    await _db.into(_db.oturumPlanlari).insert(OturumPlanlariCompanion.insert(
          id: yeni,
          gun: gun,
          baslangicDk: baslangicDk,
          bitisDk: bitisDk % 1440,
          takvimId: Value(takvimId),
          ne: Value(ne?.trim() ?? ''),
          ders: Value(ders?.call()),
          kitapId: Value(kitapId?.call()),
          durum: Value((durum ?? PlanDurumu.planli).anahtar),
          sonuc: Value(sonuc?.trim()),
          kaynak: Value(kaynak),
          createdAt: t,
          updatedAt: t,
        ));
    return yeni;
  }

  /// Yalnız kullanıcı eylemiyle.
  Future<void> sil(String id) => (_db.delete(_db.oturumPlanlari)..where((t) => t.id.equals(id))).go();
}
