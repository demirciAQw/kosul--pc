import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_ara.dart';
import 'koc_kanal_deposu.dart' show genelKanallarSql;

/// Koç araması: anlık notlar, soru kartları, el yazısı sayfa metni, koç sohbeti, ders notları.
/// Gizli kayıtlar SQL'de süzülür; sayfa için `ink_note_pages` gizlisi sayılır.
/// Anlık ve soru `search_text` (normalizeTr) üzerinden SQL'de; sayfa ve sohbet metni
/// normalleştirilmiş sütun taşımadığı için en yeni [_tarama] satır içinde Dart'ta aranır.
class KocAramaDeposu {
  KocAramaDeposu(this._db);
  final AppDatabase _db;

  static const _tarama = 2000;

  static DateTime _t(Object? secs) => DateTime.fromMillisecondsSinceEpoch(((secs as num?) ?? 0).toInt() * 1000);

  static String _like(List<String> kelimeler) => kelimeler.map((w) => w.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')).toList().join('%');

  Future<List<AraParcasi>> ara(String sorgu, {Set<AraTur>? turler, int? sinir}) async {
    final kelimeler = araKelimeleri(sorgu);
    if (kelimeler.isEmpty) return const [];
    final lim = araSinir(sinir);
    final secili = turler == null || turler.isEmpty ? AraTur.values.toSet() : turler;
    final out = <AraParcasi>[];

    // Kelimelerin hepsi (sırasız) geçmeli: her kelime ayrı LIKE.
    String kosul(String sutun) => kelimeler.map((_) => "$sutun LIKE ? ESCAPE '\\'").join(' AND ');
    List<Variable> vars() => [for (final w in kelimeler) Variable.withString('%${_like([w])}%')];

    if (secili.contains(AraTur.anlik)) {
      final r = await _db.customSelect(
        'SELECT a.id, a.body, a.created_at FROM anlik_notes a WHERE ${kosul('a.search_text')} '
        "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'anlik_notes:' || a.id) ORDER BY a.created_at DESC LIMIT ?",
        variables: [...vars(), Variable.withInt(lim)],
      ).get();
      for (final x in r) {
        out.add(AraParcasi(tur: AraTur.anlik, id: x.data['id'] as String, tarih: _t(x.data['created_at']), parca: araParcasi(x.data['body'] as String, sorgu)));
      }
    }
    if (secili.contains(AraTur.soru)) {
      final r = await _db.customSelect(
        "SELECT c.id, c.subject, c.status, COALESCE(c.note, '') AS note, COALESCE(c.topic_text, '') AS konu, c.created_at FROM question_cards c "
        "WHERE ${kosul('c.search_text')} AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'question_cards:' || c.id) "
        'ORDER BY c.created_at DESC LIMIT ?',
        variables: [...vars(), Variable.withInt(lim)],
      ).get();
      for (final x in r) {
        final metin = [x.data['konu'], x.data['note']].where((e) => (e as String).isNotEmpty).join(' — ');
        out.add(AraParcasi(
          tur: AraTur.soru,
          id: x.data['id'] as String,
          tarih: _t(x.data['created_at']),
          baslik: '${x.data['subject']} (${x.data['status']})',
          parca: araParcasi(metin, sorgu),
        ));
      }
    }
    if (secili.contains(AraTur.sayfa)) {
      final r = await _db.customSelect(
        'SELECT t.page_id, t.body, t.updated_at FROM ink_page_text t WHERE t.deleted = 0 '
        "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'ink_note_pages:' || t.page_id) ORDER BY t.updated_at DESC LIMIT ?",
        variables: [Variable.withInt(_tarama)],
      ).get();
      var n = 0;
      for (final x in r) {
        final body = x.data['body'] as String;
        if (!araEslesir(body, kelimeler)) continue;
        out.add(AraParcasi(tur: AraTur.sayfa, id: x.data['page_id'] as String, tarih: _t(x.data['updated_at']), parca: araParcasi(body, sorgu)));
        if (++n >= lim) break;
      }
    }
    if (secili.contains(AraTur.sohbet)) {
      final r = await _db.customSelect(
        "SELECT s.id, s.metin, s.created_at, s.kanal IN $genelKanallarSql AS genel FROM koc_sohbet s WHERE s.rol != 'ikinci_gorus' "
        "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || s.id) ORDER BY s.created_at DESC LIMIT ?",
        variables: [Variable.withInt(_tarama)],
      ).get();
      var n = 0;
      for (final x in r) {
        final metin = x.data['metin'] as String;
        if (!araEslesir(metin, kelimeler)) continue;
        out.add(AraParcasi(tur: AraTur.sohbet, id: x.data['id'] as String, tarih: _t(x.data['created_at']), baslik: x.data['genel'] == 1 ? 'genel sohbet' : null, parca: araParcasi(metin, sorgu)));
        if (++n >= lim) break;
      }
    }
    if (secili.contains(AraTur.not)) {
      final r = await _db.customSelect(
        "SELECT n.id, n.subject, COALESCE(n.title, '') AS title, n.body, n.created_at FROM study_notes n "
        "WHERE NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'study_notes:' || n.id) ORDER BY n.created_at DESC LIMIT ?",
        variables: [Variable.withInt(_tarama)],
      ).get();
      var n = 0;
      for (final x in r) {
        final metin = '${x.data['title']}\n${x.data['body']}'.trim();
        if (!araEslesir('${x.data['subject']} $metin', kelimeler)) continue;
        out.add(AraParcasi(tur: AraTur.not, id: x.data['id'] as String, tarih: _t(x.data['created_at']), baslik: x.data['subject'] as String, parca: araParcasi(metin, sorgu)));
        if (++n >= lim) break;
      }
    }
    return out;
  }
}
