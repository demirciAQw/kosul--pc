import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/health_tables.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart';
import '../domain/koc_veri.dart';
import 'koc_bildirim_deposu.dart';

/// Koç mesaj kurallarının girdisini yerel veritabanından okur. SABİT parametreli SQL.
/// Her şey cihazda kalır, Claude'a GİTMEZ; uyku verisi `saglik.koc` ayarından bağımsız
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
    // Son temas: günlük notu ya da öğrencinin koça mesajı (gizli olanlar sayılmaz).
    final sohbet = await _q(
      "SELECT MAX(s.created_at) AS t FROM koc_sohbet s WHERE s.rol = 'ogrenci' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || s.id)",
    );
    final temaslar = [anlik.first.data['t'], sohbet.first.data['t']].whereType<num>().map((v) => v.toInt()).toList();
    final sonAnlik = temaslar.isEmpty ? null : DateTime.fromMillisecondsSinceEpoch(temaslar.reduce((a, b) => a > b ? a : b) * 1000);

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

    final sonOturum = await _q('SELECT MAX(ended_at) AS t FROM study_sessions WHERE ended_at IS NOT NULL');
    final takipler = await _q("SELECT soru, sorulacak FROM koc_takipler WHERE durum = 'acik' AND sorulacak > ? ORDER BY sorulacak LIMIT 10", [Variable.withInt(simdiSn)]);
    // Son 3 günün denemesi: yanlışı var ama hiçbir soru kartında fotoğraf yok.
    final deneme = await _q(
      'SELECT e.title AS ad FROM mock_exams e WHERE e.taken_on >= ? '
      'AND EXISTS (SELECT 1 FROM mock_exam_sections s WHERE s.exam_id = e.id AND s.wrong > 0) '
      'AND NOT EXISTS (SELECT 1 FROM question_cards q WHERE q.mock_exam_id = e.id AND q.question_image IS NOT NULL) '
      'ORDER BY e.taken_on DESC LIMIT 1',
      [Variable.withInt(gun.subtract(const Duration(days: 3)).millisecondsSinceEpoch ~/ 1000)],
    );
    return KocMesajGirdisi(
      simdi: simdi,
      ayar: ayar,
      gecmis: [for (final b in gecmis) b.kayit],
      sonAnlik: sonAnlik,
      bugunCalismaDk: calisma.round(),
      planKalan: _i(plan.first.data['n']),
      dunUykuDk: uyku,
      okulBitisleri: await _okulBitisleri(gun),
      sonOturumBitis: sonOturum.first.data['t'] == null ? null : DateTime.fromMillisecondsSinceEpoch(_i(sonOturum.first.data['t']) * 1000),
      takipler: [
        for (final r in takipler) (DateTime.fromMillisecondsSinceEpoch(_i(r.data['sorulacak']) * 1000), r.data['soru'] as String),
      ],
      denemeFotoEksik: deneme.isEmpty ? null : deneme.first.data['ad'] as String?,
    );
  }

  /// Bugün ve sonraki 2 gün için takvimdeki son dersin bitişi (gece yarısını geçen ders sayılmaz).
  Future<List<DateTime>> _okulBitisleri(DateTime gun) async {
    final dersler = await _q("SELECT gunler, baslangic_dk, bitis_dk FROM takvim_kalemleri WHERE tur = 'ders'");
    final sonuc = <DateTime>[];
    for (var i = 0; i < 3; i++) {
      final d = DateTime(gun.year, gun.month, gun.day + i);
      int? son;
      for (final r in dersler) {
        final bas = _i(r.data['baslangic_dk']);
        final bit = _i(r.data['bitis_dk']);
        if (bit <= bas || _i(r.data['gunler']) & (1 << (d.weekday - 1)) == 0) continue;
        if (son == null || bit > son) son = bit;
      }
      if (son != null) sonuc.add(DateTime(d.year, d.month, d.day, son ~/ 60, son % 60));
    }
    return sonuc;
  }

  /// Dün geceki uyku (bugün uyanılan gün): önce sağlık günlüğü, yoksa Anlık "yattım/kalktım".
  Future<int?> _dunUyku(DateTime simdi) async {
    final s = await _q(
      'SELECT uyku_toplam_dk AS dk FROM saglik_gunluk WHERE gun = ? AND uyku_toplam_dk IS NOT NULL ORDER BY $saglikKaynakSirasiSql LIMIT 1',
      [Variable.withString(gunAnahtari(simdi))],
    );
    final dk = s.firstOrNull?.data['dk'];
    if (_i(dk) > 0) return _i(dk);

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
