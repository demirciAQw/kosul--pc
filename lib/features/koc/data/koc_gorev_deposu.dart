import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../takvim/domain/takvim.dart' show herGun;
import '../domain/koc_gorev.dart';

KocGorev _g(KocGorevRow r) => KocGorev(
      id: r.id,
      baslik: r.baslik,
      soru: r.soru,
      an: GorevAni.coz(r.an) ?? GorevAni.gun,
      gunler: r.gunler,
      durum: GorevDurumu.coz(r.durum) ?? GorevDurumu.acik,
      kaynak: r.kaynak,
      tabloId: r.tabloId,
      bitis: r.bitis,
      beklet: r.beklet,
      sonYapilan: r.sonYapilan,
    );

/// Koçun görevleri (`koc_gorevler`, deftere girer). Hazır görevler koddadır; satırları yalnız öğrenci
/// değiştirince açılır.
class KocGorevDeposu {
  KocGorevDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static const enUzunBaslik = 100, enUzunSoru = 200;

  SimpleSelectStatement<$KocGorevlerTable, KocGorevRow> _sorgu() => _db.select(_db.kocGorevler)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);

  Stream<List<KocGorev>> izle() => _sorgu().watch().map((l) => gorevleriBirlestir(l.map(_g)));
  Future<List<KocGorev>> hepsi() async => gorevleriBirlestir((await _sorgu().get()).map(_g));
  Future<KocGorev?> bul(String id) async => (await hepsi()).where((g) => g.id == id).firstOrNull;

  static String _baslik(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty || t.length > enUzunBaslik) throw ArgumentError('Görev adı 1-$enUzunBaslik harf olmalı.');
    return t;
  }

  static String _soru(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > enUzunSoru) throw ArgumentError('Soru en çok $enUzunSoru harf.');
    return t;
  }

  /// Koçun açık görevleri [enCokKocGorevi] ile sınırlıdır.
  Future<String> ekle({required String baslik, String soru = '', GorevAni an = GorevAni.gun, int gunler = herGun, String? bitis, String? tabloId, String kaynak = 'koc'}) async {
    if (gunler & herGun == 0) throw ArgumentError('En az bir gün gerekli.');
    if ((await hepsi()).where((g) => !g.hazir && g.durum == GorevDurumu.acik).length >= enCokKocGorevi) {
      throw ArgumentError('En çok $enCokKocGorevi açık görev olur; önce birini kapat.');
    }
    final t = _clock(), id = _ids.next();
    await _db.into(_db.kocGorevler).insert(KocGorevlerCompanion.insert(
          id: id,
          baslik: _baslik(baslik),
          soru: Value(_soru(soru)),
          an: Value(an.anahtar),
          gunler: Value(gunler & herGun),
          bitis: Value(bitis),
          tabloId: Value(tabloId),
          kaynak: Value(kaynak),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  /// Hazır görevde yalnız gün, durum ve duraklatma değişir. Null verilen alan değişmez.
  Future<bool> guncelle(String id, {String? baslik, String? soru, GorevAni? an, int? gunler, GorevDurumu? durum, String? Function()? bitis, String? Function()? beklet, String? sonYapilan}) =>
      _db.transaction(() async {
        final t = _clock();
        final hazir = hazirGorevler.where((g) => g.id == id).firstOrNull;
        if (hazir != null) {
          await _db.into(_db.kocGorevler).insert(
              KocGorevlerCompanion.insert(id: id, baslik: hazir.baslik, an: Value(hazir.an.anahtar), kaynak: const Value('uygulama'), createdAt: t, updatedAt: t),
              mode: InsertMode.insertOrIgnore);
        }
        final n = await (_db.update(_db.kocGorevler)..where((x) => x.id.equals(id))).write(KocGorevlerCompanion(
          baslik: hazir != null || baslik == null ? const Value.absent() : Value(_baslik(baslik)),
          soru: hazir != null || soru == null ? const Value.absent() : Value(_soru(soru)),
          an: hazir != null || an == null ? const Value.absent() : Value(an.anahtar),
          gunler: gunler == null || gunler & herGun == 0 ? const Value.absent() : Value(gunler & herGun),
          durum: durum == null ? const Value.absent() : Value(durum.anahtar),
          bitis: hazir != null || bitis == null ? const Value.absent() : Value(bitis()),
          beklet: beklet == null ? const Value.absent() : Value(beklet()),
          sonYapilan: sonYapilan == null ? const Value.absent() : Value(sonYapilan),
          updatedAt: Value(t),
        ));
        return n > 0;
      });

  /// Yalnız öğrenci siler; hazır görev silinmez, kapatılır.
  Future<void> sil(String id) => (_db.delete(_db.kocGorevler)..where((x) => x.id.equals(id) & x.id.like('gorev-%').not())).go();
}
