import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/data/koc_gorev_deposu.dart';
import 'package:kocum/features/koc/domain/koc_gorev.dart';

/// Hazır görevlerden yalnız [acik] olanlar kalır: test yalnız kendi sorusunu görsün.
Future<void> gorevleriKapat(AppDatabase db, {Set<String> acik = const {gorevEtut, gorevMerak}}) async {
  final d = KocGorevDeposu(db);
  for (final g in hazirGorevler) {
    if (!acik.contains(g.id)) await d.guncelle(g.id, durum: GorevDurumu.kapali);
  }
}
