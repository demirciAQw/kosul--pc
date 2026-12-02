// "Konu × soru türü" tablosu (docs/TABLET_PDF.md, I > Nerede görünür > Analiz). Saf Dart.
//
// Her hücre: toplam, doğru oranı ve zaman içindeki yön (ilk yarı -> son yarı).
// Girdi [AttemptRecord]'dur; birikimli satır ([AttemptRecord.correctN] vb.) sayıları kadar sayılır.
// Bir kayıt birden çok türe sahipse HER türün hücresine ayrı sayılır (tür birbirini dışlamaz).
import '../../../core/text/turkish_text.dart';
import 'learning_progress.dart';

/// Türü olmayan kayıtların sütunu.
const String kUntypedColumn = 'Tür belirtilmemiş';

/// Hücrede yorum için en az soru sayısı; yön için HER yarıda en az bu kadar.
const int kMinCellQuestions = 3;

/// Yönün "sabit" sayılmayacağı fark (yüzde puan; >= 10 puan).
const int kTrendPoints = 10;

enum CellTrend {
  improving('iyileşiyor'),
  declining('geriliyor'),
  steady('sabit'),
  none('yön yok');

  const CellTrend(this.label);
  final String label;
}

/// Bir doğru/yanlış/boş toplamı.
class Tally {
  const Tally(this.correct, this.total);
  final int correct;
  final int total;
  double get rate => total == 0 ? 0 : correct / total;
}

class MatrixCell {
  const MatrixCell({
    required this.total,
    required this.correct,
    required this.firstHalf,
    required this.lastHalf,
    required this.trend,
  });

  final int total;
  final int correct;

  /// Zamana göre ilk / son yarı (kayıtlar ikiye bölünür).
  final Tally firstHalf;
  final Tally lastHalf;
  final CellTrend trend;

  /// Az veri: yorum yapılmaz.
  bool get insufficient => total < kMinCellQuestions;
  double get rate => total == 0 ? 0 : correct / total;

  /// Son yarı - ilk yarı farkı, YUVARLANMAMIŞ yüzde puan (sıfıra doğru kesilmiş tam sayı; tam sayı
  /// aritmetiği, yön eşiğiyle aynı hesap). Yön yoksa null.
  int? get deltaPoints {
    if (trend == CellTrend.none) return null;
    final den = lastHalf.total * firstHalf.total;
    if (den == 0) return null;
    return ((lastHalf.correct * firstHalf.total - firstHalf.correct * lastHalf.total) * 100) ~/ den;
  }
}

class MatrixRow {
  const MatrixRow({
    required this.topicKey,
    required this.label,
    required this.total,
    required this.correct,
    required this.cells,
  });

  final String topicKey;
  final String label;

  /// Konunun tüm soruları (telefon konu düzeyi kayıtları dahil; türsüz).
  final int total;
  final int correct;

  /// Tür sütunu -> hücre (yalnız tür bilgisi olan tablet kayıtları).
  final Map<String, MatrixCell> cells;

  double get rate => total == 0 ? 0 : correct / total;
}

class TopicTypeMatrix {
  const TopicTypeMatrix({required this.columns, required this.rows, required this.unplaced});

  /// Sütunlar: Türkçe sıralı türler, en sonda [kUntypedColumn] (varsa).
  final List<String> columns;
  final List<MatrixRow> rows;

  /// Konusu olmadığı için tabloya konamayan soru sayısı.
  final int unplaced;

  bool get isEmpty => rows.isEmpty;

  /// Gerçek tür sütunu ([kUntypedColumn] dışında) var mı.
  bool get hasTypeColumns => columns.any((c) => c != kUntypedColumn);

  /// Tablet kaydı olan (hücreli) satırlar.
  List<MatrixRow> get typedRows => [for (final r in rows) if (r.cells.isNotEmpty) r];

  /// Yalnız telefon konu düzeyi kaydı olan (hücresiz) satırlar.
  List<MatrixRow> get topicOnlyRows => [for (final r in rows) if (r.cells.isEmpty) r];
}

int _byTimeThenId(AttemptRecord a, AttemptRecord b) {
  final c = a.at.compareTo(b.at);
  return c != 0 ? c : a.id.compareTo(b.id);
}

Tally _tally(Iterable<AttemptRecord> rs) {
  var c = 0, t = 0;
  for (final r in rs) {
    c += r.correctN;
    t += r.correctN + r.wrongN + r.blankN;
  }
  return Tally(c, t);
}

/// [records] girdi sırasından bağımsız; zamana (sonra kimliğe) göre sıralanıp kayıt SAYISINA göre
/// ikiye bölünür: ilk `n ~/ 2` kayıt ilk yarı, kalanı son yarı. Her yarıda en az [kMinCellQuestions]
/// soru yoksa yön yok; yoksa son-ilk farkı >= [kTrendPoints] puan iyileşiyor, <= -[kTrendPoints] geriliyor.
MatrixCell cellOf(Iterable<AttemptRecord> records) {
  final sorted = records.toList()..sort(_byTimeThenId);
  final half = sorted.length ~/ 2;
  final first = _tally(sorted.take(half));
  final last = _tally(sorted.skip(half));
  final all = _tally(sorted);
  var trend = CellTrend.none;
  if (first.total >= kMinCellQuestions && last.total >= kMinCellQuestions) {
    // Tam sayı karşılaştırma: (son - ilk) * 100 puan, paydalar çarpılarak.
    final diff = (last.correct * first.total - first.correct * last.total) * 100;
    final den = last.total * first.total;
    if (diff >= kTrendPoints * den) {
      trend = CellTrend.improving;
    } else if (diff <= -kTrendPoints * den) {
      trend = CellTrend.declining;
    } else {
      trend = CellTrend.steady;
    }
  }
  return MatrixCell(total: all.total, correct: all.correct, firstHalf: first, lastHalf: last, trend: trend);
}

