import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_proje.dart';

List<String> _yollar(String json) {
  try {
    final l = jsonDecode(json);
    return l is List ? [for (final e in l) if (e is String && e.startsWith('koc/') && !e.contains('..')) e] : const [];
  } on FormatException {
    return const [];
  }
}

/// Koç projeleri (`koc_projeler`, senkron). Silinmez; arşivlenir.
class KocProjeDeposu {
  KocProjeDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static KocProje _proje(KocProjeRow r) =>
      KocProje(id: r.id, ad: r.ad, yonerge: r.yonerge, renk: r.renk, dosyalar: _yollar(r.dosyalar), arsiv: r.arsiv, guncellendi: r.updatedAt);

  /// Arşivlenenler dahil, son değişen en başta.
  Stream<List<KocProje>> izle() =>
      (_db.select(_db.kocProjeler)..orderBy([(p) => OrderingTerm.desc(p.updatedAt), (p) => OrderingTerm.desc(p.id)])).watch().map((l) => [for (final r in l) _proje(r)]);

  Future<List<KocProje>> hepsi() async => [for (final r in await _db.select(_db.kocProjeler).get()) _proje(r)];

  Future<KocProje?> bul(String id) async {
    final r = await (_db.select(_db.kocProjeler)..where((p) => p.id.equals(id))).getSingleOrNull();
    return r == null ? null : _proje(r);
  }

  Future<String> ekle({required String ad, String yonerge = '', int renk = 0}) async {
    final id = _ids.next();
    final t = _clock();
    final a = ad.trim();
    await _db.into(_db.kocProjeler).insert(KocProjelerCompanion.insert(
        id: id, ad: a.isEmpty ? 'Yeni proje' : a, yonerge: Value(yonerge.trim()), renk: Value(renk), createdAt: t, updatedAt: t));
    return id;
  }

  Future<void> guncelle(String id, {String? ad, String? yonerge, int? renk, bool? arsiv}) async {
    final a = ad?.trim();
    await (_db.update(_db.kocProjeler)..where((p) => p.id.equals(id))).write(KocProjelerCompanion(
      ad: a == null || a.isEmpty ? const Value.absent() : Value(a),
      yonerge: yonerge == null ? const Value.absent() : Value(yonerge.trim()),
      renk: renk == null ? const Value.absent() : Value(renk),
      arsiv: arsiv == null ? const Value.absent() : Value(arsiv),
      updatedAt: Value(_clock()),
    ));
  }

  /// Dosya listesini değiştirir. Oku-yaz tek işlemdedir: art arda eklenen dosyalar birbirini ezmez.
  Future<void> dosyalariDegistir(String id, List<String> Function(List<String>) degistir) => _db.transaction(() async {
        final p = await bul(id);
        if (p == null) return;
        final yeni = {...degistir(p.dosyalar)}.take(projeEnCokDosya).toList();
        await (_db.update(_db.kocProjeler)..where((x) => x.id.equals(id)))
            .write(KocProjelerCompanion(dosyalar: Value(jsonEncode(yeni)), updatedAt: Value(_clock())));
      });
}
