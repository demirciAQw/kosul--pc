import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/health_tables.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/saglik.dart';

/// `saglik_gunluk` (YEREL: deftere ve eşitlemeye girmez; yedeğe girer). Kaynaklar birbirinin
/// üstüne yazmaz: gün başına kaynak başına bir satır.
class SaglikDeposu {
  SaglikDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static DateTime? _an(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  static SaglikGunu _gun(SaglikGunlukRow r) => SaglikGunu(
        gun: r.gun,
        kaynak: r.kaynak,
        uykuDk: r.uykuToplamDk,
        uykuBas: _an(r.uykuBaslangic),
        uykuBit: _an(r.uykuBitis),
        stresOrt: r.stresOrtalama,
        stresMaks: r.stresMaks,
        adim: r.adim,
        egzersizDk: r.egzersizDk,
        egzersiz: r.egzersizOzet,
      );

  Future<SaglikGunlukRow?> _satir(String gun, String kaynak) =>
      (_db.select(_db.saglikGunluk)..where((t) => t.gun.equals(gun) & t.kaynak.equals(kaynak))).getSingleOrNull();

  Future<void> _yaz(String gun, String kaynak, SaglikGunlukCompanion degerler) async {
    final simdi = _clock();
    final eski = await _satir(gun, kaynak);
    if (eski == null) {
      await _db.into(_db.saglikGunluk).insert(degerler.copyWith(
            id: Value(_ids.next()),
            gun: Value(gun),
            kaynak: Value(kaynak),
            createdAt: Value(simdi),
            updatedAt: Value(simdi),
          ));
    } else {
      await (_db.update(_db.saglikGunluk)..where((t) => t.id.equals(eski.id))).write(degerler.copyWith(updatedAt: Value(simdi)));
    }
  }

  static SaglikGunlukCompanion _uyku(SaglikGunu g) => SaglikGunlukCompanion(
        uykuToplamDk: Value(g.uykuDk),
        uykuBaslangic: Value(g.uykuBas?.millisecondsSinceEpoch),
        uykuBitis: Value(g.uykuBit?.millisecondsSinceEpoch),
      );

  static SaglikGunlukCompanion _stres(SaglikGunlukCompanion c, SaglikGunu g) =>
      c.copyWith(stresOrtalama: Value(g.stresOrt), stresMaks: Value(g.stresMaks));

  /// Ekran görüntüsünden okunan gün. Görüntüde olmayan tür (uyku ya da stres) eskisi gibi kalır.
  Future<void> ekrandanYaz(SaglikGunu g) {
    var c = g.uykuVar ? _uyku(g) : const SaglikGunlukCompanion();
    if (g.stresVar) c = _stres(c, g);
    return _db.transaction(() => _yaz(g.gun, healthSourceScreenshot, c));
  }

  /// Öğrencinin elle düzelttiği gün: verdiği değerler öbür kaynakların önüne geçer.
  Future<void> duzelt(String gun, {int? uykuDk, double? stresOrt}) => _db.transaction(() async {
        final g = SaglikGunu(gun: gun, kaynak: healthSourceManual, uykuDk: uykuDk, stresOrt: stresOrt);
        await _yaz(gun, healthSourceManual, _stres(_uyku(g), g));
      });

  /// Health Connect okuması [bas]–[bit] günlerinin AYNASIDIR: okunan türde artık olmayan kayıt da
  /// boşalır. Okunmayan tür (izin yok) olduğu gibi kalır.
  Future<void> connectYaz(List<SaglikGunu> gunler, {required String bas, required String bit, required bool uyku, required bool adim, required bool egzersiz}) =>
      _db.transaction(() async {
        final yeni = {for (final g in gunler) g.gun: g};
        final eski = await (_db.select(_db.saglikGunluk)
              ..where((t) => t.kaynak.equals(healthSourceConnect) & t.gun.isBiggerOrEqualValue(bas) & t.gun.isSmallerOrEqualValue(bit)))
            .get();
        for (final gun in {...yeni.keys, for (final e in eski) e.gun}) {
          final g = yeni[gun] ?? SaglikGunu(gun: gun, kaynak: healthSourceConnect);
          var c = uyku ? _uyku(g) : const SaglikGunlukCompanion();
          if (adim) c = c.copyWith(adim: Value(g.adim));
          if (egzersiz) c = c.copyWith(egzersizDk: Value(g.egzersizDk), egzersizOzet: Value(g.egzersiz));
          await _yaz(gun, healthSourceConnect, c);
        }
      });

  SimpleSelectStatement<$SaglikGunlukTable, SaglikGunlukRow> _sorgu(int gun) {
    final s = _clock();
    final bas = saglikGunAnahtari(DateTime(s.year, s.month, s.day - (gun - 1)));
    return _db.select(_db.saglikGunluk)
      ..where((t) => t.gun.isBiggerOrEqualValue(bas))
      ..orderBy([(t) => OrderingTerm.desc(t.gun)]);
  }

  Future<List<SaglikGunu>> son({int gun = 7}) async => [for (final r in await _sorgu(gun).get()) _gun(r)];

  Stream<List<SaglikGunu>> izle({int gun = 30}) => _sorgu(gun).watch().map((l) => [for (final r in l) _gun(r)]);

  /// O günün elle ve ekran görüntüsünden girilen kaydını siler (Health Connect satırı kalır).
  Future<void> gunuSil(String gun) =>
      (_db.delete(_db.saglikGunluk)..where((t) => t.gun.equals(gun) & t.kaynak.isIn([healthSourceManual, healthSourceScreenshot]))).go();

  /// Bütün sağlık kayıtları (eski sürümden kalanlar dahil).
  Future<int> hepsiniSil() => _db.transaction(() async {
        var n = await _db.delete(_db.saglikGunluk).go();
        n += await _db.delete(_db.saglikStres).go();
        return n + await _db.delete(_db.saglikUykuOturum).go();
      });

  Future<SaglikAyari> ayarOku() async => SaglikAyari.ayristir(
      (await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(saglikAyarAnahtari))).getSingleOrNull())?.metaValue);

  Future<void> ayarYaz(SaglikAyari a) =>
      _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: saglikAyarAnahtari, metaValue: a.toJson()));
}
