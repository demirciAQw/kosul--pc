import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/ekran_suresi.dart';

/// Ölçümler (`ekran_suresi`, YEREL: deftere ve eşitlemeye girmez).
class EkranSuresiDeposu {
  EkranSuresiDeposu(this._db);
  final AppDatabase _db;

  Future<void> kaydet(OlcumAraligi a, List<UygulamaSuresi> uygulamalar) {
    final toplam = uygulamalar.fold<int>(0, (s, u) => s + u.dk);
    return _db.into(_db.ekranSuresi).insertOnConflictUpdate(EkranSuresiCompanion.insert(
          id: a.id,
          baslangic: a.bas.millisecondsSinceEpoch ~/ 1000,
          bitis: a.bit.millisecondsSinceEpoch ~/ 1000,
          toplamDk: toplam,
          uygulamalar: Value(jsonEncode([for (final u in uygulamalar.take(a.baglam == 'gun' ? 20 : 8)) u.toJson()])),
          baglam: Value(a.baglam),
        ));
  }

  Future<List<EkranOlcumu>> son({required DateTime baslangic}) async => [
        for (final r in await (_db.select(_db.ekranSuresi)
              ..where((t) => t.baslangic.isBiggerOrEqualValue(baslangic.millisecondsSinceEpoch ~/ 1000))
              ..orderBy([(t) => OrderingTerm.desc(t.baslangic)]))
            .get())
          EkranOlcumu(
            id: r.id,
            bas: DateTime.fromMillisecondsSinceEpoch(r.baslangic * 1000),
            bit: DateTime.fromMillisecondsSinceEpoch(r.bitis * 1000),
            toplamDk: r.toplamDk,
            uygulamalar: EkranOlcumu.uygulamaAyristir(r.uygulamalar),
            baglam: r.baglam,
          ),
      ];

  /// Kayıtlı gün ölçümleri: kimlik → ölçümün bitişi.
  Future<Map<String, DateTime>> gunler() async => {
        for (final r in await (_db.select(_db.ekranSuresi)..where((t) => t.baglam.equals('gun'))).get())
          r.id: DateTime.fromMillisecondsSinceEpoch(r.bitis * 1000),
      };

  /// Son 36 saatte biten çalışma oturumları (başlangıç, bitiş).
  Future<List<(DateTime, DateTime)>> sonOturumlar(DateTime simdi) async {
    final sinir = simdi.subtract(const Duration(hours: 36)).millisecondsSinceEpoch ~/ 1000;
    final rows = await _db
        .customSelect('SELECT started_at, ended_at FROM study_sessions WHERE ended_at IS NOT NULL AND ended_at >= ?', variables: [Variable<int>(sinir)])
        .get();
    return [
      for (final r in rows)
        (
          DateTime.fromMillisecondsSinceEpoch(r.read<int>('started_at') * 1000),
          DateTime.fromMillisecondsSinceEpoch(r.read<int>('ended_at') * 1000),
        ),
    ];
  }
}
