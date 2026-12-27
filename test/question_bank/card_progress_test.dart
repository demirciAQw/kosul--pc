import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/dashboard/domain/ai_report.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/library/data/test_progress_repository_impl.dart';
import 'package:kocum/features/library/domain/library.dart';
import 'package:kocum/features/library/domain/progress.dart';
import 'package:kocum/features/question_bank/data/question_card_repository_impl.dart';
import 'package:kocum/features/question_bank/data/solved_question_repository.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';
import 'package:kocum/features/question_bank/domain/progress_text.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/question_bank/question_bank_providers.dart';
import 'package:kocum/features/question_bank/presentation/screens/question_detail_screen.dart';
import 'package:kocum/features/question_bank/domain/pdf_box.dart';

final _t0 = DateTime(2026, 11, 1, 10);

QuestionCard _card(
  String id, {
  QuestionStatus status = QuestionStatus.wrong,
  bool pdf = false,
  String? topic = 'Türev',
  String? nodeId,
}) => QuestionCard(
  id: id,
  status: status,
  origin: QuestionOrigin.independent,
  sourceName: 'kaynak',
  subject: 'TYT Matematik',
  topicText: topic,
  contentNodeId: nodeId,
  difficulty: 5,
  createdAt: _t0,
  pdfDocumentId: pdf ? 'd1' : null,
  pdfPage: pdf ? 0 : null,
  pdfBox: pdf ? const PdfBox(10, 20, 300, 400) : null,
);

const _key = 'txt:TYT Matematik:turev';

WrongProgress _wp(int c, int x, int b) => WrongProgress(
  wrong: AttemptRecord(id: 'w', at: _t0, result: AttemptResult.wrong),
  correct: c,
  wrongCount: x,
  blankCount: b,
  status: statusFor(c, c + x + b),
);

