import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../saglik/data/saglik_deposu.dart';
import '../../saglik/domain/saglik.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../domain/koc_gunluk_sorular.dart';
import '../domain/koc_tablo.dart' show bosDersEtiketi, tabloBos;

/// [gun] için yazılmış olanlar (günlük sorular bunlara bakar).
Future<GunKayitlari> gunKayitlari(AppDatabase db, DateTime gun) async {
  final g = gunAnahtariYaz(gun);
  final yer = await db.customSelect('SELECT DISTINCT yer FROM okulda_islenen WHERE tarih >= ? AND tarih < ?', variables: [
    Variable.withInt(DateTime(gun.year, gun.month, gun.day).millisecondsSinceEpoch ~/ 1000),
    Variable.withInt(DateTime(gun.year, gun.month, gun.day + 1).millisecondsSinceEpoch ~/ 1000),
  ]).get();
  final yerler = {for (final r in yer) r.read<String>('yer')};
  final tablolar = {
    for (final r in await db.customSelect("SELECT DISTINCT tablo_id FROM koc_tablo_satirlari WHERE gun = ? AND NOT (tablo_id = '$tabloBos' AND etiketler LIKE '%\"$bosDersEtiketi\"%')", variables: [Variable.withString(g)]).get()) r.read<String>('tablo_id'),
  };
  final saglik = SaglikDeposu(db, clock: () => gun);
  final uyku = saglikSec(kocaGidenSaglik(await saglik.son(gun: 1), await saglik.ayarOku())).where((s) => s.gun == g).firstOrNull;
  return GunKayitlari(uykuDk: uyku?.uyku?.uykuDk, okul: yerler.contains('okul'), kurs: yerler.contains('dyk'), bosZaman: tablolar.contains(tabloBos), tablolar: tablolar);
}

/// Açık tabloların adları: arşivdeki tablo sorulmaz.
Future<Map<String, String>> tabloAdlari(AppDatabase db) async => {for (final r in await (db.select(db.kocTablolar)..where((t) => t.durum.equals('acik'))).get()) r.id: r.ad};
