// Tüm kartların "bu hatayı öğrendim mi?" durumu, TEK geçişte (saf Dart).
// Tek kart sürümü: `cardProgressProvider`. Aynı eşikler, aynı hesap
// ([computeWrongProgress]); fark yalnız kart başına ayrı sorgu/hesap yerine
// kayıtların bir kez sıralanıp konu kovalarına konmasıdır.
import 'learning_progress.dart';

/// Bir kartın sonucu; [topicLevel] telefon (konu düzeyi tahmin).
typedef CardProgress = ({WrongProgress progress, bool topicLevel});

/// Telefon tarafı kart girdisi: kendisi `createdAt` anında bir W sayılır.
class PhoneCardInput {
  const PhoneCardInput({required this.cardId, required this.self, this.excludeAttemptId});

  final String cardId;

  /// Kimliği `kart:<cardId>`, sayıları 0/0/0 (başkasının "sonraki benzeri" sayılmaz).
  final AttemptRecord self;

  /// Kartın kendi testinin kimliği: "sonraki benzer" sayılmaz.
  final String? excludeAttemptId;
}

/// Kimliği [PhoneCardInput.self] için kararlı biçim.
String phoneSelfId(String cardId) => 'kart:$cardId';

/// [tabletRecords]: tüm `solved_questions` kayıtları; [tabletWRows]: kart -> W olan satır kimliği
/// (yanlış/boş kartın son satırı). [phoneRecords]: telefon test kayıtları; [phoneCards]: satırı olmayan
/// yanlış/boş kartlar. Sonuç yalnız bu kartları içerir; kanıtı olmayan kart sonuçta yer almaz.
Map<String, CardProgress> bulkCardProgress({
  required List<AttemptRecord> tabletRecords,
  required Map<String, String> tabletWRows,
  required List<AttemptRecord> phoneRecords,
  required List<PhoneCardInput> phoneCards,

  /// Gizli (koçtan gizlenmiş) soru kimlikleri: bu kartlar sonuçta yer almaz VE bu sorulara ait tablet
  /// kayıtları ([tabletQuestionOf]: kayıt kimliği -> soru kimliği) başka kartların "sonraki benzer"
  /// sayısına girmez (rapora sızmasın).
  Set<String> excludeQuestionIds = const {},
  Map<String, String> tabletQuestionOf = const {},
}) {
  final out = <String, CardProgress>{};
  if (excludeQuestionIds.isNotEmpty) {
    tabletRecords = [
      for (final r in tabletRecords)
        if (!excludeQuestionIds.contains(tabletQuestionOf[r.id])) r,
    ];
    tabletWRows = {
      for (final e in tabletWRows.entries)
        if (!excludeQuestionIds.contains(e.key)) e.key: e.value,
    };
    phoneCards = [for (final c in phoneCards) if (!excludeQuestionIds.contains(c.cardId)) c];
  }
  if (tabletWRows.isNotEmpty) {
    final byId = {
      for (final p in computeWrongProgress(tabletRecords, forceMiss: tabletWRows.values.toSet())) p.wrong.id: p,
    };
    tabletWRows.forEach((cardId, rowId) {
      final p = byId[rowId];
      if (p != null) out[cardId] = (progress: p, topicLevel: false);
    });
  }
  if (phoneCards.isNotEmpty) {
    final selfs = [for (final c in phoneCards) c.self];
    final byId = {
      for (final p in computeWrongProgress([...selfs, ...phoneRecords], similar: topicLevelSimilar)) p.wrong.id: p,
    };
    final attemptsById = <String, List<AttemptRecord>>{};
    for (final a in phoneRecords) {
      attemptsById.putIfAbsent(a.id, () => <AttemptRecord>[]).add(a);
    }
    for (final c in phoneCards) {
      var p = byId[c.self.id];
      if (p == null) continue;
      var cc = p.correct, xx = p.wrongCount, bb = p.blankCount;
      for (final a in attemptsById[c.excludeAttemptId] ?? const <AttemptRecord>[]) {
        if (a.at.isAfter(c.self.at) && topicLevelSimilar(c.self, a)) {
          cc -= a.correctN;
          xx -= a.wrongN;
          bb -= a.blankN;
        }
      }
      p = WrongProgress(
        wrong: p.wrong,
        correct: cc,
        wrongCount: xx,
        blankCount: bb,
        status: statusFor(cc, cc + xx + bb),
      );
      out[c.cardId] = (progress: p, topicLevel: true);
    }
  }
  return out;
}
