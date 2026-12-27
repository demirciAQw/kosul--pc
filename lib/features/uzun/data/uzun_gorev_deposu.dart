import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/uzun_gorev.dart';

List<Map<String, dynamic>> _liste(String s) {
  try {
    final j = jsonDecode(s);
    return [if (j is List) ...j.whereType<Map<String, dynamic>>()];
  } on FormatException {
    return const [];
  }
}

DateTime? _t(Object? sn) => sn is num ? DateTime.fromMillisecondsSinceEpoch(sn.toInt() * 1000) : null;
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

UzunGorev _g(UzunGorevRow r) => UzunGorev(
      id: r.id,
      baslik: r.baslik,
      createdAt: r.createdAt,
      ders: r.ders,
      durum: UzunDurum.coz(r.durum) ?? UzunDurum.suruyor,
      bekledigi: r.bekledigi,
      sonTarih: r.sonTarih,
      adimlar: [for (final a in _liste(r.adimlar)) if (a['m'] is String) UzunAdim(a['m'] as String, bitti: _t(a['b']))],
      gelismeler: [for (final g in _liste(r.gelismeler)) if (g['m'] is String && g['t'] is num) UzunGelisme(_t(g['t'])!, g['m'] as String)],
      kaynak: r.kaynak,
      bittiAt: r.bittiAt,
    );

String _adimJson(List<UzunAdim> l) => jsonEncode([for (final a in l) {'m': a.metin, if (a.bitti != null) 'b': _sn(a.bitti!)}]);

/// Uzun vadeli görevler (`uzun_gorevler`, deftere girer). Satır silinmez; durum değişir.
class UzunGorevDeposu {
  UzunGorevDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static const enCokAdim = 30;

  /// Gelişme notlarının en yenileri kalır.
  static const enCokGelisme = 60;

  Stream<List<UzunGorev>> izle() => _db.select(_db.uzunGorevler).watch().map((l) => uzunSirala([for (final r in l) _g(r)]));
  Future<List<UzunGorev>> hepsi() async => uzunSirala([for (final r in await _db.select(_db.uzunGorevler).get()) _g(r)]);

  Future<UzunGorev?> bul(String id) async {
    final r = await (_db.select(_db.uzunGorevler)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _g(r);
  }

  static List<UzunAdim> _temiz(Iterable<UzunAdim> l) {
    final out = [for (final a in l) if (a.metin.trim().isNotEmpty) UzunAdim(a.metin.trim(), bitti: a.bitti)];
    if (out.length > enCokAdim) throw ArgumentError('En çok $enCokAdim adım.');
    return out;
  }

  Future<String> ekle({required String baslik, String? ders, DateTime? sonTarih, List<String> adimlar = const [], String kaynak = 'ben'}) async {
    if (baslik.trim().isEmpty) throw ArgumentError('Başlık boş olamaz.');
    final t = _clock();
    final id = _ids.next();
    await _db.into(_db.uzunGorevler).insert(UzunGorevlerCompanion.insert(
          id: id,
          baslik: baslik.trim(),
          ders: Value(ders),
          sonTarih: Value(sonTarih),
          adimlar: Value(_adimJson(_temiz([for (final a in adimlar) UzunAdim(a)]))),
          kaynak: Value(kaynak),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  Future<bool> guncelle(String id, {String? baslik, String? Function()? ders, DateTime? Function()? sonTarih, UzunDurum? durum, String? bekledigi, List<UzunAdim>? adimlar}) async {
    final t = _clock();
    final n = await (_db.update(_db.uzunGorevler)..where((x) => x.id.equals(id))).write(UzunGorevlerCompanion(
      baslik: baslik == null || baslik.trim().isEmpty ? const Value.absent() : Value(baslik.trim()),
      ders: ders == null ? const Value.absent() : Value(ders()),
      sonTarih: sonTarih == null ? const Value.absent() : Value(sonTarih()),
      durum: durum == null ? const Value.absent() : Value(durum.anahtar),
      bittiAt: durum == null ? const Value.absent() : Value(durum == UzunDurum.bitti ? t : null),
      bekledigi: bekledigi != null ? Value(bekledigi.trim()) : (durum != null && durum != UzunDurum.bekliyor ? const Value('') : const Value.absent()),
      adimlar: adimlar == null ? const Value.absent() : Value(_adimJson(_temiz(adimlar))),
      updatedAt: Value(t),
    ));
    return n > 0;
  }

  /// [sira]. adımı (0'dan) bitirir ya da geri açar.
  Future<void> adimIsaretle(String id, int sira, bool bitti) => _db.transaction(() async {
        final g = await bul(id);
        if (g == null || sira < 0 || sira >= g.adimlar.length) throw ArgumentError('Böyle bir adım yok.');
        await guncelle(id, adimlar: [for (final (i, a) in g.adimlar.indexed) i == sira ? UzunAdim(a.metin, bitti: bitti ? a.bitti ?? _clock() : null) : a]);
      });

  Future<void> gelismeEkle(String id, String metin) => _db.transaction(() async {
        final m = metin.trim();
        if (m.isEmpty) return;
        final g = await bul(id);
        if (g == null) throw ArgumentError('Görev bulunamadı.');
        // Yarıda kalıp yeniden denenen tur aynı notu ikinci kez yazmaz.
        if (g.gelismeler.isNotEmpty && g.gelismeler.last.metin == m) return;
        final l = [...g.gelismeler, UzunGelisme(_clock(), m)];
        await (_db.update(_db.uzunGorevler)..where((x) => x.id.equals(id))).write(UzunGorevlerCompanion(
          gelismeler: Value(jsonEncode([for (final x in l.skip(l.length > enCokGelisme ? l.length - enCokGelisme : 0)) {'t': _sn(x.zaman), 'm': x.metin}])),
          updatedAt: Value(_clock()),
        ));
      });
}
