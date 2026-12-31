import '../../../core/text/turkish_text.dart';
import 'question_card.dart';

/// Sorunun eki: ikinci, üçüncü fotoğraf, çözüm yazısı ya da not. [test] satırı ise sorunun test adıdır.
enum ExtraKind { soru, cozum, not, test }

class QuestionExtra {
  const QuestionExtra({required this.id, required this.cardId, required this.kind, required this.createdAt, this.path, this.body});

  final String id;
  final String cardId;
  final ExtraKind kind;
  final String? path;
  final String? body;
  final DateTime createdAt;
}

/// Sorunun hangi teste ait olduğu. Elle (ya da koçun) verdiği ad önceliklidir: kaynağı ayrı sorular
/// aynı adla birleşir. Ad yoksa kitaptaki testin adı kaynağıyla birlikte kullanılır. İkisi de yoksa null.
({String key, String title})? testOf(QuestionCard c, String? name) {
  final ad = name?.trim() ?? '';
  if (ad.isNotEmpty) return (key: 'ad:${normalizeTr(ad)}', title: ad);
  final label = c.testLabel?.trim() ?? '';
  if (label.isEmpty) return null;
  return (key: '${c.bookId ?? 'src:${normalizeTr(c.sourceName)}'}|${normalizeTr(label)}', title: '${c.sourceName} · $label');
}
