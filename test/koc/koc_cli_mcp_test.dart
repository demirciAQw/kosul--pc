import 'dart:io';

import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/cli/kocum_cli.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/mcp/kocum_tools.dart';
import 'package:kocum/mcp/mcp_server.dart';

final t = DateTime(2026, 11, 20, 10);
final sec = t.millisecondsSinceEpoch ~/ 1000;

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(), 'pc');
    await db.customSelect('SELECT 1').get();
    await db.customStatement(
      "INSERT INTO question_cards (id, status, origin, source_name, subject, difficulty, is_starred, search_text, created_at, topic_text) "
      "VALUES ('q1','wrong','independent','K','TYT Matematik',5,0,'turev sorusu',?, 'Türev'), "
      "('q2','wrong','independent','K','TYT Matematik',5,0,'gizlikonu sorusu',?, 'GIZLIKONU')",
      [sec, sec],
    );
    await db.customStatement(
      "INSERT INTO anlik_notes (id, created_at, updated_at, body, kind, search_text) VALUES ('n1',?,?,'Işık notu','anlik','isik notu'), ('n2',?,?,'gizli ışık','anlik','gizli isik')",
      [sec, sec, sec, sec],
    );
  });
  tearDown(() => db.close());

  Future<({int code, String out, String err})> kocum(List<String> args) async {
    final out = StringBuffer(), err = StringBuffer();
    final code = await runKocum(args, db: db, out: out.writeln, err: err.writeln, now: () => t);
    return (code: code, out: out.toString(), err: err.toString());
  }


  group('CLI', () {
    test('ozet, iliski, ara: kanal cli, her çağrı bir günlük satırı; --json satır listesi', () async {
      final o = await kocum(['ozet']);
      expect(o.code, 0);
      expect(jsonDecode(o.out)['ozet'], contains('ÖZET'));
      expect(jsonDecode((await kocum(['ozet', '--json'])).out)['satirlar'], isA<List>());
      expect(jsonDecode((await kocum(['iliski'])).out)['iliski'], contains('nedensellik değildir'));
      final a = jsonDecode((await kocum(['ara', 'ışık', '--limit', '1'])).out);
      expect(a['sayi'], 1);
      final rows = await db.select(db.kocOkumaGunlugu).get();
      expect(rows.map((r) => (r.kanal, r.komut)), [('cli', 'ozet'), ('cli', 'ozet'), ('cli', 'iliski'), ('cli', 'ara')]);
    });

    test('uyku HİÇ: sağlık tablosunda veri olsa da özet/ilişkide uyku yok', () async {
      for (var i = 1; i <= 25; i++) {
        await db.customStatement(
            "INSERT INTO saglik_gunluk (id, gun, uyku_toplam_dk, kaynak, created_at, updated_at) VALUES (?, ?, 480, 'manuel', 1, 1)", ['h$i', '2026-11-${i.toString().padLeft(2, '0')}']);
      }
      expect((await kocum(['ozet'])).out, isNot(contains('Uyku')));
      expect((await kocum(['iliski'])).out, isNot(contains('uyku')));
    });

    test('gizli ekle/liste; gizlenemeyen tablo reddedilir; kaldır komutu yok', () async {
      final e = await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      expect(e.code, 0);
      expect(jsonDecode((await kocum(['gizli', 'liste'])).out)['gizli'], [{'tablo': 'anlik_notes', 'id': 'n2'}]);
      final bad = await kocum(['gizli', 'ekle', 'study_sessions', 'x']);
      expect(bad.code, 2);
      expect(bad.err, contains('gizlenemez'));
      expect((await kocum(['gizli', 'kaldir', 'anlik_notes', 'n2'])).code, 2);
      expect(await db.select(db.kocGizli).get(), hasLength(1));
    });

    test('gizli kayıt ara/ozet çıktısına girmez', () async {
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      await kocum(['gizli', 'ekle', 'question_cards', 'q2']);
      final a = (await kocum(['ara', 'isik'])).out;
      expect(a, contains('n1'));
      expect(a, isNot(contains('n2')));
      expect((await kocum(['ara', 'gizlikonu'])).out, contains('"sayi": 0'));
    });

    test('sorgu: yasak tablolar ve nitelemeler (büyük/küçük harf duyarsız) reddedilir', () async {
      for (final sql in [
        'SELECT * FROM saglik_gunluk',
        'select * from SAGLIK_stres',
        'SELECT * FROM koc_sohbet',
        'SELECT * FROM "koc_gizli"',
        'SELECT * FROM degisiklikler',
        'SELECT * FROM Cakismalar',
        'SELECT name FROM sqlite_master',
        'SELECT * FROM main.books',
        'SELECT * FROM TEMP.x',
        'WITH a AS (SELECT * FROM koc_hakkimda) SELECT * FROM a',
      ]) {
        final r = await kocum(['sorgu', sql]);
        expect(r.code, 2, reason: sql);
        expect(r.err, contains('okunamaz'), reason: sql);
      }
      final ok = await kocum(['sorgu', 'SELECT COUNT(*) AS n FROM question_cards']);
      expect(ok.code, 0);
    });

    test('sorgu: gizli kayıt yokken not/soru tabloları açık; varken reddedilir', () async {
      expect((await kocum(['sorgu', 'SELECT id FROM anlik_notes'])).code, 0);
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      for (final sql in ['SELECT id FROM anlik_notes', 'select * from Question_Cards', 'SELECT * FROM ink_page_text', 'SELECT * FROM ink_note_pages']) {
        final r = await kocum(['sorgu', sql]);
        expect(r.code, 2, reason: sql);
        expect(r.err, contains('Gizli kayıt var'), reason: sql);
      }
      expect((await kocum(['sorgu', 'SELECT COUNT(*) FROM books'])).code, 0);
    });

    test('sorgu İZİN LİSTESİ: gizli varken yan tablolar (ocr_results, ink_page_items...) reddedilir', () async {
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      for (final sql in [
        'SELECT full_text FROM ocr_results',
        'SELECT payload FROM ink_page_items',
        'SELECT * FROM ink_strokes',
        'SELECT * FROM anlik_note_people',
        'SELECT * FROM people',
        'SELECT * FROM anlik_note_tags',
        'SELECT * FROM anlik_links',
        'SELECT * FROM question_card_tags',
        'SELECT * FROM review_states',
        'SELECT * FROM ink_page_tags',
        'SELECT * FROM ink_page_people',
        'SELECT text FROM solved_questions',
        'SELECT 1 FROM books b JOIN ocr_results o ON 1=1',
        'WITH a AS (SELECT * FROM ocr_results) SELECT * FROM a',
        'SELECT * FROM books, "OCR_RESULTS"',
      ]) {
        final r = await kocum(['sorgu', sql]);
        expect(r.code, 2, reason: sql);
        expect(r.err, contains('Gizli kayıt var'), reason: sql);
      }
      expect((await kocum(['sorgu', 'WITH a AS (SELECT * FROM books) SELECT COUNT(*) AS n FROM a'])).code, 0);
    });

    test('sorgu İZİN LİSTESİ: gizli yokken izinli tablo çalışır; listede olmayan tablo hep reddedilir', () async {
      expect((await kocum(['sorgu', 'SELECT COUNT(*) FROM ocr_results'])).code, 0);
      expect((await kocum(['sorgu', 'SELECT COUNT(*) FROM people'])).code, 0);
      expect((await kocum(['sorgu', 'SELECT COUNT(*) FROM solved_questions'])).code, 0);
      for (final sql in [
        'SELECT * FROM app_meta',
        'SELECT * FROM pdf_documents',
        'SELECT * FROM silme_onerileri',
        'SELECT * FROM esitleme_durum',
        'SELECT 1 FROM books, app_meta',
        'SELECT * FROM pragma_table_info(\'books\')',
        'SELECT * FROM json_each(\'[1]\')',
      ]) {
        final r = await kocum(['sorgu', sql]);
        expect(r.code, 2, reason: sql);
        expect(r.err, contains('okunamaz'), reason: sql);
      }
    });

    test('geri-al: koc_* kaydını ve claude dışı kaynağı geri almaz; oturumda koc_* atlanır', () async {
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2', '--oturum', 'o1']);
      await kocum(['not-ekle', 'yeni not', '--oturum', 'o1']);
      final koc = (await db.customSelect("SELECT id FROM degisiklikler WHERE tablo = 'koc_gizli'").get()).map((r) => r.read<String>('id')).toList();
      expect(koc, isNotEmpty);
      final r = await kocum(['geri-al', koc.first]);
      expect(r.code, 1);
      expect(r.err, contains('geri alınamaz'));
      final os = await kocum(['geri-al', '--oturum', 'o1']);
      expect(os.code, 0);
      expect(await db.select(db.kocGizli).get(), hasLength(1)); // gizlilik duruyor
      // claude olmayan kaynaktan değişiklik: geri alınmaz.
      await db.customStatement("UPDATE anlik_notes SET body = 'pc elinden' WHERE id = 'n1'");
      final pc = (await db.customSelect("SELECT id FROM degisiklikler WHERE kaynak <> 'claude' AND tablo = 'anlik_notes' ORDER BY yerel_sira DESC LIMIT 1").get()).map((r) => r.read<String>('id')).toList();
      expect(pc, isNotEmpty);
      final x = await kocum(['geri-al', pc.first]);
      expect(x.code, 1);
      expect(x.err, contains('Claude'));
    });

    test('duzelt ve sil-oner koç tablolarını reddeder', () async {
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      await db.customStatement("INSERT INTO koc_sohbet (id, rol, metin, kaynak, created_at) VALUES ('s1','ahmet','x','ben',1)");
      expect((await kocum(['duzelt', 'koc_sohbet', 's1', 'metin', 'y'])).err, contains('düzeltilemez'));
      expect((await kocum(['duzelt', 'koc_gizli', 'anlik_notes:n2', 'tablo', 'y'])).code, 1);
      expect((await kocum(['sil-oner', 'koc_sohbet', 's1'])).code, 1);
      expect((await db.select(db.kocSohbet).getSingle()).metin, 'x');
    });

    test('disa-aktar gizli notu yazmaz', () async {
      await kocum(['gizli', 'ekle', 'anlik_notes', 'n2']);
      final dir = await Directory.systemTemp.createTemp('koc_disa');
      addTearDown(() => dir.delete(recursive: true));
      final r = await kocum(['disa-aktar', dir.path]);
      expect(r.code, 0);
      expect(jsonDecode(r.out)['not'], 1);
      final text = [for (final f in dir.listSync(recursive: true).whereType<File>()) f.readAsStringSync()].join('\n');
      expect(text, contains('Işık notu'));
      expect(text, isNot(contains('gizli ışık')));
    });

    test('okuma-gunlugu satırları; yardım yeni komutları anlatır', () async {
      await kocum(['ozet']);
      final r = jsonDecode((await kocum(['okuma-gunlugu', '--limit', '5'])).out);
      expect(r['sayi'], 1);
      expect(r['satirlar'].first['komut'], 'ozet');
      expect(r['satirlar'].first['kanal'], 'cli');
      for (final k in ['ozet', 'iliski', 'ara <metin>', 'gizli liste', 'gizli ekle', 'okuma-gunlugu']) {
        expect(kocumUsage, contains(k));
      }
      expect(kocumUsage, isNot(contains('gizli kaldir <')));
    });
  });

  group('MCP', () {
    late McpServer s;
    Future<Map<String, dynamic>> call(String name, [Map<String, Object?> args = const {}]) async {
      final r = jsonDecode((await s.handleLine(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call', 'params': {'name': name, 'arguments': args}})))!) as Map<String, dynamic>;
      final res = r['result'] as Map<String, dynamic>;
      expect(res['isError'] ?? false, isFalse, reason: jsonEncode(res));
      return jsonDecode((res['content'] as List).first['text'] as String) as Map<String, dynamic>;
    }

    setUp(() async {
      await db.customStatement("INSERT INTO koc_gizli (id, tablo, satir_id, created_at) VALUES ('question_cards:q2','question_cards','q2',1), ('anlik_notes:n2','anlik_notes','n2',1)");
      await lockReadOnly(db);
      s = McpServer(tools: buildKocumTools(db));
    });

    test('koc_ozet ve koc_iliski listelenir (salt okuma), kanal mcp, kilit yeniden kapanır', () async {
      final list = jsonDecode((await s.handleLine(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'})))!)['result']['tools'] as List;
      expect(list.map((e) => e['name']), containsAll(['koc_ozet', 'koc_iliski', 'ara']));
      expect((await call('koc_ozet'))['ozet'], contains('ÖZET'));
      expect((await call('koc_iliski'))['iliski'], contains('nedensellik'));
      final rows = await db.select(db.kocOkumaGunlugu).get();
      expect(rows.map((r) => (r.kanal, r.komut)), [('mcp', 'ozet'), ('mcp', 'iliski')]);
      expect((await db.customSelect('PRAGMA query_only').getSingle()).read<int>('query_only'), 1);
      await expectLater(db.customStatement("INSERT INTO koc_kullanim (id) VALUES ('z')"), throwsA(anything));
    });

    test('ara, yanlis_sorular, konu_analizi gizliyi süzer; uyku hiçbir araçta yok', () async {
      final a = await call('ara', {'sorgu': 'isik'});
      expect((a['notlar'] as List).map((e) => e['id']), ['n1']);
      expect((await call('ara', {'sorgu': 'gizlikonu'}))['sorular'], isEmpty);
      expect(((await call('yanlis_sorular', {'durum': 'hepsi'}))['sorular'] as List).map((q) => q['id']), ['q1']);
      expect(jsonEncode(await call('konu_analizi')), isNot(contains('GIZLIKONU')));
      await db.customStatement("PRAGMA query_only = OFF");
      for (var i = 1; i <= 25; i++) {
        await db.customStatement("INSERT INTO saglik_gunluk (id, gun, uyku_toplam_dk, kaynak, created_at, updated_at) VALUES (?, ?, 4242, 'manuel', 1, 1)", ['h$i', '2026-11-${i.toString().padLeft(2, '0')}']);
      }
      await db.customStatement("PRAGMA query_only = ON");
      expect(jsonEncode(await call('koc_ozet')), isNot(contains('Uyku')));
      expect(jsonEncode(await call('koc_iliski')), isNot(contains('uyku')));
    });

    test('ozet: gizli soru ve not sayılmaz', () async {
      final o = await call('ozet');
      expect(o['sorular']['toplam'], 1);
      expect(o['sorular']['duruma_gore'], {'wrong': 1});
      expect(o['anlik_notlar'], 1);
    });

    test('--yaz modunda günlük kilitsiz yazılır', () async {
      await db.customStatement('PRAGMA query_only = OFF');
      s = McpServer(tools: buildKocumTools(db, write: true));
      await call('koc_ozet');
      expect(await db.select(db.kocOkumaGunlugu).get(), hasLength(1));
    });
  });
}
