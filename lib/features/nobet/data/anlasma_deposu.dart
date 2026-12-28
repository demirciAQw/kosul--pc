import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;
import '../domain/anlasma.dart';

/// Anlaşmalar (`koc_anlasmalar`, deftere girer).
class AnlasmaDeposu {
  AnlasmaDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static const enUzunMetin = 200, _ilkAnahtar = 'anlasma.ilk';

  static Anlasma _a(KocAnlasmaRow r) => Anlasma(id: r.id, metin: r.metin, durum: AnlasmaDurumu.coz(r.durum) ?? AnlasmaDurumu.bitti, bitis: r.bitis, elSikisma: r.elSikisma);

  SimpleSelectStatement<$KocAnlasmalarTable, KocAnlasmaRow> _sorgu() => _db.select(_db.kocAnlasmalar)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
  Stream<List<Anlasma>> izle() => _sorgu().watch().map((l) => [for (final r in l) _a(r)]);
  Future<List<Anlasma>> hepsi() async => [for (final r in await _sorgu().get()) _a(r)];

  static String _metin(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty || t.length > enUzunMetin) throw ArgumentError('Anlaşma 1-$enUzunMetin harf olmalı.');
    return t;
  }

  /// Koçun teklifi. El bekleyen eski teklif varsa onun yerine geçer: ekranda tek teklif durur.
  Future<String> teklifEt(String metin, {String? bitis}) => _db.transaction(() async {
        final m = _metin(metin), t = _clock();
        final l = await hepsi();
        if (l.where((a) => a.gecerli(gunAnahtariYaz(t))).length >= enCokAnlasma) throw ArgumentError('En çok $enCokAnlasma anlaşma sürer; önce birini bitir.');
        await (_db.delete(_db.kocAnlasmalar)..where((x) => x.durum.equals(AnlasmaDurumu.teklif.anahtar))).go();
        final id = _ids.next();
        await _db.into(_db.kocAnlasmalar).insert(KocAnlasmalarCompanion.insert(id: id, metin: m, bitis: Value(bitis), createdAt: t, updatedAt: t));
        return id;
      });

  Future<void> _durum(String id, AnlasmaDurumu d, {DateTime? el}) => (_db.update(_db.kocAnlasmalar)..where((x) => x.id.equals(id)))
      .write(KocAnlasmalarCompanion(durum: Value(d.anahtar), elSikisma: el == null ? const Value.absent() : Value(el), updatedAt: Value(_clock())));

  Future<void> elSikis(String id) => _durum(id, AnlasmaDurumu.gecerli, el: _clock());
  Future<void> bitir(String id) => _durum(id, AnlasmaDurumu.bitti);

  /// Kabul edilmeyen teklif iz bırakmaz.
  Future<void> reddet(String id) => (_db.delete(_db.kocAnlasmalar)..where((x) => x.id.equals(id) & x.durum.equals(AnlasmaDurumu.teklif.anahtar))).go();

  Future<bool> ilkSoruldu() async => await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(_ilkAnahtar))).getSingleOrNull() != null;

  Future<void> ilkCevap(bool kabul) => _db.transaction(() async {
        final t = _clock();
        if (kabul) {
          await _db.into(_db.kocAnlasmalar).insertOnConflictUpdate(KocAnlasmalarCompanion.insert(
              id: ilkAnlasmaId, metin: ilkAnlasmaMetni, durum: Value(AnlasmaDurumu.gecerli.anahtar), elSikisma: Value(t), createdAt: t, updatedAt: t));
        }
        await _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _ilkAnahtar, metaValue: kabul ? 'kabul' : 'hayir'));
      });
}
