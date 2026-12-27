import 'dart:convert';

import '../../../core/database/app_database.dart';
import '../domain/sabit_program.dart';
import '../domain/takvim.dart';
import 'takvim_deposu.dart';

const _ayarAnahtari = 'app.settings';
const _alan = 'fixedSchedule';

/// Okunamayan satırlar burada bekler; öğrenci takvime ekleyince ya da "Tamam" deyince boşalır.
const sabitProgramKalanAnahtari = 'takvim.eski_program';

/// Eski sabit programı takvime taşır. Her açılışta çağrılır: ayarda metin yoksa hiçbir şey yapmaz,
/// eski bir yedekten dönülünce yeniden çalışır. Dönen: eklenen kalem sayısı.
Future<int> sabitProgramiTasi(AppDatabase db, TakvimDeposu takvim) => db.transaction(() async {
      final r = await (db.select(db.appMeta)..where((m) => m.metaKey.equals(_ayarAnahtari))).getSingleOrNull();
      if (r == null) return 0;
      final Object? j;
      try {
        j = jsonDecode(r.metaValue);
      } on FormatException {
        return 0;
      }
      if (j is! Map<String, Object?>) return 0;
      final metin = j[_alan];
      if (metin is! String || metin.trim().isEmpty) return 0;
      final p = sabitProgramCoz(metin);
      final mevcut = await takvim.hepsi();
      var eklenen = 0;
      final kalanlar = [...p.okunamayan];
      for (final k in p.kalemler) {
        // Metnin kendi satırları birbirini elemesin diye yalnız önceden var olan kalemlere bakılır.
        final (eklenecek: x, :kalan) = cakismaAyir(k, mevcut);
        if (kalan != null) kalanlar.add('${gunlerMetni(kalan.gunler)} ${saatMetni(kalan.bas)}-${saatMetni(kalan.bit)} ${kalan.baslik}');
        if (x == null) continue;
        await takvim.ekle(tur: x.tur, baslik: x.baslik, gunler: x.gunler, baslangicDk: x.bas, bitisDk: x.bit);
        eklenen++;
      }
      if (kalanlar.isNotEmpty) {
        final eski = await sabitProgramKalani(db);
        await db.into(db.appMeta).insertOnConflictUpdate(
            AppMetaCompanion.insert(metaKey: sabitProgramKalanAnahtari, metaValue: {...eski, ...kalanlar}.join('\n')));
      }
      j.remove(_alan);
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _ayarAnahtari, metaValue: jsonEncode(j)));
      return eklenen;
    });

Future<List<String>> sabitProgramKalani(AppDatabase db) async {
  final r = await (db.select(db.appMeta)..where((m) => m.metaKey.equals(sabitProgramKalanAnahtari))).getSingleOrNull();
  return [for (final s in (r?.metaValue ?? '').split('\n')) if (s.trim().isNotEmpty) s];
}

Future<void> sabitProgramKalaniTemizle(AppDatabase db) =>
    (db.delete(db.appMeta)..where((m) => m.metaKey.equals(sabitProgramKalanAnahtari))).go();
