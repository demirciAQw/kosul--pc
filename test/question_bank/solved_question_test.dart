import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/core/utils/id_generator.dart';
import 'package:kocum/features/curriculum/domain/curriculum.dart';
import 'package:kocum/features/ledger/domain/change_view.dart';
import 'package:kocum/features/library/domain/library.dart';
import 'package:kocum/features/library/domain/progress.dart';
import 'package:kocum/features/question_bank/domain/phone_attempts.dart';
import 'package:kocum/features/question_bank/data/solved_question_repository.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';

class _Ids implements IdGenerator {
  var n = 0;
  @override
  String next() => 's${(n++).toString().padLeft(3, '0')}';
}

final _t = DateTime(2026, 11, 29, 10);

Future<AppDatabase> _open([String source = 'telefon']) async {
  final db = AppDatabase(NativeDatabase.memory(), source);
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

void main() {
  group('depo', () {
    late AppDatabase db;
    late SolvedQuestionRepository repo;
    setUp(() async {
      db = await _open();
      repo = SolvedQuestionRepository(db, ids: _Ids());
    });

    test('ekle ve listele; aynı soru tekrar çözülünce yeni satır', () async {
      final a = await repo.add(pdfDocumentId: 'd1', pdfPage: 3, number: 7, result: AttemptResult.wrong, solvedAt: _t, seconds: 90, topicKey: 'meb:x', types: {'paragraf', 'olumsuz'}, text: '  Hangisine değinilmemiştir?  ', questionId: 'q1');
      final b = await repo.add(pdfDocumentId: 'd1', pdfPage: 3, number: 7, result: AttemptResult.correct, solvedAt: _t.add(const Duration(days: 2)));
      expect(a, isNot(b));
      final all = await repo.list();
      expect(all.map((r) => r.id), [a, b]);
      expect(all.first.questionText, 'Hangisine değinilmemiştir?');
      expect(all.first.types, 'olumsuz,paragraf');
      expect(all.first.seconds, 90);
      expect(all.first.questionId, 'q1');
      expect(all.last.topicKey, isNull);
      expect(all.last.types, '');
      expect((await repo.byId(a))!.result, 'wrong');
    });

    test('since (dahil), belgeye ve sayfaya göre', () async {
      await repo.add(pdfDocumentId: 'd1', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t);
      await repo.add(pdfDocumentId: 'd1', pdfPage: 1, result: AttemptResult.blank, solvedAt: _t.add(const Duration(days: 1)));
      await repo.add(pdfDocumentId: 'd2', pdfPage: 0, result: AttemptResult.wrong, solvedAt: _t.add(const Duration(days: 2)));
      expect(await repo.list(since: _t.add(const Duration(days: 1))), hasLength(2));
      expect(await repo.list(limit: 1), hasLength(1));
      expect(await repo.listForDocument('d1'), hasLength(2));
      expect(await repo.listForDocument('d1', page: 1), hasLength(1));
      expect(await repo.listForDocument('d1', since: _t.add(const Duration(hours: 1))), hasLength(1));
      expect(await repo.listForDocument('yok'), isEmpty);
    });

    test('metin 1000 karakterde kesilir; geçersiz girdi reddedilir', () async {
      final id = await repo.add(pdfDocumentId: 'd', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t, text: 'a' * 1500);
      expect((await repo.byId(id))!.questionText!.length, kSolvedTextMax);
      await expectLater(repo.add(pdfDocumentId: '', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t), throwsArgumentError);
      await expectLater(repo.add(pdfDocumentId: 'd', pdfPage: -1, result: AttemptResult.correct, solvedAt: _t), throwsArgumentError);
      await expectLater(repo.add(pdfDocumentId: 'd', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t, types: {'a,b'}), throwsArgumentError);
    });

    test('toAttemptRecords: öğrenme hesabına girer', () async {
      Future<void> add(AttemptResult r, int day) => repo.add(pdfDocumentId: 'd', pdfPage: 0, result: r, solvedAt: _t.add(Duration(days: day)), topicKey: 'T', types: {'a'}, text: 'ilk metin kök');
      await add(AttemptResult.wrong, 0);
      for (var i = 1; i <= 4; i++) {
        await add(AttemptResult.correct, i);
      }
      final recs = await repo.toAttemptRecords();
      expect(recs, hasLength(5));
      expect(recs.first.result, AttemptResult.wrong);
      expect(recs.first.types, {'a'});
      expect(recs.first.at, _t);
      final p = computeWrongProgress(recs).single;
      expect((p.correct, p.total, p.status), (4, 4, LearnStatus.learned));
      expect(await repo.toAttemptRecords(since: _t.add(const Duration(days: 4))), hasLength(1));
      // Bozuk sonuç değeri atlanır.
      await db.customStatement("UPDATE solved_questions SET result = 'x' WHERE id = 's000'");
      expect(await repo.toAttemptRecords(), hasLength(4));
    });

    test('delete yalnız o satırı siler', () async {
      final a = await repo.add(pdfDocumentId: 'd', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t);
      await repo.add(pdfDocumentId: 'd', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t);
      await repo.delete(a);
      expect(await repo.list(), hasLength(1));
    });
  });

  group('defter', () {
    test('tetikleyici deftere yazar, etiket "Çözülen soru", sütun adı text', () async {
      final db = await _open();
      final repo = SolvedQuestionRepository(db, ids: _Ids());
      final id = await repo.add(pdfDocumentId: 'd', pdfPage: 2, number: 4, result: AttemptResult.wrong, solvedAt: _t, text: 'Kök metni burada');
      final rows = await db.customSelect("SELECT * FROM degisiklikler WHERE tablo = 'solved_questions'").get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('satir_id'), id);
      final ch = (await LedgerService(db).pendingFor(0)).single;
      expect(ch.table, 'solved_questions');
      expect(ch.neu, contains('"text":"Kök metni burada"'));
      final t = describeChange(ch);
      expect(t.title, 'Çözülen soru eklendi');
      expect(t.detail, 'Kök metni burada');
    });

    test('iki cihaz arasında eşitlenir (tekrar çözümler ayrı satır)', () async {
      final a = await _open('telefon');
      final b = await _open('pc');
      final ra = SolvedQuestionRepository(a, ids: _Ids());
      await ra.add(pdfDocumentId: 'd', pdfPage: 0, number: 1, result: AttemptResult.wrong, solvedAt: _t, topicKey: 'T', types: {'x'});
      await ra.add(pdfDocumentId: 'd', pdfPage: 0, number: 1, result: AttemptResult.correct, solvedAt: _t.add(const Duration(days: 1)));
      final res = await LedgerService(b).applyRemote(await LedgerService(a).pendingFor(0));
      expect(res.applied, 2);
      final rows = await SolvedQuestionRepository(b).list();
      expect(rows.map((r) => r.result), ['wrong', 'correct']);
      expect(rows.first.types, 'x');
      // Tam durum: yeni cihaz mevcut satırları alır.
      final c = await _open('pc');
      final page = await LedgerService(a).snapshotPage('');
      await LedgerService(c).applySnapshot(page.rows);
      expect(await SolvedQuestionRepository(c).list(), hasLength(2));
    });
  });

  group('göç', () {
    Future<void> migrate(int from) async {
      final dir = await Directory.systemTemp.createTemp('solved_goc');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.customSelect('SELECT 1').get();
      await d.customStatement('DROP TABLE solved_questions');
      await d.customStatement("INSERT INTO test_results (content_node_id, book_id, solved_at, correct) VALUES ('n', 'bk', 1, 5)");
      await d.customStatement('PRAGMA user_version = $from');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      final names = {for (final r in await d.customSelect("SELECT name FROM sqlite_master").get()) r.read<String>('name')};
      expect((await d.customSelect("SELECT correct FROM test_results WHERE content_node_id = 'n'").getSingle()).read<int>('correct'), 5);
      expect(names, containsAll(['solved_questions', 'ix_solved_pdf', 'ix_solved_zaman']));
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      final id = await SolvedQuestionRepository(d, ids: _Ids()).add(pdfDocumentId: 'd', pdfPage: 0, result: AttemptResult.correct, solvedAt: _t);
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'solved_questions' AND satir_id = '$id'").get(), hasLength(1));
    }

    for (final v in [14, 17, 19, 20, 22, 23, 24, 25]) {
      test('v$v -> v${AppDatabase.kSchemaVersion}', () => migrate(v));
    }

    test('sıfırdan kurulum: tek id anahtarı ve indeksler', () async {
      final d = await _open();
      final pk = [for (final r in await d.customSelect('PRAGMA table_info(solved_questions)').get()) if (r.read<int>('pk') > 0) r.read<String>('name')];
      expect(pk, ['id']);
      final idx = {for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = 'index'").get()) r.read<String>('name')};
      expect(idx, containsAll(['ix_solved_pdf', 'ix_solved_zaman']));
    });
  });

  group('telefon uyarlayıcısı', () {
    ContentNode leaf(String id, {String? meb}) => ContentNode(id: id, level: NodeLevel.subtopic, title: 'Test $id', mebNodeId: meb, questionCount: 10);
    final book = Book(
      id: 'b',
      title: 'K',
      examType: 'TYT',
      subject: 'Matematik',
      pageCount: 100,
      avgQuestionsPerPage: 1,
      createdAt: _t,
      roots: [
        ContentNode(id: 'u', level: NodeLevel.unit, title: 'Ünite', children: [
          ContentNode(id: 'k1', level: NodeLevel.topic, title: 'Yaş Problemleri', mebNodeId: 'tyt.mat.yas', children: [leaf('t1'), leaf('t2', meb: 'tyt.mat.ozel')]),
          ContentNode(id: 'k2', level: NodeLevel.topic, title: 'ÇARPANLAR', children: [leaf('t3')]),
          ContentNode(id: 'k3', level: NodeLevel.subtopic, title: 'Konusuz', children: [leaf('t4')]),
        ]),
      ],
    );
    TestResult r(String id, int day, {int? c, int? w, int? b}) => TestResult(nodeId: id, bookId: 'b', solvedAt: _t.add(Duration(days: day)), correct: c, wrong: w, blank: b);

    test('birikimli kayıt, tek W, konu anahtarı', () {
      final out = phoneAttempts([book], [r('t1', 0, c: 7, w: 2, b: 1), r('t2', 1, c: 10, w: 0, b: 0), r('t3', 2, c: 5, w: 0, b: 5), r('t4', 3, c: 1, w: 0)]);
      expect(out.map((e) => e.id), ['t1', 't2', 't3', 't4']);
      expect(out[0].result, AttemptResult.wrong);
      expect((out[0].correctN, out[0].wrongN, out[0].blankN), (7, 2, 1));
      expect(out[0].topicKey, 'meb:tyt.mat.yas');
      expect(out[1].result, AttemptResult.correct);
      expect(out[1].topicKey, 'meb:tyt.mat.ozel');
      expect(out[2].result, AttemptResult.blank);
      expect(out[2].topicKey, 'txt:Matematik:carpanlar');
      expect(out[3].topicKey, isNull);
      expect(out[0].at, _t);
    });

    test('toplamı 0 olan satır atlanır; müfredat verilirse bilinmeyen meb yok sayılır', () {
      expect(phoneAttempts([book], [r('t1', 0, c: 0, w: 0, b: 0)]), isEmpty);
      final out = phoneAttempts([book], [r('t1', 0, c: 3)], curriculum: const {});
      expect(out.single.topicKey, 'txt:Matematik:yas problemleri');
      const node = CurriculumNode(id: 'tyt.mat.yas', examType: 'TYT', subject: 'Matematik', title: 'Yaş', depth: 1, sortOrder: 0);
      expect(phoneAttempts([book], [r('t1', 0, c: 3)], curriculum: {'tyt.mat.yas': node}).single.topicKey, 'meb:tyt.mat.yas');
    });

    test('sayısı olmayan, kitapsız ya da düğümsüz satır atlanır', () {
      final out = phoneAttempts([book], [r('t1', 0), r('t1', 0, c: 1), TestResult(nodeId: 't1', bookId: 'yok', solvedAt: _t, correct: 1), r('zzz', 0, c: 1)]);
      expect(out, hasLength(1));
    });

    test('learning_progress ile konu düzeyinde çalışır', () {
      // t1 (W) sonra aynı MEB konulu t5..t7 doğru -> öğrenilmiş.
      final b2 = Book(id: 'b', title: 'K', examType: 'TYT', subject: 'M', pageCount: 1, avgQuestionsPerPage: 1, createdAt: _t, roots: [
        ContentNode(id: 'k', level: NodeLevel.topic, title: 'K', mebNodeId: 'm', children: [for (var i = 1; i <= 4; i++) leaf('t$i')]),
      ]);
      final recs = phoneAttempts([b2], [r('t1', 0, c: 5, w: 5), r('t2', 1, c: 10), r('t3', 2, c: 9, w: 1), r('t4', 3, c: 10)]);
      final p = computeWrongProgress(recs, similar: topicLevelSimilar).where((e) => e.wrong.id == 't1').single;
      // Sonraki 3 satırın sayıları toplanır: 29 doğru, 1 yanlış.
      expect((p.correct, p.wrongCount, p.total), (29, 1, 30));
      expect(p.status, LearnStatus.learned);
    });
  });
}
