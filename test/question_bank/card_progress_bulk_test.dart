import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/question_bank/question_bank_providers.dart' show learnStatusOrEmpty;
import 'package:kocum/features/dashboard/domain/ai_report.dart';
import 'package:kocum/features/question_bank/domain/card_progress_bulk.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';
import 'package:kocum/features/question_bank/domain/question_bank.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/question_bank/domain/recurrence.dart';
import 'package:kocum/features/question_bank/domain/srs.dart';

final _t0 = DateTime(2026, 10, 1);

AttemptRecord _a(String id, int day, AttemptResult r, {String topic = 'meb:1'}) =>
    AttemptRecord(id: id, at: _t0.add(Duration(days: day)), result: r, topicKey: topic, types: const {'a'});

QuestionCard _card(String id, {String topic = 'TÜREV', QuestionStatus status = QuestionStatus.wrong}) => QuestionCard(
      id: id,
      status: status,
      origin: QuestionOrigin.book,
      sourceName: 'K',
      subject: 'AYT Matematik',
      difficulty: 5,
      createdAt: DateTime(2026, 10, 20),
      topicText: topic,
    );

DueReview _due(QuestionCard c) => DueReview(c, ReviewState.initial(DateTime(2026, 10, 20)));

void main() {
  group('prioritizeDue + öğrenme durumu', () {
    final cs = [for (final id in ['a', 'b', 'c', 'd', 'e']) _card(id)];
    final rec = recurrenceOf(cs, const {});
    List<String> order(Map<String, LearnStatus> st) =>
        prioritizeDue([for (final c in cs) _due(c)], rec, status: st).map((d) => d.card.id).toList();

    test('durum yoksa eski sıra', () => expect(order(const {}), ['a', 'b', 'c', 'd', 'e']));

    test('hâlâ sorunlu öne, öğrenilmiş geriye; silinmez', () {
      final o = order({'c': LearnStatus.struggling, 'a': LearnStatus.learned, 'd': LearnStatus.struggling});
      expect(o, ['c', 'd', 'b', 'e', 'a']);
      expect(o, hasLength(5));
    });

    test('noData/gelişiyor sırayı etkilemez', () {
      expect(order({'b': LearnStatus.noData, 'd': LearnStatus.improving}), ['a', 'b', 'c', 'd', 'e']);
    });

    test('öğrenilmiş kart tekrarlayan hata olsa da geriye düşer', () {
      expect(rec['a']!.isRecurring, isTrue);
      expect(order({'a': LearnStatus.learned}).last, 'a');
    });
  });

  group('bulkCardProgress', () {
    test('tablet: tek kart sürümüyle (computeWrongProgress) aynı; kart sonradan yanlışa çevrilmiş satır W', () {
      final recs = [
        _a('w1', 0, AttemptResult.wrong),
        _a('c1', 1, AttemptResult.correct),
        _a('c2', 2, AttemptResult.correct),
        _a('c3', 3, AttemptResult.correct),
        _a('x', 4, AttemptResult.correct), // satır "doğru" ama kart yanlış
        _a('s1', 5, AttemptResult.wrong, topic: 'meb:2'),
      ];
      final m = bulkCardProgress(
        tabletRecords: recs,
        tabletWRows: {'k1': 'w1', 'k2': 'x', 'k3': 's1'},
        phoneRecords: const [],
        phoneCards: const [],
      );
      expect(m['k1']!.progress.status, LearnStatus.learned);
      expect(m['k1']!.topicLevel, isFalse);
      expect(m['k2']!.progress.total, 0);
      expect(m['k2']!.progress.status, LearnStatus.noData);
      expect(m['k3']!.progress.status, LearnStatus.noData);
    });

    test('telefon: kendi testi sayılmaz, 0/0/0 self başkasına benzer olmaz', () {
      AttemptRecord at(String id, int day, int c, int w) =>
          AttemptRecord(id: id, at: _t0.add(Duration(days: day)), result: w > 0 ? AttemptResult.wrong : AttemptResult.correct,
              topicKey: 'meb:1', correctN: c, wrongN: w, blankN: 0);
      AttemptRecord self(String id, int day) => AttemptRecord(
          id: phoneSelfId(id), at: _t0.add(Duration(days: day)), result: AttemptResult.wrong,
          topicKey: 'meb:1', correctN: 0, wrongN: 0, blankN: 0);
      final m = bulkCardProgress(
        tabletRecords: const [],
        tabletWRows: const {},
        phoneRecords: [at('t1', 1, 9, 1), at('t2', 2, 5, 0)],
        phoneCards: [
          PhoneCardInput(cardId: 'k1', self: self('k1', 0), excludeAttemptId: 't1'), // t1 hariç: 5/5
          PhoneCardInput(cardId: 'k2', self: self('k2', 0)),
        ],
      );
      expect(m['k1']!.progress.correct, 5);
      expect(m['k1']!.progress.total, 5);
      expect(m['k1']!.progress.status, LearnStatus.learned);
      expect(m['k1']!.topicLevel, isTrue);
      expect(m['k2']!.progress.correct, 14);
      expect(m['k2']!.progress.wrongCount, 1);
    });

    test('3000 kayıt, 400 W tek geçişte doğru (süre sınırı yok: CI kırılganlığı)', () {
      final recs = <AttemptRecord>[
        for (var i = 0; i < 3000; i++)
          AttemptRecord(
            id: 'r$i',
            at: _t0.add(Duration(minutes: i)),
            result: i % 8 == 0 ? AttemptResult.wrong : AttemptResult.correct,
            topicKey: 'meb:${i % 40}',
            types: const {'a'},
          ),
      ];
      final w = {for (var i = 0; i < 3000; i += 8) 'k$i': 'r$i'};
      final m = bulkCardProgress(tabletRecords: recs, tabletWRows: w, phoneRecords: const [], phoneCards: const []);
      expect(m, hasLength(w.length));
      expect(m.values.every((p) => !p.topicLevel), isTrue);
    });

    test('excludeQuestionIds: gizli kartın satırı başkasının sayısına girmez, kendisi çıkmaz', () {
      final recs = [
        _a('w1', 0, AttemptResult.wrong),
        _a('hw', 1, AttemptResult.wrong), // gizli kartın satırı
        _a('c1', 2, AttemptResult.correct),
        _a('c2', 3, AttemptResult.correct),
        _a('c3', 4, AttemptResult.correct),
      ];
      final m = bulkCardProgress(
        tabletRecords: recs,
        tabletWRows: {'k1': 'w1', 'hk': 'hw'},
        phoneRecords: const [],
        phoneCards: const [],
        excludeQuestionIds: {'hk'},
        tabletQuestionOf: {'hw': 'hk', 'w1': 'k1'},
      );
      expect(m.keys, ['k1']);
      expect(m['k1']!.progress.wrongCount, 0);
      expect(m['k1']!.progress.correct, 3);
    });
  });

  group('learnStatusOrEmpty (tekrar ekranı)', () {
    test('hata eski sıraya (boş) düşer', () async {
      expect(await learnStatusOrEmpty(Future.error(StateError('x')), const Duration(seconds: 1)), isEmpty);
    });

    test('zaman aşımı eski sıraya (boş) düşer', () async {
      final never = Completer<Map<String, CardProgress>>().future;
      expect(await learnStatusOrEmpty(never, const Duration(milliseconds: 20)), isEmpty);
    });

    test('zamanında gelirse durumlar döner', () async {
      final p = (
        progress: WrongProgress(
            wrong: _a('w', 0, AttemptResult.wrong), correct: 4, wrongCount: 0, blankCount: 0, status: LearnStatus.learned),
        topicLevel: false,
      );
      expect(await learnStatusOrEmpty(Future.value({'a': p}), const Duration(seconds: 1)), {'a': LearnStatus.learned});
    });
  });

  group('Claude raporu: öğrenme özeti', () {
    CardProgress cp(int c, int x) => (
          progress: WrongProgress(
            wrong: _a('w', 0, AttemptResult.wrong),
            correct: c,
            wrongCount: x,
            blankCount: 0,
            status: statusFor(c, c + x),
          ),
          topicLevel: false,
        );
    final now = DateTime(2026, 11, 1);

    test('konu başına sayılar ve durum; soru metni yok', () {
      final cards = [_card('a'), _card('b'), _card('c', topic: 'LİMİT')];
      final r = buildAiReport(
        cards: cards, curriculum: const {}, exams: const [], books: const [], now: now,
        learning: {'a': cp(4, 0), 'b': cp(0, 4), 'c': cp(1, 0)},
      );
      expect(r.markdown, contains('## Öğrenilmiş / hâlâ sorunlu'));
      expect(r.markdown, contains('| Türev | 2 | 1 | 1 | 0 | 0 | 4/8 | Gelişiyor |'));
      expect(r.markdown, contains('| Limit | 1 | 0 | 0 | 0 | 1 | 1/1 | Henüz veri yok |'));
    });

    test('konular Türkçe harf sırasıyla (Ç, D\'den önce)', () {
      final r = buildAiReport(
        cards: [_card('a', topic: 'DÖNÜŞÜM'), _card('b', topic: 'ÇARPAN')],
        curriculum: const {}, exams: const [], books: const [], now: now,
        learning: {'a': cp(4, 0), 'b': cp(4, 0)},
      );
      final sec = r.markdown.substring(r.markdown.indexOf('## Öğrenilmiş / hâlâ sorunlu'));
      expect(sec.indexOf('| Çarpan |'), isNonNegative);
      expect(sec.indexOf('| Çarpan |'), lessThan(sec.indexOf('| Dönüşüm |')));
    });

    test('hesap başarısızsa rapora "hesaplanamadı" satırı', () {
      final r = buildAiReport(
        cards: [_card('a')], curriculum: const {}, exams: const [], books: const [], now: now, learningFailed: true,
      );
      expect(r.markdown, contains('Öğrenme özeti hesaplanamadı.'));
    });

    test('learning null ise bölüm yok', () {
      final r = buildAiReport(cards: [_card('a')], curriculum: const {}, exams: const [], books: const [], now: now);
      expect(r.markdown, isNot(contains('Öğrenilmiş / hâlâ sorunlu')));
    });

    test('gizli kart özete sızmaz (konu adı da sayılar da)', () {
      final cards = [_card('g', topic: 'GIZLI-KONU-XYZ'), _card('a')];
      final r = buildAiReport(
        cards: cards, curriculum: const {}, exams: const [], books: const [], now: now,
        learning: {'g': cp(0, 5), 'a': cp(4, 0)},
        hiddenQuestionIds: const {'g'},
      );
      expect(r.markdown.toLowerCase(), isNot(contains('gizli-konu-xyz')));
      expect(r.markdown, contains('| Türev | 1 | 1 | 0 |'));
    });

    test('yalnız gizli kart varsa bölüm hiç yazılmaz', () {
      final r = buildAiReport(
        cards: [_card('g')], curriculum: const {}, exams: const [], books: const [], now: now,
        learning: {'g': cp(0, 5)}, hiddenQuestionIds: const {'g'},
      );
      expect(r.markdown, isNot(contains('Öğrenilmiş / hâlâ sorunlu')));
    });
  });
}
