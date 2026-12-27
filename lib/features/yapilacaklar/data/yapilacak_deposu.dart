import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/yapilacak.dart';

Yapilacak _y(YapilacakRow r) => Yapilacak(
      id: r.id,
      baslik: r.baslik,
      tur: YapilacakTuru.coz(r.tur),
      durum: YapilacakDurumu.coz(r.durum),
      createdAt: r.createdAt,
      ders: r.ders,
      sonTarih: r.sonTarih,
      hatirlat: r.hatirlat,
      kaynak: r.kaynak,
      notMetni: r.notMetni,
      bagliTablo: r.bagliTablo,
      bagliId: r.bagliId,
      bittiAt: r.bittiAt,
      baslangic: r.baslangic,
      herGun: r.herGun,
      bitenGunler: _gunler(r.bitenGunler),
      otomatikHatirlat: r.hatirlatma != 'kapali',
    );

Set<String> _gunler(String s) {
  try {
    final j = jsonDecode(s);
    return {if (j is List) ...j.whereType<String>()};
  } on FormatException {
    return const {};
  }
}

void _tarihDenetle(DateTime? bas, DateTime? son) {
  if (bas != null && son != null && son.isBefore(bas)) throw ArgumentError('Bitiş tarihi başlangıçtan önce olamaz.');
}

/// Yapılacaklar (`yapilacaklar`, deftere girer). Satır silinmez; durum değişir.
class YapilacakDeposu {
  YapilacakDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  Stream<List<Yapilacak>> izle() => _db.select(_db.yapilacaklar).watch().map((rows) => yapilacakSirala([for (final r in rows) _y(r)], _clock()));

  Future<List<Yapilacak>> hepsi() async => yapilacakSirala([for (final r in await _db.select(_db.yapilacaklar).get()) _y(r)], _clock());

  Future<Yapilacak?> bul(String id) async {
    final r = await (_db.select(_db.yapilacaklar)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _y(r);
  }

  Future<String> ekle({
    required String baslik,
    YapilacakTuru tur = YapilacakTuru.gorev,
    String? ders,
    DateTime? sonTarih,
    DateTime? hatirlat,
    String kaynak = 'ben',
    String? notMetni,
    String? bagliTablo,
    String? bagliId,
    DateTime? baslangic,
    bool herGun = false,
    bool otomatikHatirlat = true,
  }) async {
    final b = baslik.trim();
    if (b.isEmpty) throw ArgumentError('Başlık boş olamaz.');
    _tarihDenetle(baslangic, sonTarih);
    final id = _ids.next();
    final t = _clock();
    await _db.into(_db.yapilacaklar).insert(YapilacaklarCompanion.insert(
          id: id,
          baslik: b,
          tur: Value(tur.anahtar),
          ders: Value(ders),
          sonTarih: Value(sonTarih),
          hatirlat: Value(hatirlat),
          kaynak: Value(kaynak),
          notMetni: Value(notMetni),
          bagliTablo: Value(bagliTablo),
          bagliId: Value(bagliId),
          baslangic: Value(baslangic),
          herGun: Value(herGun),
          hatirlatma: Value(otomatikHatirlat ? 'otomatik' : 'kapali'),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  Future<bool> guncelle(
    String id, {
    String? baslik,
    YapilacakDurumu? durum,
    DateTime? Function()? sonTarih,
    DateTime? Function()? hatirlat,
    String? Function()? ders,
    String? Function()? notMetni,
    YapilacakTuru? tur,
    DateTime? Function()? baslangic,
    bool? herGun,
    bool? otomatikHatirlat,
  }) async {
    final eski = await bul(id);
    if (eski == null) return false;
    _tarihDenetle(baslangic == null ? eski.baslangic : baslangic(), sonTarih == null ? eski.sonTarih : sonTarih());
    final t = _clock();
    await (_db.update(_db.yapilacaklar)..where((x) => x.id.equals(id))).write(YapilacaklarCompanion(
          baslik: baslik == null || baslik.trim().isEmpty ? const Value.absent() : Value(baslik.trim()),
          durum: durum == null ? const Value.absent() : Value(durum.anahtar),
          bittiAt: durum == null ? const Value.absent() : Value(durum == YapilacakDurumu.bitti ? t : null),
          sonTarih: sonTarih == null ? const Value.absent() : Value(sonTarih()),
          hatirlat: hatirlat == null ? const Value.absent() : Value(hatirlat()),
          ders: ders == null ? const Value.absent() : Value(ders()),
          notMetni: notMetni == null ? const Value.absent() : Value(notMetni()),
          tur: tur == null ? const Value.absent() : Value(tur.anahtar),
          baslangic: baslangic == null ? const Value.absent() : Value(baslangic()),
          herGun: herGun == null ? const Value.absent() : Value(herGun),
          hatirlatma: otomatikHatirlat == null ? const Value.absent() : Value(otomatikHatirlat ? 'otomatik' : 'kapali'),
          updatedAt: Value(t),
        ));
    return true;
  }

  /// Kutu: her günkü işte bugünü işaretler ya da geri alır; öbüründe işi bitirir ya da açar.
  Future<void> isaretle(Yapilacak y, bool dolu, {DateTime? gun}) async {
    if (!y.herGun || !y.acik) {
      await guncelle(y.id, durum: dolu ? YapilacakDurumu.bitti : YapilacakDurumu.acik);
      return;
    }
    final t = _clock();
    final g = gun ?? t;
    final a = '${g.year}-${g.month.toString().padLeft(2, '0')}-${g.day.toString().padLeft(2, '0')}';
    final yeni = {...(await bul(y.id))?.bitenGunler ?? y.bitenGunler};
    dolu ? yeni.add(a) : yeni.remove(a);
    await (_db.update(_db.yapilacaklar)..where((x) => x.id.equals(y.id)))
        .write(YapilacaklarCompanion(bitenGunler: Value(jsonEncode(yeni.toList()..sort())), updatedAt: Value(t)));
  }
}
