import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart';
import '../domain/koc_veri.dart';
import 'koc_bildirim_deposu.dart';

/// Koç mesaj kurallarının girdisini yerel veritabanından okur. SABİT parametreli SQL.
/// Her şey cihazda kalır, Claude'a GİTMEZ; uyku verisi `saglik.rapora_dahil` ayarından bağımsız
/// kullanılabilir (yalnız yerel kural için). Gizli (`koc_gizli`) Anlık notlar sayılmaz.
class KocMesajGirdiOkuyucu {
  KocMesajGirdiOkuyucu(this._db, this._bildirimler);
  final AppDatabase _db;
  final KocBildirimDeposu _bildirimler;

  static int _i(Object? v) => ((v as num?) ?? 0).toInt();

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  Future<KocMesajGirdisi> oku({required DateTime simdi, required KocMesajAyarlari ayar}) async {
    final gun = gunBasi(simdi);
    final gunSn = Variable.withInt(gun.millisecondsSinceEpoch ~/ 1000);
    final simdiSn = simdi.millisecondsSinceEpoch ~/ 1000;

    final anlik = await _q(
      "SELECT MAX(a.created_at) AS t FROM anlik_notes a WHERE a.kind = 'anlik' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'anlik_notes:' || a.id)",
    );
    final sonAnlik = anlik.first.data['t'] == null ? null : DateTime.fromMillisecondsSinceEpoch(_i(anlik.first.data['t']) * 1000);

    // Bugün biten oturumlar + süren oturum (şimdiye kadar).
    final oturum = await _q(
      'SELECT started_at, ended_at, status FROM study_sessions WHERE started_at >= ? ',
      [gunSn],
    );
    var calisma = 0.0;
    for (final r in oturum) {
      final bas = _i(r.data['started_at']);
      if (r.data['ended_at'] == null && r.data['status'] != 'running') continue;
      final bit = r.data['ended_at'] == null ? simdiSn : _i(r.data['ended_at']);
      calisma += ((bit - bas) / 60).clamp(0, 24 * 60);
    }

    final plan = await _q(
      'SELECT COUNT(t.id) AS n FROM plan_tasks t JOIN study_plans p ON p.id = t.plan_id '
      'WHERE p.completed_at IS NULL AND p.starts_on <= ? AND p.ends_on >= ? AND t.is_done = 0',
      [Variable.withInt(simdiSn), gunSn],
    );

    final uyku = await _dunUyku(simdi);
    final gecmis = await _bildirimler.sonGunler();
    return KocMesajGirdisi(
      simdi: simdi,
      ayar: ayar,
      gecmis: [for (final b in gecmis) b.kayit],
      sonAnlik: sonAnlik,
      bugunCalismaDk: calisma.round(),
      planKalan: _i(plan.first.data['n']),
      dunUykuDk: uyku,
    );
  }

  /// Dün geceki uyku (bugün uyanılan gün): önce sağlık günlüğü, yoksa Anlık "yattım/kalktım".
  Future<int?> _dunUyku(DateTime simdi) async {
    final s = await _q(
      'SELECT MAX(uyku_toplam_dk) AS dk FROM saglik_gunluk WHERE gun = ? AND uyku_toplam_dk > 0',
      [Variable.withString(gunAnahtari(simdi))],
    );
    final dk = s.first.data['dk'];
    if (dk != null) return _i(dk);

    final gun = gunBasi(simdi);
    final dun = gun.subtract(const Duration(hours: 12));
    final notlar = await _q(
      "SELECT kind, created_at FROM anlik_notes WHERE kind IN ('uyku_yattim', 'uyku_kalktim') AND created_at >= ? ORDER BY created_at",
      [Variable.withInt(dun.millisecondsSinceEpoch ~/ 1000)],
    );
    int? yattim;
    int? sure;
    for (final r in notlar) {
      final t = _i(r.data['created_at']);
      if (r.data['kind'] == 'uyku_yattim') {
        yattim = t;
      } else if (yattim != null && t >= gun.millisecondsSinceEpoch ~/ 1000) {
        // Bugün kalkılan gece.
        sure = ((t - yattim) / 60).round();
        yattim = null;
      } else {
        yattim = null;
      }
    }
    return sure != null && sure > 0 && sure < 24 * 60 ? sure : null;
  }
}
