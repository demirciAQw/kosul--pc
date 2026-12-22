import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_cizelge.dart';

int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
DateTime _zaman(int sn) => DateTime.fromMillisecondsSinceEpoch(sn * 1000);

/// Koçun gizli çizelgesi (`koc_cizelge`, yerel), okulda işlenenler (`okulda_islenen`,
/// senkron, deftere girer) ve takip soruları (`koc_takipler`, yerel). Koç SİLMEZ: yanlış bir
/// çizelge bloğu yerine düşük güvenli ya da düzeltilmiş yeni blok yazar.
class KocCizelgeDeposu {
  KocCizelgeDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;

  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  // --- Çizelge ---

  Future<String> cizelgeEkle({
    required DateTime baslangic,
    DateTime? bitis,
    required CizelgeTuru tur,
    String aciklama = '',
    String? ders,
    required CizelgeKaynagi kaynak,
    int guven = 2,
  }) async {
    if (bitis != null && bitis.isBefore(baslangic)) throw ArgumentError('bitis baslangictan önce olamaz.');
    final id = _ids.next();
    await _db.into(_db.kocCizelge).insert(KocCizelgeCompanion.insert(
          id: id,
          baslangic: _sn(baslangic),
          bitis: Value(bitis == null ? null : _sn(bitis)),
          tur: tur.anahtar,
          aciklama: Value(aciklama),
          ders: Value(ders),
          kaynak: Value(kaynak.anahtar),
          guven: Value(guven.clamp(1, 3)),
          createdAt: _sn(_clock()),
        ));
    return id;
  }

  /// Bitişi bilinmeyen bloğu kapatır ya da güveni düzeltir (yalnız bu iki alan).
  Future<bool> cizelgeDuzelt(String id, {DateTime? bitis, int? guven, String? aciklama}) async {
    final n = await (_db.update(_db.kocCizelge)..where((c) => c.id.equals(id))).write(KocCizelgeCompanion(
      bitis: bitis == null ? const Value.absent() : Value(_sn(bitis)),
      guven: guven == null ? const Value.absent() : Value(guven.clamp(1, 3)),
      aciklama: aciklama == null ? const Value.absent() : Value(aciklama),
    ));
    return n > 0;
  }

  /// [bas]–[son] aralığına değen bloklar, başlangıca göre.
  Future<List<CizelgeKaydi>> cizelge(DateTime bas, DateTime son) async {
    final q = _db.select(_db.kocCizelge)
      ..where((c) => c.baslangic.isSmallerOrEqualValue(_sn(son)) & (c.bitis.isNull() & c.baslangic.isBiggerOrEqualValue(_sn(bas)) | c.bitis.isBiggerOrEqualValue(_sn(bas))))
      ..orderBy([(c) => OrderingTerm.asc(c.baslangic)]);
    return [
      for (final r in await q.get())
        CizelgeKaydi(
          id: r.id,
          baslangic: _zaman(r.baslangic),
          bitis: r.bitis == null ? null : _zaman(r.bitis!),
          tur: CizelgeTuru.coz(r.tur),
          aciklama: r.aciklama,
          ders: r.ders,
          kaynak: CizelgeKaynagi.coz(r.kaynak),
          guven: r.guven,
        ),
    ];
  }

  // --- Okulda işlenenler ---

  Future<String> okulEkle({required DateTime tarih, required String ders, required String konu, bool? notAldi, String kaynak = 'koc'}) async {
    final id = _ids.next();
    final now = _clock();
    await _db.into(_db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(
          id: id,
          tarih: DateTime(tarih.year, tarih.month, tarih.day),
          ders: ders,
          konu: konu,
          notAldi: Value(notAldi),
          kaynak: Value(kaynak),
          createdAt: now,
          updatedAt: now,
        ));
    return id;
  }

  Future<bool> okulGuncelle(String id, {String? konu, bool? notAldi, String? notId}) async {
    final n = await (_db.update(_db.okuldaIslenen)..where((o) => o.id.equals(id))).write(OkuldaIslenenCompanion(
      konu: konu == null ? const Value.absent() : Value(konu),
      notAldi: notAldi == null ? const Value.absent() : Value(notAldi),
      notId: notId == null ? const Value.absent() : Value(notId),
      updatedAt: Value(_clock()),
    ));
    return n > 0;
  }

  Future<List<OkulKaydi>> okul({required DateTime bas}) async {
    final q = _db.select(_db.okuldaIslenen)
      ..where((o) => o.tarih.isBiggerOrEqualValue(DateTime(bas.year, bas.month, bas.day)))
      ..orderBy([(o) => OrderingTerm.asc(o.tarih), (o) => OrderingTerm.asc(o.createdAt)]);
    return [
      for (final r in await q.get()) OkulKaydi(id: r.id, tarih: r.tarih, ders: r.ders, konu: r.konu, notAldi: r.notAldi, notId: r.notId),
    ];
  }

  // --- Takipler ---

  Future<String> takipEkle({required String soru, required DateTime sorulacak, String neden = ''}) async {
    final id = _ids.next();
    await _db.into(_db.kocTakipler).insert(KocTakiplerCompanion.insert(
          id: id,
          soru: soru,
          neden: Value(neden),
          sorulacak: _sn(sorulacak),
          createdAt: _sn(_clock()),
        ));
    return id;
  }

  /// Takibi kapatır (cevap alındı ya da gereksizleşti). Satır silinmez.
  Future<bool> takipKapat(String id, {String? sonuc}) async {
    final n = await (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id) & t.durum.equals('acik'))).write(KocTakiplerCompanion(
      durum: const Value('kapandi'),
      sonuc: Value(sonuc),
      kapandiAt: Value(_sn(_clock())),
    ));
    return n > 0;
  }

  /// Soru yine geçiştirildi: sayacı artırır, yeni saate erteler.
  Future<bool> takipErtele(String id, DateTime sorulacak) async {
    final n = await _db.customUpdate(
      "UPDATE koc_takipler SET sayac = sayac + 1, sorulacak = ? WHERE id = ? AND durum = 'acik'",
      variables: [Variable<int>(_sn(sorulacak)), Variable<String>(id)],
      updates: {_db.kocTakipler},
    );
    return n > 0;
  }

  Future<List<KocTakip>> acikTakipler() async {
    final q = _db.select(_db.kocTakipler)
      ..where((t) => t.durum.equals('acik'))
      ..orderBy([(t) => OrderingTerm.asc(t.sorulacak)]);
    return [
      for (final r in await q.get()) KocTakip(id: r.id, soru: r.soru, neden: r.neden, sorulacak: _zaman(r.sorulacak), sayac: r.sayac),
    ];
  }
}
