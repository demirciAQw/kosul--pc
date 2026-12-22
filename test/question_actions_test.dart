import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/question_bank/presentation/widgets/question_actions.dart';

QuestionCard _card() => QuestionCard(
      id: 'a',
      status: QuestionStatus.wrong,
      origin: QuestionOrigin.independent,
      sourceName: 'kaynak',
      subject: 'TYT Matematik',
      difficulty: 5,
      createdAt: DateTime(2026),
    );

void main() {
  test('eylem listesi: Düzenle, Seç, Sil; PDF ve Çiz/Çöz yok', () {
    final l = questionActionEntries(_card(), selected: false);
    expect([for (final e in l) e.label], ['Düzenle', 'Seç', 'Sil']);
    expect(l.every((e) => e.enabled), isTrue);
  });

  test('seçiliyken etiket "Seçimden çıkar"', () {
    final l = questionActionEntries(_card(), selected: true);
    expect(l.firstWhere((e) => e.action == QuestionAction.select).label, 'Seçimden çıkar');
  });

  test('menü her eylem için bir öğe verir', () {
    final items = questionMenuItems(questionActionEntries(_card(), selected: false));
    expect(items, hasLength(3));
  });
}
