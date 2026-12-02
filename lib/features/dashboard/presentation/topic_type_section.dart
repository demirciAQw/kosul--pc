import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../question_bank/domain/topic_type_matrix.dart';
import '../dashboard_providers.dart';

/// Tabloda ilk gösterilen en çok satır (toplam soruya göre); "Tümünü göster" ile tamamı.
const int kTopicTypeMaxRows = 30;

String trendArrow(CellTrend t) => switch (t) {
      CellTrend.improving => '↑',
      CellTrend.declining => '↓',
      CellTrend.steady => '→',
      CellTrend.none => '',
    };

String topicCellText(MatrixCell c) {
  if (c.insufficient) return 'az veri';
  final a = trendArrow(c.trend);
  return '%${(c.rate * 100).round()}${a.isEmpty ? '' : ' $a'}';
}

String topicCellTip(MatrixCell c) {
  if (c.insufficient) return 'Yetersiz veri: ${c.total} soru (en az $kMinCellQuestions gerek)';
  final b = StringBuffer('${c.correct}/${c.total} doğru');
  if (c.trend != CellTrend.none) {
    final d = c.deltaPoints ?? 0;
    b.write(' · ilk yarı %${(c.firstHalf.rate * 100).round()} -> son yarı %${(c.lastHalf.rate * 100).round()}'
        ' (${d > 0 ? '+' : ''}$d puan, ${c.trend.label})');
  } else {
    b.write(' · yön için her yarıda en az $kMinCellQuestions soru gerek');
  }
  return b.toString();
}

/// Toplam soruya göre ilk [kTopicTypeMaxRows] satır (sıra korunur: Türkçe alfabe).
List<MatrixRow> capRows(List<MatrixRow> rows, bool all) {
  if (all || rows.length <= kTopicTypeMaxRows) return rows;
  final keep = ([...rows]..sort((a, b) => b.total.compareTo(a.total))).take(kTopicTypeMaxRows).toSet();
  return [for (final r in rows) if (keep.contains(r)) r];
}

/// "Konu × soru türü": her hücrede doğruluk ve ilk yarı -> son yarı yönü. Az veriyle (3 sorudan
/// az) yorum yapılmaz; yönü olmayan hücrede ok yoktur. Tür bilgisi hiç yoksa "Konu doğruluğu".
class TopicTypeSection extends ConsumerStatefulWidget {
  const TopicTypeSection({super.key});

  @override
  ConsumerState<TopicTypeSection> createState() => _TopicTypeSectionState();
}

class _TopicTypeSectionState extends ConsumerState<TopicTypeSection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = ref.watch(topicTypeMatrixProvider);
    final mx = m.value?.matrix;
    final hasTypes = mx == null || mx.isEmpty || mx.hasTypeColumns;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(hasTypes ? 'Konu × soru türü' : 'Konu doğruluğu', style: theme.textTheme.titleMedium)),
            IconButton(
              tooltip: 'Nasıl hesaplanıyor?',
              icon: const Icon(Icons.info_outline_rounded),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Nasıl hesaplanıyor?'),
                  content: const SingleChildScrollView(
                    child: Text(
                      'Her hücre, o konuda o türdeki soruların doğru yüzdesidir. Oktaki yön, o hücredeki '
                      'çözümlerin zamana göre ilk yarısı ile son yarısının karşılaştırmasıdır. Fark '
                      'yuvarlanmadan hesaplanır: ↑ son yarı en az 10 puan iyi, ↓ en az 10 puan kötü, → fark '
                      '10 puandan az (örneğin 9,6 puan "sabit" sayılır). Hücreye basılı tutunca fark puanı görünür.\n\n'
                      'Bir hücrede 3 sorudan az varsa "az veri" yazar ve yorum yapılmaz. Yön için her yarıda en '
                      'az 3 soru gerekir; yoksa ok görünmez. Birden çok türü olan soru her türde sayılır. '
                      'Türü yazılmamış sorular "Tür belirtilmemiş" sütunundadır.\n\n'
                      'Telefondaki konu düzeyi kayıtlar (kitap testleri) türsüzdür: yalnız konunun toplamına girer.',
                    ),
                  ),
                  actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Tamam'))],
                ),
              ),
            ),
          ],
        ),
        m.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
          error: (e, _) => Text('Tablo hazırlanamadı: $e'),
          data: (t) => _body(context, t, theme, scheme),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, TopicTypeTable t, ThemeData theme, ColorScheme scheme) {
    final x = t.matrix;
    final small = theme.textTheme.bodySmall!;
    final muted = small.copyWith(color: scheme.onSurfaceVariant);
    final notes = <Widget>[
      if (x.unplaced > 0) Text('${x.unplaced} soru konusu olmadığı için tabloda yok.', style: muted),
      if (t.hidden > 0) Text('${t.hidden} gizli soru bu tabloda yok.', style: muted),
    ];
    if (x.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const ToneIcon(Icons.grid_on_rounded, color: KocumColors.amber),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Henüz konulu çözülmüş soru yok. PDF\'de soruları işaretledikçe tablo dolar.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...notes,
        ],
      );
    }
    // Tür sütunu varsa yalnız-telefon (hücresiz) satırlar ayrı küçük listede; yoksa hepsi tek tabloda.
    final main = x.hasTypeColumns ? x.typedRows : x.rows;
    final topicOnly = x.hasTypeColumns ? x.topicOnlyRows : const <MatrixRow>[];
    final shownMain = capRows(main, _all);
    final shownOnly = capRows(topicOnly, _all);
    final hidden = (main.length - shownMain.length) + (topicOnly.length - shownOnly.length);
    String rate(MatrixRow r) => r.total < kMinCellQuestions ? 'az veri' : '%${(r.rate * 100).round()} · ${r.total}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 20,
              headingRowHeight: 40,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 44,
              columns: [
                const DataColumn(label: Text('Konu')),
                const DataColumn(label: Text('Toplam')),
                for (final c in x.columns) DataColumn(label: Text(c)),
              ],
              rows: [
                for (final r in shownMain)
                  DataRow(cells: [
                    DataCell(ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(r.label, overflow: TextOverflow.ellipsis),
                    )),
                    DataCell(Text(rate(r), style: r.total < kMinCellQuestions ? muted : null)),
                    for (final c in x.columns)
                      DataCell(() {
                        final cell = r.cells[c];
                        if (cell == null) return Text('·', style: muted);
                        return Tooltip(
                          message: topicCellTip(cell),
                          child: Text(topicCellText(cell), style: cell.insufficient ? muted : null),
                        );
                      }()),
                  ]),
              ],
            ),
          ),
        ),
        if (shownOnly.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Konu doğruluğu (yalnız telefon kayıtları, tür yok)', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (final r in shownOnly)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(child: Text(r.label, overflow: TextOverflow.ellipsis)),
                          Text(rate(r), style: r.total < kMinCellQuestions ? muted : small),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (hidden > 0 || _all && (main.length > kTopicTypeMaxRows || topicOnly.length > kTopicTypeMaxRows))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'İlk $kTopicTypeMaxRows satırı göster' : 'Tümünü göster ($hidden satır daha)'),
            ),
          ),
        ...notes,
      ],
    );
  }
}
