import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/dashboard/dashboard_providers.dart';
import 'package:kocum/features/dashboard/domain/ai_report.dart';
import 'package:kocum/features/ocr/domain/ocr.dart';
import 'package:kocum/features/koc/domain/koc_gizli.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';

QuestionCard _c(String id, String konu, {String? photo}) => QuestionCard(
      id: id,
      status: QuestionStatus.wrong,
      origin: QuestionOrigin.book,
      sourceName: 'Kitap',
      subject: 'AYT Matematik',
      difficulty: 5,
      createdAt: DateTime(2026, 11, 20),
      note: konu,
      questionImage: photo,
    );

void main() {
  test('Claude raporu: gizli soru ne metinde ne fotoğraf paketinde yer alır', () {
    final cards = [_c('g1', 'GIZLI-KONU-XYZ', photo: 'questions/2026/11/gizli.jpg'), _c('a1', 'Görünür konu', photo: 'questions/2026/11/acik.jpg')];
    final gizli = kocGizliSoruKimlikleri(const GizliKume({'question_cards:g1', 'anlik_notes:n1'}));
    expect(gizli, {'g1'});
    final r = buildAiReport(
      cards: cards,
      curriculum: const {},
      exams: const [],
      books: const [],
      now: DateTime(2026, 11, 23),
      options: const AiReportOptions(photos: true),
      hiddenQuestionIds: gizli,
    );
    expect(r.markdown.toLowerCase(), isNot(contains('gizli-konu-xyz')));
    expect(r.markdown.toLowerCase(), contains('görünür konu'));
    expect(r.questionCount, 1);
    expect(r.photos, hasLength(1)); // yalnız görünür sorunun fotoğrafı
    // Gizli yokken ikisi de var.
    final tum = buildAiReport(cards: cards, curriculum: const {}, exams: const [], books: const [], now: DateTime(2026, 11, 23));
    expect(tum.markdown.toLowerCase(), contains('gizli-konu-xyz'));
    expect(kocGizliSoruKimlikleri(null), isEmpty);
  });

  test('soru kökü analizi: gizli kartın kökü (örnek) rapora girmez', () {
    OcrRecord rec(String id, String kok) => OcrRecord(
          id: OcrJob.questionId(id),
          ownerType: 'question',
          ownerId: id,
          imagePath: 'img-$id',
          status: 'done',
          processedAt: DateTime(2026, 11, 20),
          structure: {
            'questions': [
              {'prompt': kok, 'statements': const []},
            ],
            'primary': 0,
          },
        );
    final c1 = _c('g1', 'x', photo: 'img-g1');
    final c2 = _c('a1', 'y', photo: 'img-a1');
    final records = {OcrJob.questionId('g1'): rec('g1', 'GIZLI-KOK nedir?'), OcrJob.questionId('a1'): rec('a1', 'Acik kok nedir?')};
    final tum = analyzeStemsOf([c1, c2], records);
    expect(tum.mistakes, 2);
    final stems = analyzeStemsOf([c1, c2], records, hidden: const {'g1'});
    expect(stems.mistakes, 1);
    final r = buildAiReport(
        cards: [c1, c2], curriculum: const {}, exams: const [], books: const [], now: DateTime(2026, 11, 23), stems: stems, hiddenQuestionIds: const {'g1'});
    expect(r.markdown, isNot(contains('GIZLI-KOK')));
  });
}
