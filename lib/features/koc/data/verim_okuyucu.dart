import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/verim.dart';

/// Son [gun] günün sonuç girilmiş oturum kalemleri.
Future<List<VerimKaydi>> verimKayitlari(AppDatabase db, DateTime simdi, {int gun = 120}) async {
  final satirlar = await db.customSelect(
    'SELECT s.id AS oturum, s.started_at, s.ended_at, i.subject, i.meb_node_id, i.correct, i.wrong, i.blank, b.title AS kitap, b.subject AS kitap_ders, '
    // Oturumda tek kitap ve her kalemin sonucu varsa süre o kitabındır.
    '(SELECT COUNT(DISTINCT COALESCE(x.book_id, \'\')) FROM session_items x WHERE x.session_id = s.id) AS kitap_sayisi, '
    '(SELECT COUNT(*) FROM session_items x WHERE x.session_id = s.id AND x.correct IS NULL) AS sonucsuz '
    'FROM study_sessions s JOIN session_items i ON i.session_id = s.id LEFT JOIN books b ON b.id = i.book_id '
    'WHERE s.ended_at IS NOT NULL AND s.started_at >= ? AND i.correct IS NOT NULL ORDER BY s.started_at',
    variables: [Variable.withInt(simdi.subtract(Duration(days: gun)).millisecondsSinceEpoch ~/ 1000)],
  ).get();
  int i(Object? v) => ((v as num?) ?? 0).toInt();
  return [
    for (final r in satirlar)
      VerimKaydi(
        oturum: r.data['oturum'] as String,
        bas: DateTime.fromMillisecondsSinceEpoch(i(r.data['started_at']) * 1000),
        ders: (r.data['subject'] ?? r.data['kitap_ders'] ?? '') as String,
        kitap: r.data['kitap'] as String?,
        konu: r.data['meb_node_id'] as String?,
        dakika: i(r.data['kitap_sayisi']) == 1 && i(r.data['sonucsuz']) == 0 ? (i(r.data['ended_at']) - i(r.data['started_at'])) ~/ 60 : null,
        dogru: i(r.data['correct']),
        yanlis: i(r.data['wrong']),
        bos: i(r.data['blank']),
      ),
  ];
}
