import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/media_storage.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/question_extra.dart';

/// Sorunun ekleri. İlk fotoğraf ve ilk çözüm kartın kendi alanındadır; sonrakiler buraya yazılır.
/// Ek silinince dosyası silinmez (değişiklik geri alınabilsin).
class QuestionExtraRepository {
  QuestionExtraRepository(this._db, {MediaStorage? media, IdGenerator ids = const UuidV7Generator(), DateTime Function()? clock})
      : _media = media,
        _ids = ids,
        _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final MediaStorage? _media;
  final IdGenerator _ids;
  final DateTime Function() _clock;

  static QuestionExtra _entity(QuestionExtraRow r) => QuestionExtra(
        id: r.id,
        cardId: r.cardId,
        kind: ExtraKind.values.where((k) => k.name == r.kind).firstOrNull ?? ExtraKind.not,
        path: r.path,
        body: r.body,
        createdAt: r.createdAt,
      );

  SimpleSelectStatement<$QuestionExtrasTable, QuestionExtraRow> _of(String cardId) => _db.select(_db.questionExtras)
    ..where((e) => e.cardId.equals(cardId) & e.kind.equals(ExtraKind.test.name).not())
    ..orderBy([(e) => OrderingTerm.asc(e.createdAt), (e) => OrderingTerm.asc(e.id)]);

  Stream<List<QuestionExtra>> watch(String cardId) => _of(cardId).watch().map((l) => l.map(_entity).toList());

  Future<List<QuestionExtra>> list(String cardId) async => (await _of(cardId).get()).map(_entity).toList();

  SimpleSelectStatement<$QuestionExtrasTable, QuestionExtraRow> get _tests =>
      _db.select(_db.questionExtras)..where((e) => e.kind.equals(ExtraKind.test.name));

  static Map<String, String> _names(List<QuestionExtraRow> l) => {for (final r in l) if (r.body != null) r.cardId: r.body!};

  Stream<Map<String, String>> watchTestNames() => _tests.watch().map(_names);

  Future<Map<String, String>> testNames() async => _names(await _tests.get());

  /// Soruları aynı teste koyar; boş ad testten çıkarır.
  Future<void> setTestName(Iterable<String> cardIds, String? name) => _db.transaction(() async {
        final ad = name?.trim() ?? '';
        for (final card in cardIds) {
          final id = '$card:test';
          if (ad.isEmpty) {
            await (_db.delete(_db.questionExtras)..where((e) => e.id.equals(id))).go();
          } else {
            await _db.into(_db.questionExtras).insertOnConflictUpdate(
                  QuestionExtrasCompanion.insert(id: id, cardId: card, kind: ExtraKind.test.name, body: Value(ad), createdAt: _clock()),
                );
          }
        }
      });

  Future<void> addNote(String cardId, String text) async {
    if (text.trim().isEmpty) return;
    await _insert(cardId, ExtraKind.not, body: text.trim());
  }

  /// Çözüm yazısı: kartta yazılı çözüm yoksa karta, varsa ek olarak.
  Future<void> addSolutionText(String cardId, String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final card = await _card(cardId);
    if (card == null) return;
    if ((card.solutionText ?? '').trim().isEmpty) {
      await _writeCard(cardId, QuestionCardsCompanion(solutionText: Value(t)));
    } else if (card.solutionText!.trim() != t && !(await list(cardId)).any((e) => e.kind == ExtraKind.cozum && e.body == t)) {
      await _insert(cardId, ExtraKind.cozum, body: t);
    }
  }

  /// Fotoğrafı içeri alır. Kartın o türdeki fotoğrafı yoksa karta yazılır, varsa ek olur.
  Future<void> addPhoto(String cardId, ExtraKind kind, String sourcePath) async {
    assert(kind == ExtraKind.soru || kind == ExtraKind.cozum);
    final media = _media;
    final card = await _card(cardId);
    if (media == null || card == null) return;
    final solution = kind == ExtraKind.cozum;
    final path = await media.importFile(sourcePath, bucket: solution ? 'solutions' : 'questions');
    if (!solution && card.questionImage == null) {
      await _writeCard(cardId, QuestionCardsCompanion(questionImage: Value(path)));
    } else if (solution && card.solutionImage == null) {
      await _writeCard(cardId, QuestionCardsCompanion(solutionImage: Value(path)));
    } else {
      await _insert(cardId, kind, path: path);
    }
  }

  Future<void> delete(String id) => (_db.delete(_db.questionExtras)..where((e) => e.id.equals(id))).go();

  /// Yedeğe girecek dosyalar.
  Future<List<String>> paths() async => [for (final r in await _db.select(_db.questionExtras).get()) if (r.path != null) r.path!];

  Future<QuestionCardRow?> _card(String id) => (_db.select(_db.questionCards)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<void> _writeCard(String id, QuestionCardsCompanion c) => (_db.update(_db.questionCards)..where((x) => x.id.equals(id))).write(c);

  Future<void> _insert(String cardId, ExtraKind kind, {String? path, String? body}) => _db.into(_db.questionExtras).insert(
        QuestionExtrasCompanion.insert(id: _ids.next(), cardId: cardId, kind: kind.name, path: Value(path), body: Value(body), createdAt: _clock()),
      );
}
