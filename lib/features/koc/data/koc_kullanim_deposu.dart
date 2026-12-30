import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_kullanim.dart';
import '../domain/koc_veri.dart';

/// Günlük token sayacı (`koc_kullanim`), yaklaşık tutar (`app_meta` `koc.maliyet`: {gün: mikro dolar}) ve
/// işlere göre dökümü (`koc.maliyet_is`: {gün: {iş: mikro dolar}}).
/// YEREL: deftere/eşitlemeye girmez. MEB kitaplarının okunması burada sayılmaz (kendi sınırı var).
class KocKullanimDeposu {
  KocKullanimDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  static const _anahtar = 'koc.maliyet';
  static const _isAnahtari = 'koc.maliyet_is';
  SimpleSelectStatement<$AppMetaTable, AppMetaRow> _meta(String a) => _db.select(_db.appMeta)..where((m) => m.metaKey.equals(a));
  SimpleSelectStatement<$AppMetaTable, AppMetaRow> get _satir => _meta(_anahtar);

  static Map<String, Map<String, int>> _isCoz(String? json) {
    try {
      final j = json == null ? null : jsonDecode(json);
      return {
        if (j is Map)
          for (final e in j.entries)
            if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) if (x.value is int) '${x.key}': x.value as int},
      };
    } on FormatException {
      return {};
    }
  }

  static Map<String, int> _coz(String? json) {
    try {
      final j = json == null ? null : jsonDecode(json);
      return {if (j is Map) for (final e in j.entries) if (e.value is int) '${e.key}': e.value as int};
    } on FormatException {
      return {};
    }
  }

  Future<Map<String, int>> _tutarlar() async => _coz((await _satir.getSingleOrNull())?.metaValue);

  /// Bir isteğin kullanımını ve [model]in fiyatıyla tutarını bugüne, [isi]ne ekler.
  Future<void> ekle(KocToken t, {required String model, bool birSaat = false, int arama = 0, KocIsi isi = KocIsi.sohbet}) => _db.transaction(() async {
        final now = _clock();
        final gun = gunAnahtari(now);
        await _db.customInsert(
          'INSERT INTO koc_kullanim (id, istek, input, output, cache_read, cache_creation, updated_at) VALUES (?, 1, ?, ?, ?, ?, ?) '
          'ON CONFLICT(id) DO UPDATE SET istek = istek + 1, input = input + excluded.input, output = output + excluded.output, '
          'cache_read = cache_read + excluded.cache_read, cache_creation = cache_creation + excluded.cache_creation, updated_at = excluded.updated_at',
          variables: [
            Variable.withString(gun),
            Variable.withInt(t.input),
            Variable.withInt(t.output),
            Variable.withInt(t.cacheRead),
            Variable.withInt(t.cacheCreation),
            Variable.withInt(now.millisecondsSinceEpoch ~/ 1000),
          ],
          updates: {_db.kocKullanim},
        );
        // Bu ay ve geçen ay yeter.
        final ilk = gunAnahtari(DateTime(now.year, now.month - 1));
        final l = {for (final e in (await _tutarlar()).entries) if (e.key.compareTo(ilk) >= 0) e.key: e.value};
        final tutar = kocTutar(t, model: model, birSaat: birSaat, arama: arama);
        l[gun] = (l[gun] ?? 0) + tutar;
        final d = {for (final e in _isCoz((await _meta(_isAnahtari).getSingleOrNull())?.metaValue).entries) if (e.key.compareTo(ilk) >= 0) e.key: e.value};
        final g = d[gun] ??= {};
        g[isi.anahtar] = (g[isi.anahtar] ?? 0) + tutar;
        await _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _isAnahtari, metaValue: jsonEncode(d)));
        await _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _anahtar, metaValue: jsonEncode(l)));
      });

  Future<KocKullanimGunu> bugun() async {
    final id = gunAnahtari(_clock());
    final r = await (_db.select(_db.kocKullanim)..where((k) => k.id.equals(id))).getSingleOrNull();
    final mikro = (await _tutarlar())[id] ?? 0;
    return r == null
        ? KocKullanimGunu(gun: id, mikro: mikro)
        : KocKullanimGunu(gun: id, istek: r.istek, input: r.input, output: r.output, cacheRead: r.cacheRead, cacheCreation: r.cacheCreation, mikro: mikro);
  }

  /// Her istekten sonra yeni değer (tutar her istekte yazılır).
  Stream<KocKullanimGunu> izle() => _satir.watchSingleOrNull().asyncMap((_) => bugun());

  /// Bugünün ve bu ayın işlere göre tutarı (mikro dolar), çok harcanandan aza.
  Stream<List<({KocIsi isi, int bugun, int ay})>> dokumIzle() => _meta(_isAnahtari).watchSingleOrNull().map((r) {
        final d = _isCoz(r?.metaValue), gun = gunAnahtari(_clock()), ay = gun.substring(0, 7);
        return [
          for (final i in KocIsi.values)
            (isi: i, bugun: d[gun]?[i.anahtar] ?? 0, ay: [for (final e in d.entries) if (e.key.startsWith(ay)) e.value[i.anahtar] ?? 0].fold(0, (a, b) => a + b)),
        ].where((x) => x.ay > 0).toList()
          ..sort((a, b) => b.ay.compareTo(a.ay));
      });

  /// Bu ayın yaklaşık tutarı, mikro dolar.
  Stream<int> ayIzle() => _satir.watchSingleOrNull().map((r) {
        final ay = gunAnahtari(_clock()).substring(0, 7);
        return [for (final e in _coz(r?.metaValue).entries) if (e.key.startsWith(ay)) e.value].fold(0, (a, b) => a + b);
      });
}
