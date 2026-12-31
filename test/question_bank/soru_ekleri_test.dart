import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/question_bank/data/question_card_repository_impl.dart';
import 'package:kocum/features/question_bank/data/question_extra_repository.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/question_bank/domain/question_extra.dart';
import 'package:kocum/features/question_bank/domain/question_grouping.dart';

QuestionCard kart(String id, {String source = 'Föy', String? label, int? no}) => QuestionCard(
      id: id,
      status: QuestionStatus.wrong,
      origin: QuestionOrigin.independent,
      sourceName: source,
      subject: 'TYT Matematik',
      difficulty: 5,
      createdAt: DateTime(2026, 12, 31),
      testLabel: label,
      questionNo: no,
    );

void main() {
  test('ayrı kaynaktan sorular aynı test adıyla birleşir, numara sırasında durur', () {
    final groups = groupQuestions(
      [kart('a', source: 'Telegram', no: 7), kart('b', source: 'Föy', no: 2), kart('c'), kart('d', source: 'Kitap', label: 'Test 3')],
      GroupBy.test,
      curriculum: const {},
      bookTitles: const {},
      testNames: const {'a': 'Deneme 4', 'b': 'deneme 4'},
    );
    expect(groups.map((g) => g.title).last, noTestTitle);
    expect(groups.map((g) => g.cards.map((c) => c.id).join()), containsAll(['ba', 'd', 'c']));
  });

  test('ek çözüm ve not birikir; kart silinince ekleri de silinir', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final cards = DriftQuestionCardRepository(db);
    final repo = QuestionExtraRepository(db);
    await cards.insert(kart('a'));

    await repo.addSolutionText('a', 'birinci yol');
    await repo.addSolutionText('a', 'ikinci yol');
    await repo.addSolutionText('a', 'ikinci yol');
    await repo.addNote('a', 'işarete dikkat');
    await repo.setTestName(['a'], 'Deneme 4');
    await repo.setTestName(['a'], 'Deneme 5');

    expect((await cards.findById('a'))!.solutionText, 'birinci yol');
    final extras = await repo.list('a');
    expect(extras.where((e) => e.kind == ExtraKind.cozum).map((e) => e.body), ['ikinci yol']);
    expect(extras.where((e) => e.kind == ExtraKind.not).map((e) => e.body), ['işarete dikkat']);
    expect(await repo.testNames(), {'a': 'Deneme 5'});

    await repo.setTestName(['a'], '  ');
    expect(await repo.testNames(), isEmpty);

    await cards.delete('a');
    expect(await repo.list('a'), isEmpty);
  });
}
