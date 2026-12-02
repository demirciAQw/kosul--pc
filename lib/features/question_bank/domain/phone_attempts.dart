import '../../../core/text/turkish_text.dart';
import '../../library/domain/library.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../library/domain/progress.dart';
import 'learning_progress.dart';

/// Telefon: `TestResult` satırlarını konu düzeyinde [AttemptRecord]'a çevirir (saf).
///
/// - Her test satırı BİR kayıttır ve birikimlidir: `correctN/wrongN/blankN` satırın sayıları.
///   Satırda yanlış ya da boş varsa sonuç `wrong`/`blank` (tek W); yoksa `correct`.
/// - Sayısı olmayan satır (elle "çözüldü") atlanır: kanıt yok.
/// - `at` = `solvedAt`. DİKKAT: telefonda zaman GÜNLÜK ayrıntıdadır (test tek günde
///   çözülür, saat anlamsızdır); aynı gün/aynı an çözülen testler [computeWrongProgress]
///   zaman süzgecinde "sonra" sayılmaz. Kimlik (`nodeId`) yalnız eşit zamanda sırayı belirler.
/// - Konu anahtarı `topicOfCard` ile aynı biçimde: en yakın atanın MEB konusu `meb:<id>`;
///   yoksa en yakın "konu" düzeyi atanın adı `txt:<ders>:<normalizeTr(ad)>`; ikisi de yoksa null.
/// - [curriculum] verilirse `topicOfCard` gibi: müfredatta olmayan `mebNodeId` yok sayılır (metin anahtarına düşer).
///   Verilmezse denetim yapılmaz.
/// - Kitabı/düğümü bulunamayan ve toplamı 0/0/0 olan satır atlanır.
List<AttemptRecord> phoneAttempts(Iterable<Book> books, Iterable<TestResult> results,
    {Map<String, CurriculumNode>? curriculum}) {
  final byId = {for (final b in books) b.id: b};
  final out = <AttemptRecord>[];
  for (final r in results) {
    if (!r.hasCounts) continue;
    final book = byId[r.bookId];
    if (book == null) continue;
    final path = pathTo(book, r.nodeId);
    if (path.isEmpty) continue;
    final c = r.correct ?? 0, w = r.wrong ?? 0, b = r.blank ?? 0;
    if (c + w + b == 0) continue;
    final result = w > 0
        ? AttemptResult.wrong
        : b > 0
            ? AttemptResult.blank
            : AttemptResult.correct;
    out.add(AttemptRecord(
      id: r.nodeId,
      at: r.solvedAt,
      result: result,
      topicKey: _topicKey(book, path, curriculum),
      correctN: c,
      wrongN: w,
      blankN: b,
    ));
  }
  return out;
}

String? _topicKey(Book book, List<ContentNode> path, Map<String, CurriculumNode>? curriculum) {
  for (final n in path.reversed) {
    if (n.mebNodeId != null && (curriculum == null || curriculum.containsKey(n.mebNodeId))) return 'meb:${n.mebNodeId}';
  }
  for (final n in path.reversed) {
    if (n.level == NodeLevel.topic && n.title.trim().isNotEmpty) {
      return 'txt:${book.subject}:${normalizeTr(n.title.trim())}';
    }
  }
  return null;
}
