import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/learning_progress.dart';

/// Kısa soru metninin en uzun hâli (karakter); fazlası kesilir.
const int kSolvedTextMax = 1000;

/// Tablet: çözülen her sorunun (doğrular dahil) hafif kaydı (`solved_questions`, v26).
/// Aynı soru tekrar çözülünce YENİ satır eklenir (her deneme ayrı öğrenme kanıtı).
/// Silme yalnız [delete] ile ve açıkça yapılır; PDF belgesi silinince kayıtlar gitmez.
/// Yalnız drift + saf Dart; yazılar tetikleyiciyle deftere düşer (eşitlenir).
class SolvedQuestionRepository {
  SolvedQuestionRepository(this._db, {IdGenerator ids = const UuidV7Generator()}) : _ids = ids;

  final AppDatabase _db;
  final IdGenerator _ids;

  /// Çözülen soruyu ekler, kimliğini döner. [pdfPage] 0 tabanlı sayfa (PDF katmanlarıyla aynı).
  /// [types] virgül içermeyen anahtarlar olmalı ([ArgumentError]); boşlar atılır.
  Future<String> add({
    required String pdfDocumentId,
    required int pdfPage,
    required AttemptResult result,
    required DateTime solvedAt,
    int? number,
    int? seconds,
    String? topicKey,
    Set<String> types = const {},
    String? text,
    String? questionId,
  }) async {
    if (pdfDocumentId.isEmpty) throw ArgumentError('pdfDocumentId boş');
    if (pdfPage < 0) throw ArgumentError('pdfPage < 0');
    if (seconds != null && seconds < 0) throw ArgumentError('seconds < 0');
    final clean = <String>{for (final t in types) if (t.trim().isNotEmpty) t.trim()}.toList()..sort();
    if (clean.any((t) => t.contains(','))) throw ArgumentError('tür anahtarında virgül olamaz');
    final trimmed = text?.trim();
    final id = _ids.next();
    await _db.into(_db.solvedQuestions).insert(SolvedQuestionsCompanion.insert(
          id: id,
          pdfDocumentId: pdfDocumentId,
          pdfPage: pdfPage,
          number: Value(number),
          result: result.name,
          seconds: Value(seconds),
          topicKey: Value(topicKey),
          types: Value(clean.join(',')),
          questionText: Value(trimmed == null || trimmed.isEmpty
              ? null
              : _cut(trimmed)),
          solvedAt: solvedAt,
          questionId: Value(questionId),
        ));
    return id;
  }

  /// [since] ve sonrası (dahil), zamana göre artan; [limit] verilirse en eski [limit] satır.
  Future<List<SolvedQuestionRow>> list({DateTime? since, int? limit}) {
    final q = _db.select(_db.solvedQuestions)
      ..orderBy([(t) => OrderingTerm.asc(t.solvedAt), (t) => OrderingTerm.asc(t.id)]);
    if (since != null) q.where((t) => t.solvedAt.isBiggerOrEqualValue(since));
    if (limit != null) q.limit(limit);
    return q.get();
  }

  /// Tüm kayıtlar, zamana (sonra kimliğe) göre artan; her ekleme/silmede yeniden yayar.
  Stream<List<SolvedQuestionRow>> watchAll() => (_db.select(_db.solvedQuestions)
        ..orderBy([(t) => OrderingTerm.asc(t.solvedAt), (t) => OrderingTerm.asc(t.id)]))
      .watch();

  /// Bir PDF belgesinin kayıtları (isteğe bağlı tek sayfa), zamana göre artan.
  Future<List<SolvedQuestionRow>> listForDocument(String pdfDocumentId, {int? page, DateTime? since}) {
    final q = _db.select(_db.solvedQuestions)
      ..where((t) => t.pdfDocumentId.equals(pdfDocumentId))
      ..orderBy([(t) => OrderingTerm.asc(t.solvedAt), (t) => OrderingTerm.asc(t.id)]);
    if (page != null) q.where((t) => t.pdfPage.equals(page));
    if (since != null) q.where((t) => t.solvedAt.isBiggerOrEqualValue(since));
    return q.get();
  }

  /// Bir kartın satırları (`questionId`), zamana göre artan; değişince yeniden yayar.
  Stream<List<SolvedQuestionRow>> watchByQuestionId(String questionId) => (_db.select(_db.solvedQuestions)
        ..where((t) => t.questionId.equals(questionId))
        ..orderBy([(t) => OrderingTerm.asc(t.solvedAt), (t) => OrderingTerm.asc(t.id)]))
      .watch();

  /// [mine]'dan KESİN sonra çözülen ve `tabletSimilar` adayı olabilecek satırlar (zamana göre artan).
  /// Aday = aynı `topicKey` (boş değilse) YA DA metni olan satır (metin yolu); gerçek benzerliği
  /// hesap ([computeWrongProgress]) karar verir, bu yalnız tüm tabloyu taramayı önleyen SUPERSET'tir:
  /// sonuç tam tablodan hesapla aynıdır (testle sınanır).
  Stream<List<SolvedQuestionRow>> watchCandidatesAfter(SolvedQuestionRow mine) {
    final k = mine.topicKey;
    final hasText = (mine.questionText ?? '').trim().isNotEmpty;
    if (k == null && !hasText) return Stream.value(const <SolvedQuestionRow>[]);
    return (_db.select(_db.solvedQuestions)
          ..where((t) {
            final cand = <Expression<bool>>[
              if (k != null) t.topicKey.equals(k),
              if (hasText) t.questionText.isNotNull(),
            ];
            return t.solvedAt.isBiggerThanValue(mine.solvedAt) & cand.reduce((a, b) => a | b);
          })
          ..orderBy([(t) => OrderingTerm.asc(t.solvedAt), (t) => OrderingTerm.asc(t.id)]))
        .watch();
  }

  Future<SolvedQuestionRow?> byId(String id) =>
      (_db.select(_db.solvedQuestions)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// DİKKAT: arayüze bağlanırsa kullanıcı onayı şart (öğrenme kanıtı sessizce silinmez).
  Future<void> delete(String id) => (_db.delete(_db.solvedQuestions)..where((t) => t.id.equals(id))).go();

  /// Tüm (ya da [since] sonrası) kayıtlar `learning_progress.dart` girdisi olarak.
  Future<List<AttemptRecord>> toAttemptRecords({DateTime? since}) async => attemptRecordsOf(await list(since: since));
}

/// Satırları [AttemptRecord]'a çevirir (saf). Bilinmeyen sonuç değeri atlanır (eski/bozuk satır).
/// [withText] false ise metin boş geçer (metne ihtiyaç duymayan hesaplar için).
List<AttemptRecord> attemptRecordsOf(Iterable<SolvedQuestionRow> rows, {bool withText = true}) {
  final out = <AttemptRecord>[];
  for (final r in rows) {
    final res = AttemptResult.values.where((v) => v.name == r.result).firstOrNull;
    if (res == null) continue;
    out.add(AttemptRecord(
      id: r.id,
      at: r.solvedAt,
      result: res,
      topicKey: r.topicKey,
      types: {for (final t in r.types.split(',')) if (t.isNotEmpty) t},
      text: withText ? (r.questionText ?? '') : '',
    ));
  }
  return out;
}

/// En çok [kSolvedTextMax] karakter; vekil çiftini (emoji) ortadan bölmez.
String _cut(String s) {
  if (s.length <= kSolvedTextMax) return s;
  var end = kSolvedTextMax;
  final last = s.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return s.substring(0, end);
}