/// Ekranda görünen konu adı yoksa (başlığı bulunamayan MEB konusu).
const String kUnknownTopic = 'Bilinmeyen konu';

/// Konu anahtarından ekranda görünen ad: `meb:<id>` -> [mebTitles] (yoksa [kUnknownTopic]);
/// `txt:<ders>:<ad>` -> ad (başlık harfli); bilinmiyorsa anahtarın kendisi.
String topicLabelOf(String key, Map<String, String> mebTitles) {
  if (key.startsWith('meb:')) return mebTitles[key.substring(4)] ?? kUnknownTopic;
  if (key.startsWith('txt:')) {
    final rest = key.substring(4);
    final i = rest.indexOf(':');
    final name = i < 0 ? rest : rest.substring(i + 1);
    return name.isEmpty ? key : titleCaseTr(name);
  }
  return key;
}

/// Konunun dersi (aynı ad birden çok satırda ise ayırt etmek için); bilinmiyorsa null.
String? topicCourseOf(String key, Map<String, String> mebCourses) {
  if (key.startsWith('meb:')) return mebCourses[key.substring(4)];
  if (key.startsWith('txt:')) {
    final rest = key.substring(4);
    final i = rest.indexOf(':');
    return i <= 0 ? null : rest.substring(0, i);
  }
  return null;
}

/// Konu × tür tablosu. [tablet]: soru düzeyi kayıtlar (hücreleri besler, türsüz ise [kUntypedColumn]);
/// [phone]: konu düzeyi kayıtlar (yalnız konu satırı toplamına girer, hücre yok). Konusuz kayıtlar
/// [TopicTypeMatrix.unplaced] sayılır. Satırlar konu adına göre [compareTr] sırasında. Tür adları
/// [lowerTr] ile tekilleştirilir ("Şekil" ve "şekil" tek sütun; depodaki ham metne dokunulmaz).
/// Aynı ad birden çok satırdaysa ders eklenir ("Oran (Fizik)"); [mebCourses] MEB konu -> ders.
TopicTypeMatrix buildTopicTypeMatrix(
  Iterable<AttemptRecord> tablet, {
  Iterable<AttemptRecord> phone = const <AttemptRecord>[],
  Map<String, String> mebTitles = const <String, String>{},
  Map<String, String> mebCourses = const <String, String>{},
}) {
  final byCell = <String, Map<String, List<AttemptRecord>>>{};
  final totals = <String, Tally>{};
  var unplaced = 0;
  int n(AttemptRecord r) => r.correctN + r.wrongN + r.blankN;

  void addTotal(String k, AttemptRecord r) {
    final t = totals[k] ?? const Tally(0, 0);
    totals[k] = Tally(t.correct + r.correctN, t.total + n(r));
  }

  for (final r in tablet) {
    final k = r.topicKey;
    if (k == null) {
      unplaced += n(r);
      continue;
    }
    addTotal(k, r);
    final types = {for (final t in r.types) if (t.trim().isNotEmpty) lowerTr(t.trim())};
    if (types.isEmpty) types.add(kUntypedColumn);
    final cols = byCell.putIfAbsent(k, () => <String, List<AttemptRecord>>{});
    for (final t in types) {
      cols.putIfAbsent(t, () => <AttemptRecord>[]).add(r);
    }
  }
  for (final r in phone) {
    final k = r.topicKey;
    if (k == null) {
      unplaced += n(r);
      continue;
    }
    addTotal(k, r);
    byCell.putIfAbsent(k, () => <String, List<AttemptRecord>>{});
  }

  final colSet = <String>{for (final m in byCell.values) ...m.keys};
  final columns = [
    ...colSet.where((c) => c != kUntypedColumn).toList()..sort(compareTr),
    if (colSet.contains(kUntypedColumn)) kUntypedColumn,
  ];
  final labels = {for (final k in byCell.keys) k: topicLabelOf(k, mebTitles)};
  final seen = <String, int>{};
  for (final l in labels.values) {
    seen.update(normalizeTr(l), (v) => v + 1, ifAbsent: () => 1);
  }
  String labelFor(String k) {
    final l = labels[k]!;
    if (seen[normalizeTr(l)]! < 2) return l;
    final d = topicCourseOf(k, mebCourses);
    return d == null || d.isEmpty ? l : '$l ($d)';
  }

  final rows = [
    for (final e in byCell.entries)
      MatrixRow(
        topicKey: e.key,
        label: labelFor(e.key),
        total: totals[e.key]!.total,
        correct: totals[e.key]!.correct,
        cells: {for (final c in e.value.entries) c.key: cellOf(c.value)},
      ),
  ]..sort((a, b) {
      final c = compareTr(a.label, b.label);
      return c != 0 ? c : a.topicKey.compareTo(b.topicKey);
    });
  return TopicTypeMatrix(columns: columns, rows: rows, unplaced: unplaced);
}
