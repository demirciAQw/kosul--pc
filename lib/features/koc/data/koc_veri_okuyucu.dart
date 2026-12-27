import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/health_tables.dart';
import '../domain/koc_veri.dart';

/// Veritabanından [KocVeri] okur. SABİT parametreli SQL; gizli kayıtlar (`koc_gizli`)
/// SQL'de süzülür, yani koç tarafına hiç gelmez. Sağlık tabloları YALNIZ [uyku] true
/// verilirse okunur (uygulama `saglik.koc` ayarına bakar; CLI/MCP hiç vermez).
class KocVeriOkuyucu {
  KocVeriOkuyucu(this._db);
  final AppDatabase _db;

  static DateTime _t(Object? secs) => DateTime.fromMillisecondsSinceEpoch(((secs as num?) ?? 0).toInt() * 1000);
  static int _i(Object? v) => ((v as num?) ?? 0).toInt();

  Future<List<QueryRow>> _q(String sql, List<Variable> vars) => _db.customSelect(sql, variables: vars).get();

  /// [gun]: oturum ve anlık notlar için geriye bakış (varsayılan 60); sorular 180 gün.
  Future<KocVeri> oku({required DateTime simdi, bool uyku = false, int gun = 60}) async {
    final bas = Variable.withInt(simdi.subtract(Duration(days: gun)).millisecondsSinceEpoch ~/ 1000);
    final basSoru = Variable.withInt(simdi.subtract(const Duration(days: 180)).millisecondsSinceEpoch ~/ 1000);

    final oturumlar = [
      for (final r in await _q(
        "SELECT started_at, ended_at FROM study_sessions WHERE status = 'completed' AND ended_at IS NOT NULL AND started_at >= ? ORDER BY started_at",
        [bas],
      ))
        OturumOzu(basla: _t(r.data['started_at']), dakika: ((_i(r.data['ended_at']) - _i(r.data['started_at'])) / 60).round().clamp(0, 24 * 60)),
    ];

    final sorular = [
      for (final r in await _q(
        'SELECT c.status, c.subject, COALESCE(c.topic_text, n.title) AS konu, c.reason, c.created_at '
        'FROM question_cards c LEFT JOIN curriculum_nodes n ON n.id = c.meb_node_id '
        "WHERE c.created_at >= ? AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'question_cards:' || c.id) "
        'ORDER BY c.created_at',
        [basSoru],
      ))
        SoruOzu(
          durum: r.data['status'] as String,
          ders: r.data['subject'] as String,
          konu: r.data['konu'] as String?,
          neden: r.data['reason'] as String?,
          tarih: _t(r.data['created_at']),
        ),
    ];

    final denemeler = [
      for (final r in await _q(
        'SELECT e.title, e.taken_on, COALESCE(SUM(s.correct),0) AS d, COALESCE(SUM(s.wrong),0) AS y, COALESCE(SUM(s.blank),0) AS b '
        'FROM mock_exams e LEFT JOIN mock_exam_sections s ON s.exam_id = e.id GROUP BY e.id ORDER BY e.taken_on DESC LIMIT 12',
        const [],
      ))
        DenemeOzu(baslik: r.data['title'] as String, tarih: _t(r.data['taken_on']), dogru: _i(r.data['d']), yanlis: _i(r.data['y']), bos: _i(r.data['b'])),
    ];

    final planlar = [
      for (final r in await _q(
        'SELECT p.title, p.ends_on, COUNT(t.id) AS toplam, COALESCE(SUM(t.is_done),0) AS biten '
        'FROM study_plans p LEFT JOIN plan_tasks t ON t.plan_id = p.id '
        'WHERE p.completed_at IS NULL AND p.ends_on >= ? GROUP BY p.id ORDER BY p.ends_on LIMIT 5',
        [bas],
      ))
        PlanOzu(baslik: r.data['title'] as String, bitis: _t(r.data['ends_on']), gorevToplam: _i(r.data['toplam']), gorevBitti: _i(r.data['biten'])),
    ];

    final anlik = [
      for (final r in await _q(
        'SELECT a.created_at, a.mood FROM anlik_notes a '
        "WHERE a.created_at >= ? AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'anlik_notes:' || a.id) ORDER BY a.created_at",
        [bas],
      ))
        AnlikOzu(tarih: _t(r.data['created_at']), mood: r.data['mood'] == null ? null : _i(r.data['mood'])),
    ];

    List<UykuGecesi>? uykuListe;
    if (uyku) {
      final basGun = gunAnahtari(simdi.subtract(Duration(days: gun)));
      uykuListe = [
        // Elle "yok" denmiş gün (0) alttaki kaynağa düşmez, sayılmaz.
        for (final r in await _q(
          'SELECT gun, uyku_toplam_dk AS dk, MIN($saglikKaynakSirasiSql) FROM saglik_gunluk WHERE uyku_toplam_dk IS NOT NULL AND gun >= ? GROUP BY gun ORDER BY gun',
          [Variable.withString(basGun)],
        ))
          if (_i(r.data['dk']) > 0) UykuGecesi(gun: DateTime.parse(r.data['gun'] as String), dakika: _i(r.data['dk'])),
      ];
    }

    return KocVeri(simdi: simdi, oturumlar: oturumlar, sorular: sorular, denemeler: denemeler, planlar: planlar, anlikNotlar: anlik, uyku: uykuListe);
  }
}
