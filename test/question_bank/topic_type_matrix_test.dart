import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';
import 'package:kocum/features/question_bank/domain/topic_type_matrix.dart';

final _t0 = DateTime(2026, 10, 1);

AttemptRecord _a(String id, int day, bool ok, {String? topic = 'meb:1', Set<String> types = const {'paragraf'}}) =>
    AttemptRecord(
      id: id,
      at: _t0.add(Duration(days: day)),
      result: ok ? AttemptResult.correct : AttemptResult.wrong,
      topicKey: topic,
      types: types,
    );

void main() {
  group('cellOf', () {
    test('boş girdi: 0 soru, az veri, yön yok', () {
      final c = cellOf(const []);
      expect(c.total, 0);
      expect(c.insufficient, isTrue);
      expect(c.trend, CellTrend.none);
    });

    test('yarı bölme zamana göre (girdi sırası önemsiz): ilk yarı yanlış, son yarı doğru -> iyileşiyor', () {
      final recs = [
        for (var i = 0; i < 3; i++) _a('w$i', i, false),
        for (var i = 3; i < 6; i++) _a('c$i', i, true),
      ].reversed;
      final c = cellOf(recs);
      expect(c.firstHalf.correct, 0);
      expect(c.firstHalf.total, 3);
      expect(c.lastHalf.correct, 3);
      expect(c.trend, CellTrend.improving);
      expect(c.rate, 0.5);
    });

    test('geriliyor ve sabit; tam 10 puan fark eşik dahil', () {
      final down = cellOf([
        for (var i = 0; i < 3; i++) _a('c$i', i, true),
        for (var i = 3; i < 6; i++) _a('w$i', i, false),
      ]);
      expect(down.trend, CellTrend.declining);
      final same = cellOf([for (var i = 0; i < 6; i++) _a('s$i', i, i % 3 != 1)]);
      expect(same.trend, CellTrend.steady);
      // ilk 10 soruda 5 doğru (%50), son 10 soruda 6 doğru (%60): tam 10 puan.
      final edge = cellOf([
        AttemptRecord(id: 'a', at: _t0, result: AttemptResult.wrong, topicKey: 'k', correctN: 5, wrongN: 5),
        AttemptRecord(id: 'b', at: _t0.add(const Duration(days: 1)), result: AttemptResult.wrong, topicKey: 'k', correctN: 6, wrongN: 4),
      ]);
      expect(edge.firstHalf.total, 10);
      expect(edge.trend, CellTrend.improving);
    });

    test('her yarıda 3 soru yoksa yön yok; toplam 3 ise yorum var', () {
      final c = cellOf([_a('a', 0, true), _a('b', 1, true), _a('c', 2, false)]);
      expect(c.total, 3);
      expect(c.insufficient, isFalse);
      expect(c.trend, CellTrend.none); // yarılar 1 ve 2 soru
      expect(cellOf([_a('a', 0, true), _a('b', 1, false)]).insufficient, isTrue);
    });

    test('birikimli satır sayıları kadar sayılır', () {
      final c = cellOf([
        AttemptRecord(id: 'a', at: _t0, result: AttemptResult.wrong, correctN: 7, wrongN: 2, blankN: 1),
        AttemptRecord(id: 'b', at: _t0.add(const Duration(days: 1)), result: AttemptResult.correct, correctN: 9, wrongN: 1),
      ]);
      expect(c.total, 20);
      expect(c.correct, 16);
      expect(c.firstHalf.total, 10);
      expect(c.lastHalf.rate, 0.9);
      expect(c.trend, CellTrend.improving);
    });
  });

  group('buildTopicTypeMatrix', () {
    test('boş girdi', () {
      final m = buildTopicTypeMatrix(const []);
      expect(m.isEmpty, isTrue);
      expect(m.columns, isEmpty);
      expect(m.unplaced, 0);
    });

    test('türsüz kayıt "Tür belirtilmemiş" sütununda, en sonda; çok türlü kayıt her türde', () {
      final m = buildTopicTypeMatrix([
        _a('1', 0, true, types: const {'şekil', 'paragraf'}),
        _a('2', 1, false, types: const {}),
        _a('3', 2, true, types: const {'işlem'}),
      ]);
      expect(m.columns, ['işlem', 'paragraf', 'şekil', kUntypedColumn]);
      final r = m.rows.single;
      expect(r.total, 3);
      expect(r.cells['paragraf']!.total, 1);
      expect(r.cells['şekil']!.total, 1);
      expect(r.cells[kUntypedColumn]!.total, 1);
    });

    test('Türkçe konu adı sıralaması (normalizeTr): Işık, İzdüşüm, Ölçme, Üçgen', () {
      final m = buildTopicTypeMatrix(
        [
          _a('1', 0, true, topic: 'meb:u'),
          _a('2', 0, true, topic: 'meb:o'),
          _a('3', 0, true, topic: 'meb:i'),
          _a('4', 0, true, topic: 'meb:s'),
        ],
        mebTitles: const {'u': 'Üçgen', 'o': 'Ölçme', 'i': 'İzdüşüm', 's': 'Işık'},
      );
      expect(m.rows.map((r) => r.label), ['Işık', 'İzdüşüm', 'Ölçme', 'Üçgen']);
    });

    test('telefon satırı yalnız konu toplamına girer, hücre/sütun açmaz; konusuz sayılır', () {
      final m = buildTopicTypeMatrix(
        [_a('1', 0, true), _a('2', 1, false, topic: null)],
        phone: [
          AttemptRecord(id: 'n', at: _t0, result: AttemptResult.wrong, topicKey: 'meb:1', correctN: 8, wrongN: 2),
          AttemptRecord(id: 'm', at: _t0, result: AttemptResult.wrong, topicKey: 'meb:2', correctN: 3, wrongN: 3),
        ],
        mebTitles: const {'1': 'Türev', '2': 'Limit'},
      );
      expect(m.unplaced, 1);
      expect(m.columns, ['paragraf']);
      final t = m.rows.firstWhere((r) => r.topicKey == 'meb:1');
      expect(t.total, 11);
      expect(t.correct, 9);
      expect(t.cells['paragraf']!.total, 1);
      final l = m.rows.firstWhere((r) => r.topicKey == 'meb:2');
      expect(l.cells, isEmpty);
      expect(l.total, 6);
    });

    test('satır sırası compareTr: Oran < Ölçme, Cisim < Çember, Işık < İç açı', () {
      final m = buildTopicTypeMatrix(
        [for (var i = 0; i < 6; i++) _a('$i', i, true, topic: 'meb:$i')],
        mebTitles: const {'0': 'Ölçme', '1': 'Oran', '2': 'Çember', '3': 'Cisim', '4': 'İç açı', '5': 'Işık'},
      );
      expect(m.rows.map((r) => r.label), ['Cisim', 'Çember', 'Işık', 'İç açı', 'Oran', 'Ölçme']);
    });

    test('tür sütunları compareTr ve lowerTr ile tekilleşir', () {
      final m = buildTopicTypeMatrix([
        _a('1', 0, true, types: const {'Şekil', 'şekil', 'Oran'}),
        _a('2', 1, true, types: const {'ölçme', 'ŞEKİL'}),
        _a('3', 2, true, types: const {'Işık', 'İç'}),
      ]);
      expect(m.columns, ['ışık', 'iç', 'oran', 'ölçme', 'şekil']);
      expect(m.rows.single.cells['şekil']!.total, 2); // 'Şekil' ve 'şekil' aynı kayıtta tek sayılır
    });

    test('aynı etiket birden çok satırda: ders eklenir; tek ise eklenmez', () {
      final m = buildTopicTypeMatrix(
        [
          _a('1', 0, true, topic: 'meb:f'),
          _a('2', 0, true, topic: 'meb:k'),
          _a('3', 0, true, topic: 'txt:Matematik:oran'),
          _a('4', 0, true, topic: 'meb:t'),
        ],
        mebTitles: const {'f': 'Oran', 'k': 'Oran', 't': 'Türev'},
        mebCourses: const {'f': 'Fizik', 'k': 'Kimya', 't': 'Matematik'},
      );
      expect(m.rows.map((r) => r.label), ['Oran (Fizik)', 'Oran (Kimya)', 'Oran (Matematik)', 'Türev']);
    });

    test('deltaPoints yuvarlanmamış (kesilmiş) fark; yön yoksa null', () {
      // %50 -> %59: fark 9 puan, sabit
      final c = cellOf([
        AttemptRecord(id: 'a', at: _t0, result: AttemptResult.wrong, topicKey: 'k', correctN: 5, wrongN: 5),
        AttemptRecord(id: 'b', at: _t0.add(const Duration(days: 1)), result: AttemptResult.wrong, topicKey: 'k', correctN: 59, wrongN: 41),
      ]);
      expect(c.trend, CellTrend.steady);
      expect(c.deltaPoints, 9);
      final e = cellOf([
        AttemptRecord(id: 'a', at: _t0, result: AttemptResult.wrong, topicKey: 'k', correctN: 5, wrongN: 5),
        AttemptRecord(id: 'b', at: _t0.add(const Duration(days: 1)), result: AttemptResult.wrong, topicKey: 'k', correctN: 6, wrongN: 4),
      ]);
      expect(e.deltaPoints, 10);
      expect(cellOf([_a('a', 0, true)]).deltaPoints, isNull);
    });

    test('topicLabelOf', () {
      expect(topicLabelOf('meb:9', const {'9': 'Limit'}), 'Limit');
      expect(topicLabelOf('meb:9', const {}), kUnknownTopic);
      expect(kUnknownTopic, 'Bilinmeyen konu');
      expect(topicLabelOf('txt:Matematik:türev', const {}), 'Türev');
    });
  });
}
