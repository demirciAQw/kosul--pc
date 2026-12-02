import 'learning_progress.dart';

/// Soru ayrıntısındaki "Sonraki benzer sorular" satırı (saf).
/// [topicLevel]: telefon, konu düzeyinde tahmin.
String similarProgressText(WrongProgress p, {required bool topicLevel}) {
  final tail = topicLevel ? ' (konu düzeyinde tahmin)' : '';
  if (p.status == LearnStatus.noData) {
    return 'Henüz veri yok ($kMinSimilarForVerdict benzer soru gerek)$tail';
  }
  return 'Sonraki benzer sorular: ${p.correct}/${p.total} doğru · ${p.status.label}$tail';
}