void main() {
  test('satır metni', () {
    expect(
      similarProgressText(_wp(4, 1, 0), topicLevel: false),
      'Sonraki benzer sorular: 4/5 doğru · Öğrenilmiş',
    );
    expect(
      similarProgressText(_wp(1, 2, 0), topicLevel: false),
      'Sonraki benzer sorular: 1/3 doğru · Hâlâ sorunlu',
    );
    expect(
      similarProgressText(_wp(2, 1, 0), topicLevel: true),
      'Sonraki benzer sorular: 2/3 doğru · Gelişiyor (konu düzeyinde tahmin)',
    );
    expect(
      similarProgressText(_wp(1, 0, 0), topicLevel: false),
      'Henüz veri yok (3 benzer soru gerek)',
    );
    expect(
      similarProgressText(_wp(1, 0, 0), topicLevel: true),
      'Henüz veri yok (3 benzer soru gerek) (konu düzeyinde tahmin)',
    );
  });

  group('ayrıntı ekranı', () {
    late AppDatabase db;

    Future<void> pump(
      WidgetTester t,
      QuestionCard card,
      Future<void> Function() seed,
    ) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        db = AppDatabase(NativeDatabase.memory());
        await db.customSelect('SELECT 1').get();
        await DriftQuestionCardRepository(db).insert(card);
        await seed();
      });
      addTearDown(() => t.runAsync(db.close));
      await t.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: QuestionDetailScreen(cardId: card.id)),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> solved(
      SolvedQuestionRepository r,
      String res,
      int day, {
      String? qid,
    }) => r.add(
      pdfDocumentId: 'd1',
      pdfPage: 0,
      result: AttemptResult.values.byName(res),
      solvedAt: _t0.add(Duration(days: day)),
      topicKey: _key,
      questionId: qid,
    );

    testWidgets('tablet: soru düzeyi, 4/5 doğru · Öğrenilmiş', (t) async {
      await pump(t, _card('q1', pdf: true), () async {
        final r = SolvedQuestionRepository(db);
        await solved(r, 'wrong', 0, qid: 'q1');
        for (var i = 1; i <= 4; i++) {
          await solved(r, 'correct', i);
        }
        await solved(r, 'wrong', 5);
        // W'den ÖNCE olan doğru sayılmaz.
        await solved(r, 'wrong', -3);
      });
      expect(
        find.text('Sonraki benzer sorular: 4/5 doğru · Öğrenilmiş'),
        findsOneWidget,
      );
      await close(t);
    });

    testWidgets('tablet: 3\'ten az benzer: veri yok', (t) async {
      await pump(t, _card('q1', pdf: true), () async {
        final r = SolvedQuestionRepository(db);
        await solved(r, 'wrong', 0, qid: 'q1');
        await solved(r, 'correct', 1);
      });
      expect(find.text('Henüz veri yok (3 benzer soru gerek)'), findsOneWidget);
      await close(t);
    });

    testWidgets('doğru kartta satır yok', (t) async {
      await pump(
        t,
        _card('q1', status: QuestionStatus.correct, pdf: true),
        () async {
          await solved(SolvedQuestionRepository(db), 'correct', 0, qid: 'q1');
        },
      );
      expect(find.byKey(const Key('similar-progress')), findsNothing);
      await close(t);
    });

    testWidgets(
      'telefon: PDF\'siz kart, test sonuçlarından konu düzeyi tahmin',
      (t) async {
        await pump(t, _card('q1'), () async {
          await DriftLibraryRepository(db).save(
            Book(
              id: 'b',
              title: 'B',
              examType: 'TYT',
              subject: 'TYT Matematik',
              pageCount: 100,
              avgQuestionsPerPage: 1,
              createdAt: DateTime(2026),
              roots: [
                for (var i = 1; i <= 3; i++)
                  ContentNode(
                    id: 't$i',
                    level: NodeLevel.topic,
                    title: 'Türev',
                    questionCount: 5,
                  ),
              ],
            ),
          );
          final repo = DriftTestProgressRepository(db);
          for (var i = 1; i <= 3; i++) {
            await repo.save(
              TestResult(
                nodeId: 't$i',
                bookId: 'b',
                solvedAt: _t0.add(Duration(days: i)),
                correct: i == 3 ? 3 : 4,
                wrong: i == 3 ? 2 : 0,
                blank: 0,
              ),
            );
          }
        });
        // t1 ve t2: 4 doğru; t3: karışık (yanlış içerir; W'ye göre tek kayıt) -> 3 kayıt, 4+4+3 doğru.
        expect(find.byKey(const Key('similar-progress')), findsOneWidget);
        expect(find.textContaining('(konu düzeyinde tahmin)'), findsOneWidget);
        expect(
          find.textContaining('Sonraki benzer sorular: 11/'),
          findsOneWidget,
        );
        await close(t);
      },
    );

    testWidgets('telefon: veri yoksa veri yok ibaresi', (t) async {
      await pump(t, _card('q1'), () async {});
      expect(
        find.text(
          'Henüz veri yok (3 benzer soru gerek) (konu düzeyinde tahmin)',
        ),
        findsOneWidget,
      );
      await close(t);
    });
  });

  group('sağlayıcı (dar sorgu, Isolate, canlı güncelleme)', () {
    late AppDatabase db;
    late ProviderContainer c;

    Future<void> open({int? threshold}) async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        if (threshold != null) progressIsolateThresholdProvider.overrideWithValue(threshold),
      ]);
    }

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    /// Sağlayıcıyı dinler; [until] sağlanana dek (en çok ~5 sn) bekler.
    Future<CardProgress?> read(String id, {bool Function(CardProgress?)? until}) async {
      final sub = c.listen(cardProgressProvider(id), (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 100; i++) {
        await Future.delayed(const Duration(milliseconds: 50));
        final v = sub.read();
        if (v.hasValue && (until == null || until(v.value))) return v.value;
      }
      throw StateError('sağlayıcı yanıt vermedi');
    }

    Future<void> seedBook(List<TestResult> results) async {
      await DriftLibraryRepository(db).save(Book(
        id: 'b',
        title: 'B',
        examType: 'TYT',
        subject: 'TYT Matematik',
        pageCount: 100,
        avgQuestionsPerPage: 1,
        createdAt: DateTime(2026),
        roots: [
          for (var i = 1; i <= 4; i++)
            ContentNode(id: 't$i', level: NodeLevel.topic, title: 'Türev', questionCount: 5),
        ],
      ));
      final repo = DriftTestProgressRepository(db);
      for (final r in results) {
        await repo.save(r);
      }
    }

    TestResult tr(int i, int day, int correct, {int wrong = 0}) =>
        TestResult(nodeId: 't$i', bookId: 'b', solvedAt: _t0.add(Duration(days: day)), correct: correct, wrong: wrong, blank: 0);

    Future<String> addRow(String res, int day, {String? qid, String? key = _key, String? text}) =>
        SolvedQuestionRepository(db).add(
          pdfDocumentId: 'd1',
          pdfPage: 0,
          result: AttemptResult.values.byName(res),
          solvedAt: _t0.add(Duration(days: day)),
          topicKey: key,
          text: text,
          questionId: qid,
        );

    test('telefon: kartın kendi testi sonraki benzer sayılmaz', () async {
      await open();
      await DriftQuestionCardRepository(db).insert(_card('q1', nodeId: 't1'));
      // Kart önce (_t0), kendi testinin sonucu sonra (gün 1) -> sayılmaz; yalnız t2 sayılır.
      await seedBook([tr(1, 1, 5), tr(2, 2, 2)]);
      final p = await read('q1', until: (v) => v != null && v.progress.total == 2);
      expect(p!.topicLevel, isTrue);
      expect(p.progress.total, 2);
      expect(p.progress.correct, 2);
    });

    test('toplu hesap, tek kart sağlayıcısıyla aynı (tablet + telefon + konusuz + doğru kart)', () async {
      await open();
      final cards = DriftQuestionCardRepository(db);
      await cards.insert(_card('p1', nodeId: 't1')); // telefon
      await cards.insert(_card('p2', topic: null)); // konusuz telefon
      await cards.insert(_card('ok', status: QuestionStatus.correct));
      await cards.insert(_card('tb', pdf: true)); // tablet
      await seedBook([tr(1, 1, 5), tr(2, 2, 2, wrong: 1), tr(3, 3, 4)]);
      await addRow('wrong', 0, qid: 'tb');
      for (var i = 1; i <= 3; i++) {
        await addRow('correct', i);
      }
      final sub = c.listen(allCardProgressProvider, (_, _) {});
      addTearDown(sub.close);
      Map<String, CardProgress>? all;
      for (var i = 0; i < 100 && all == null; i++) {
        await Future.delayed(const Duration(milliseconds: 50));
        all = sub.read().value;
      }
      expect(all!.keys.toSet(), {'p1', 'tb'});
      for (final id in ['p1', 'tb']) {
        final one = await read(id, until: (v) => v != null);
        expect(all[id]!.topicLevel, one!.topicLevel);
        expect([all[id]!.progress.correct, all[id]!.progress.wrongCount, all[id]!.progress.blankCount],
            [one.progress.correct, one.progress.wrongCount, one.progress.blankCount]);
        expect(all[id]!.progress.status, one.progress.status);
      }
    });

    Future<Map<String, CardProgress>> readAll(FutureProvider<Map<String, CardProgress>> p) async {
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 100; i++) {
        await Future.delayed(const Duration(milliseconds: 50));
        final v = sub.read();
        if (v.hasValue) return v.value!;
        if (v.hasError) throw v.error!;
      }
      throw StateError('sağlayıcı yanıt vermedi');
    }

    test('toplu hesap Isolate yolunda da aynı (eşik 0; tablet + telefon)', () async {
      await open(threshold: 0);
      final cards = DriftQuestionCardRepository(db);
      await cards.insert(_card('p1', nodeId: 't1'));
      await cards.insert(_card('tb', pdf: true));
      await seedBook([tr(1, 1, 5), tr(2, 2, 2, wrong: 1), tr(3, 3, 4)]);
      await addRow('wrong', 0, qid: 'tb');
      for (var i = 1; i <= 3; i++) {
        await addRow('correct', i);
      }
      final all = await readAll(allCardProgressProvider);
      expect(all.keys.toSet(), {'p1', 'tb'});
      expect(all['tb']!.progress.status, LearnStatus.learned);
      expect(all['p1']!.topicLevel, isTrue);
    });

    test('gizli kartın tablet satırı görünür kartın sonucunu ve rapor metnini değiştirmez', () async {
      await open();
      final cards = DriftQuestionCardRepository(db);
      await cards.insert(_card('v', pdf: true));
      await cards.insert(_card('h', pdf: true, topic: 'GIZLI-KONU-XYZ'));
      await KocGizliDeposu(db).ekle('question_cards', 'h');
      await addRow('wrong', 0, qid: 'v');
      await addRow('wrong', 1, qid: 'h'); // gizli kartın satırı: aynı konu anahtarı, "sonraki benzer" gibi görünür
      for (var i = 2; i <= 4; i++) {
        await addRow('correct', i);
      }
      final local = await readAll(allCardProgressProvider);
      expect(local['v']!.progress.wrongCount, 1); // yerel ekran gizliyi de sayar
      expect(local['v']!.progress.status, LearnStatus.improving);

      final report = await readAll(reportCardProgressProvider);
      expect(report.containsKey('h'), isFalse);
      final v = report['v']!.progress;
      expect([v.correct, v.wrongCount, v.blankCount], [3, 0, 0]);
      expect(v.status, LearnStatus.learned);

      final md = buildAiReport(
        cards: [_card('v', pdf: true), _card('h', pdf: true, topic: 'GIZLI-KONU-XYZ')],
        curriculum: const {},
        exams: const [],
        books: const [],
        now: _t0,
        learning: report,
        hiddenQuestionIds: const {'h'},
      ).markdown;
      expect(md.toLowerCase(), isNot(contains('gizli-konu-xyz')));
      expect(md, contains('| Türev | 1 | 1 | 0 | 0 | 0 | 3/3 |'));
    });

    test('rapor sağlayıcısı gizli liste yüklenmeden kurulmaz (akış gelene dek bekler)', () async {
      await open();
      await DriftQuestionCardRepository(db).insert(_card('v', pdf: true));
      await addRow('wrong', 0, qid: 'v');
      final all = await readAll(reportCardProgressProvider);
      expect(all.keys, contains('v'));
    });

    test('telefon: konusuz kartta satır yok (gizli)', () async {
      await open();
      await DriftQuestionCardRepository(db).insert(_card('q1', topic: null));
      await seedBook([tr(1, 1, 5)]);
      expect(await read('q1'), isNull);
    });

    test('tablet: satır correct ama kart hatalı -> satır görünür, W kartın durumuyla', () async {
      await open();
      await DriftQuestionCardRepository(db).insert(_card('q1', pdf: true)); // kart wrong
      await addRow('correct', 0, qid: 'q1');
      for (var i = 1; i <= 3; i++) {
        await addRow('correct', i);
      }
      final p = await read('q1', until: (v) => v != null && v.progress.total == 3);
      expect(p!.progress.wrong.result, AttemptResult.wrong);
      expect(p.progress.correct, 3);
      expect(p.progress.status, LearnStatus.learned);
    });

    test('Isolate yolu (eşik düşük) aynı sonucu verir', () async {
      await open(threshold: 0);
      await DriftQuestionCardRepository(db).insert(_card('q1', pdf: true));
      await addRow('wrong', 0, qid: 'q1');
      for (var i = 1; i <= 4; i++) {
        await addRow('correct', i);
      }
      await addRow('wrong', 5);
      final p = await read('q1', until: (v) => v != null && v.progress.total == 5);
      expect([p!.progress.correct, p.progress.total, p.progress.status], [4, 5, LearnStatus.learned]);
    });

    test('canlı: yeni satır eklenince yeniden hesaplanır', () async {
      await open();
      await DriftQuestionCardRepository(db).insert(_card('q1', pdf: true));
      await addRow('wrong', 0, qid: 'q1');
      final first = await read('q1');
      expect(first!.progress.total, 0);
      for (var i = 1; i <= 3; i++) {
        await addRow('correct', i);
      }
      final p = await read('q1', until: (v) => v != null && v.progress.total == 3);
      expect(p!.progress.status, LearnStatus.learned);
    });

    test('dar sorgu + kart için hesap, tam tablo hesabıyla AYNI (rastgele veri)', () async {
      await open();
      final rnd = Random(7);
      const words = ['hangisine', 'değinilmemiştir', 'aşağıdakilerden', 'türev', 'limit', 'fonksiyon', 'grafik', 'eğim', 'noktada', 'verilen'];
      final repo = SolvedQuestionRepository(db);
      for (var i = 0; i < 80; i++) {
        final nWords = rnd.nextInt(8);
        final text = nWords == 0 ? null : [for (var k = 0; k < nWords; k++) words[rnd.nextInt(words.length)]].join(' ');
        await repo.add(
          pdfDocumentId: 'd1',
          pdfPage: 0,
          result: AttemptResult.values[rnd.nextInt(3)],
          solvedAt: _t0.add(Duration(days: rnd.nextInt(12))), // eşit zamanlar da olur
          topicKey: rnd.nextInt(4) == 0 ? null : 'k${rnd.nextInt(3)}',
          types: rnd.nextBool() ? {'t${rnd.nextInt(2)}'} : const {},
          text: text,
        );
      }
      final all = await repo.list();
      final full = {for (final p in computeWrongProgress(attemptRecordsOf(all))) p.wrong.id: p};
      var checked = 0;
      for (final mine in all) {
        final later = await repo.watchCandidatesAfter(mine).first;
        final w = attemptRecordsOf([mine]).single;
        final narrow = computeWrongProgress([w, ...attemptRecordsOf(later)]).where((p) => p.wrong.id == mine.id).firstOrNull;
        final expected = full[mine.id];
        expect(narrow?.correct, expected?.correct, reason: mine.id);
        expect(narrow?.wrongCount, expected?.wrongCount, reason: mine.id);
        expect(narrow?.blankCount, expected?.blankCount, reason: mine.id);
        expect(narrow?.status, expected?.status, reason: mine.id);
        if (expected != null) checked++;
      }
      expect(checked, greaterThan(20));
    });
  });
}
