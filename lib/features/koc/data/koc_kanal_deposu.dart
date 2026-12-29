import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_hedef.dart';

class KocKanal {
  const KocKanal({required this.id, required this.baslik, required this.guncellendi, this.arsiv = false, this.sabit = false, this.projeId});
  final String id;
  final String baslik;
  final DateTime guncellendi;
  final bool arsiv;
  final bool sabit;
  final String? projeId;

  /// Genel sohbet: koçun kuralları, kayıtları ve hafızası olmayan, her konuya açık yapay zekâ.
  bool get genel => projeId == genelProje;
}

/// Genel sohbetler `koc_kanallar.proje_id`de bu değeri taşır (böyle bir proje satırı YOKTUR).
const genelProje = 'genel';

/// Koçun gördüğü sorgulardan genel sohbetleri çıkarmak için: `kanal NOT IN $genelKanallarSql`.
const genelKanallarSql = "(SELECT id FROM koc_kanallar WHERE proje_id = '$genelProje')";

/// Henüz açılmamış sohbet: ilk mesaj yazılınca `koc_kanallar`a girer (boş sohbet birikmez).
/// Proje içinde açılıyorsa `yeni:<proje kimliği>`.
const yeniKanal = 'yeni';
String projedeYeniKanal(String projeId) => '$yeniKanal:$projeId';
const yeniGenelKanal = '$yeniKanal:$genelProje';
bool yeniKanalMi(String kanal) => kanal == yeniKanal || kanal.startsWith('$yeniKanal:');
String? yeniKanalProjesi(String kanal) => kanal.startsWith('$yeniKanal:') ? kanal.substring(yeniKanal.length + 1) : null;

/// Ana kanal dışındaki sohbetler (`koc_kanallar`). Silinmez; arşivlenir.
class KocKanalDeposu {
  KocKanalDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static KocKanal _kanal(KocKanalRow r) =>
      KocKanal(id: r.id, baslik: r.baslik, guncellendi: r.updatedAt, arsiv: r.arsiv, sabit: r.sabit, projeId: r.projeId);

  /// En son yazılan en başta. [arsivli]: arşivlenenler.
  Stream<List<KocKanal>> izle({bool arsivli = false}) => (_db.select(_db.kocKanallar)
        ..where((k) => k.arsiv.equals(arsivli))
        ..orderBy([(k) => OrderingTerm.desc(k.updatedAt), (k) => OrderingTerm.desc(k.id)]))
      .watch()
      .map((rows) => [for (final r in rows) _kanal(r)]);

  Future<List<KocKanal>> hepsi() async => [for (final r in await _db.select(_db.kocKanallar).get()) _kanal(r)];

  Future<Set<String>> genelIdler() async => {for (final k in await hepsi()) if (k.genel) k.id};

  Future<KocKanal?> bul(String id) async {
    final r = await (_db.select(_db.kocKanallar)..where((k) => k.id.equals(id))).getSingleOrNull();
    return r == null ? null : _kanal(r);
  }

  Future<String> ekle(String baslik, {String? projeId}) async {
    final id = _ids.next();
    final t = _clock();
    final b = baslik.trim().isEmpty ? 'Yeni sohbet' : baslik.trim();
    await _db.into(_db.kocKanallar).insert(KocKanallarCompanion.insert(id: id, baslik: b, createdAt: t, updatedAt: t, projeId: Value(projeId)));
    return id;
  }

  Future<void> _yaz(String id, KocKanallarCompanion c) => (_db.update(_db.kocKanallar)..where((k) => k.id.equals(id))).write(c);

  /// Ad, sabitleme ve arşiv `updatedAt`i DEĞİŞTİRMEZ: liste son konuşmaya göre sıralı kalır.
  Future<void> adlandir(String id, String baslik) async {
    final b = baslik.trim();
    if (b.isNotEmpty) await _yaz(id, KocKanallarCompanion(baslik: Value(b)));
  }

  /// Sohbetin adı hâlâ [eski] ise değiştirir (öğrencinin verdiği ad ezilmez).
  Future<void> adiGuncelle(String id, {required String eski, required String yeni}) =>
      (_db.update(_db.kocKanallar)..where((k) => k.id.equals(id) & k.baslik.equals(eski))).write(KocKanallarCompanion(baslik: Value(yeni)));

  Future<void> dokun(String id) => _yaz(id, KocKanallarCompanion(updatedAt: Value(_clock()), arsiv: const Value(false)));

  Future<void> arsivle(String id, {bool arsiv = true}) => _yaz(id, KocKanallarCompanion(arsiv: Value(arsiv)));

  Future<void> sabitle(String id, bool sabit) => _yaz(id, KocKanallarCompanion(sabit: Value(sabit)));

  Future<void> projeyeTasi(String id, String? projeId) => _yaz(id, KocKanallarCompanion(projeId: Value(projeId)));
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
