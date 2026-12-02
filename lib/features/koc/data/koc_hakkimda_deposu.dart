import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_hakkimda_oneri.dart';
import '../domain/koc_istek.dart';

HakkimdaSatiri _satir(KocHakkimdaRow r) => HakkimdaSatiri(id: r.id, metin: r.metin, tur: r.tur, sira: r.sira);

/// "Hakkımda" satırları (`koc_hakkimda`, senkron): ekle, düzenle, sil. Koç öneri
/// yapar; satır yalnız kullanıcı onayıyla ([kaynak] `koc`) eklenir.
class KocHakkimdaDeposu {
  KocHakkimdaDeposu(this._db, {DateTime Function()? clock, IdGenerator idUreteci = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = idUreteci;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  Future<String> ekle(String metin, {String tur = 'olgu', String kaynak = 'ben'}) async {
    final m = metin.trim();
    if (m.isEmpty) throw ArgumentError.value(metin, 'metin', 'boş');
    if (!hakkimdaTurleri.contains(tur)) throw ArgumentError.value(tur, 'tur');
    final enBuyuk = await _db.customSelect('SELECT COALESCE(MAX(sira), -1) AS m FROM koc_hakkimda').getSingle();
    final id = _ids.next();
    final t = _clock();
    await _db.into(_db.kocHakkimda).insert(KocHakkimdaCompanion.insert(
          id: id,
          metin: m,
          tur: Value(tur),
          kaynak: Value(kaynak),
          sira: Value((enBuyuk.data['m'] as int) + 1),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  Future<void> duzenle(String id, String metin) async {
    final m = metin.trim();
    if (m.isEmpty) throw ArgumentError.value(metin, 'metin', 'boş');
    await (_db.update(_db.kocHakkimda)..where((h) => h.id.equals(id))).write(KocHakkimdaCompanion(metin: Value(m), updatedAt: Value(_clock())));
  }

  Future<void> sil(String id) => (_db.delete(_db.kocHakkimda)..where((h) => h.id.equals(id))).go();

  Future<List<HakkimdaSatiri>> hepsi() async =>
      [for (final r in await (_db.select(_db.kocHakkimda)..orderBy([(h) => OrderingTerm.asc(h.sira), (h) => OrderingTerm.asc(h.createdAt)])).get()) _satir(r)];

  Stream<List<HakkimdaSatiri>> izle() =>
      (_db.select(_db.kocHakkimda)..orderBy([(h) => OrderingTerm.asc(h.sira), (h) => OrderingTerm.asc(h.createdAt)])).watch().map((rows) => [for (final r in rows) _satir(r)]);
}
