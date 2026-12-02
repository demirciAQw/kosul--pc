import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';

final _t0 = DateTime(2026, 1, 1);
int _n = 0;

AttemptRecord rec(
  AttemptResult r,
  int day, {
  String? topic = 'T',
  Set<String> types = const {'a'},
  String text = '',
  String? id,
}) => AttemptRecord(
  id: id ?? 'r${_n++}',
  at: _t0.add(Duration(days: day)),
  result: r,
  topicKey: topic,
  types: types,
  text: text,
);

const c = AttemptResult.correct;
const w = AttemptResult.wrong;
const b = AttemptResult.blank;

WrongProgress one(List<AttemptRecord> l, {SimilarityKey? key}) =>
    computeWrongProgress(
      l,
      similar: key ?? tabletSimilar,
    ).firstWhere((p) => p.wrong.id == 'W');

void main() {
  AttemptRecord wr({int day = 0, AttemptResult r = w}) => rec(r, day, id: 'W');

  test('etiketler', () {
    expect(LearnStatus.learned.label, 'Öğrenilmiş');
    expect(LearnStatus.struggling.label, 'Hâlâ sorunlu');
    expect(LearnStatus.improving.label, 'Gelişiyor');
    expect(LearnStatus.noData.label, 'Henüz veri yok');
  });

  test('3 kayıt sınırı: 2 benzer noData, 3 benzer karar', () {
    expect(one([wr(), rec(c, 1), rec(c, 2)]).status, LearnStatus.noData);
    expect(
      one([wr(), rec(c, 1), rec(c, 2), rec(c, 3)]).status,
      LearnStatus.learned,
    );
  });

  test('%80 sınırı: 4/5 öğrenilmiş, 3/4 gelişiyor', () {
    final l5 = [wr(), rec(c, 1), rec(c, 2), rec(c, 3), rec(c, 4), rec(w, 5)];
    expect(one(l5).status, LearnStatus.learned);
    final l4 = [wr(), rec(c, 1), rec(c, 2), rec(c, 3), rec(w, 4)];
    expect(one(l4).status, LearnStatus.improving);
  });

  test('%50 sınırı: 2/4 gelişiyor, 1/3 sorunlu', () {
    final l = [wr(), rec(c, 1), rec(c, 2), rec(w, 3), rec(b, 4)];
    expect(one(l).status, LearnStatus.improving);
    final s = [wr(), rec(c, 1), rec(w, 2), rec(b, 3)];
    final p = one(s);
    expect(p.status, LearnStatus.struggling);
    expect((p.correct, p.wrongCount, p.blankCount), (1, 1, 1));
  });

  test('kendisi sayılmaz', () {
    final p = one([wr(), rec(c, 1), rec(c, 2)]);
    expect(p.total, 2);
  });

  test('W den önceki ve aynı andaki kayıtlar sayılmaz', () {
    final l = [
      rec(c, -3), rec(c, -2), rec(c, -1), rec(c, 0), // önce / aynı an
      wr(),
      rec(w, 1),
    ];
    final p = one(l);
    expect(p.total, 1);
    expect(p.status, LearnStatus.noData);
  });

  test('girdi sırası sonucu değiştirmez', () {
    final l = [wr(), rec(c, 1), rec(c, 2), rec(c, 3)];
    expect(one(l.reversed.toList()).status, LearnStatus.learned);
  });

  test('boş yanlış da W sayılır; doğru kayıt W olmaz', () {
    final l = [wr(r: b), rec(c, 1), rec(c, 2), rec(c, 3)];
    final all = computeWrongProgress(l);
    expect(all.length, 1);
    expect(all.single.wrong.result, AttemptResult.blank);
  });

  test('konu + tür: kesişmeyen tür benzer değil; boş tür yalnız konu', () {
    final a = rec(w, 0, types: {'a'});
    expect(tabletSimilar(a, rec(c, 1, types: {'b'})), isFalse);
    expect(tabletSimilar(a, rec(c, 1, types: {'a', 'b'})), isTrue);
    expect(tabletSimilar(a, rec(c, 1, types: {})), isTrue);
    expect(tabletSimilar(a, rec(c, 1, topic: 'X')), isFalse);
    expect(
      tabletSimilar(rec(w, 0, topic: null), rec(c, 1, topic: null)),
      isFalse,
    );
  });

  test('Jaccard sınırı 0,5 ve Türkçe İ/ı', () {
    // 3 ortak / 6 birleşim = 0,5 -> benzer (ı->i katlanır)
    final a = rec(w, 0, topic: null, text: 'ILIK SU hangisi sıcak');
    final d = rec(c, 1, topic: null, text: 'ılık su hangisi değildir soğuk');
    expect(tabletSimilar(a, d), isTrue);
    // 2 ortak / 7 birleşim -> değil
    final e = rec(c, 1, topic: null, text: 'ılık kum yok mu hangisi');
    expect(tabletSimilar(a, e), isFalse);
    expect(textJaccard('İNSAN ışık', 'insan IŞIK'), 1.0);
    // metin boşsa metin yolu devre dışı
    expect(
      tabletSimilar(rec(w, 0, topic: null), rec(c, 1, topic: null)),
      isFalse,
    );
  });

  test('en az 4 kelime şartı: iki tarafta da', () {
    final long = rec(w, 0, topic: null, text: 'bu soru dört kelimeden uzun');
    final same3 = rec(c, 1, topic: null, text: 'bu soru dört');
    expect(tabletSimilar(long, same3), isFalse);
    expect(tabletSimilar(same3, long), isFalse);
    final same3b = rec(c, 1, topic: null, text: 'bu soru dört');
    expect(tabletSimilar(same3, same3b), isFalse); // aynı 3 kelime bile
    final four = rec(c, 1, topic: null, text: 'bu soru dört kelime');
    final four2 = rec(c, 2, topic: null, text: 'bu soru dört kelime');
    expect(tabletSimilar(four, four2), isTrue);
  });

  test('textJaccard boş metin 0', () {
    expect(textJaccard('', 'abc'), 0);
    expect(textJaccard('abc', ''), 0);
    expect(textJaccard('  ', ''), 0);
  });

  test('metin benzerliği konu tutmasa da çalışır', () {
    final l = [
      rec(
        w,
        0,
        id: 'W',
        topic: 'A',
        text: 'bu paragrafa göre hangisine değinilmemiştir',
      ),
      for (var i = 1; i <= 3; i++)
        rec(
          c,
          i,
          topic: 'B',
          types: {'z'},
          text: 'bu paragrafa göre hangisine değinilmemiştir',
        ),
    ];
    expect(one(l).status, LearnStatus.learned);
  });

  test('telefon ve tablet aynı fonksiyon, yalnız anahtar farklı', () {
    final l = [
      rec(w, 0, id: 'W', types: {'a'}),
      rec(c, 1, types: {'b'}),
      rec(c, 2, types: {'b'}),
      rec(c, 3, types: {'b'}),
    ];
    expect(one(l, key: tabletSimilar).status, LearnStatus.noData);
    expect(one(l, key: topicLevelSimilar).status, LearnStatus.learned);
  });

  test('anahtar enjekte edilebilir', () {
    final l = [wr(), rec(c, 1), rec(c, 2), rec(c, 3)];
    expect(one(l, key: (x, y) => false).status, LearnStatus.noData);
  });

  test('konu özeti', () {
    final l = [
      rec(w, 0, id: 'W1', topic: 'A'),
      rec(c, 1, topic: 'A'),
      rec(c, 2, topic: 'A'),
      rec(c, 3, topic: 'A'),
      rec(w, 0, id: 'W2', topic: 'B'),
      rec(w, 1, topic: 'B'),
      rec(w, 2, topic: 'B'),
      rec(c, 3, topic: 'B'),
      rec(w, 0, topic: null),
    ];
    final s = summarizeByTopic(
      computeWrongProgress(l, similar: topicLevelSimilar),
    );
    expect(s.map((e) => e.topicKey), ['A', 'B']);
    expect(s[0].status, LearnStatus.learned);
    expect(s[0].learned, 1);
    // B: üç W'nin sonraki benzerleri toplanır = 3 doğru / 6 -> gelişiyor.
    expect((s[1].sumCorrect, s[1].sumTotal), (3, 6));
    expect(s[1].status, LearnStatus.improving);
    expect(s[1].wrongTotal, 3);
  });

  test('çıktı W zamanına, sonra kimliğe göre sıralı', () {
    final l = [
      rec(w, 5, id: 'b'),
      rec(w, 1, id: 'z'),
      rec(w, 5, id: 'a'),
      rec(c, 9),
    ];
    expect(computeWrongProgress(l).map((p) => p.wrong.id), ['z', 'a', 'b']);
  });

  test('telefon birikimli satır: sayılar toplanır, satır tek W', () {
    final l = [
      rec(w, 0, id: 'W'),
      AttemptRecord(
        id: 'x',
        at: _t0.add(const Duration(days: 1)),
        result: c,
        topicKey: 'T',
        correctN: 8,
        wrongN: 2,
      ),
    ];
    final p = one(l, key: topicLevelSimilar);
    expect((p.correct, p.wrongCount, p.blankCount), (8, 2, 0));
    expect(p.status, LearnStatus.learned);
    // Birikimli bir yanlış satırı yalnız TEK W olur.
    final agg = AttemptRecord(
      id: 'A',
      at: _t0,
      result: w,
      topicKey: 'T',
      correctN: 5,
      wrongN: 5,
    );
    expect(computeWrongProgress([agg], similar: topicLevelSimilar).length, 1);
    // Varsayılan sayılar sonuca göre 1/0/0.
    final d = rec(b, 0);
    expect((d.correctN, d.wrongN, d.blankN), (0, 0, 1));
  });

  test('kovalı yol, özel (tam tarama) anahtarla aynı sonucu verir', () {
    final words = ['su', 'kum', 'taş', 'ilik', 'dağ', 'göl', 'ova', 'çay'];
    var seed = 7;
    int rnd(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
    final l = [
      for (var i = 0; i < 300; i++)
        rec(
          AttemptResult.values[rnd(3)],
          rnd(40),
          id: 'q$i',
          topic: rnd(5) == 0 ? null : 'T${rnd(4)}',
          types: {'t${rnd(2)}'},
          text: rnd(3) == 0
              ? ''
              : List.generate(4 + rnd(3), (_) => words[rnd(8)]).join(' '),
        ),
    ];
    String dump(List<WrongProgress> p) => p
        .map(
          (e) => '${e.wrong.id}:${e.correct}/${e.wrongCount}/${e.blankCount}',
        )
        .join(',');
    for (final (fast, slow) in <(SimilarityKey, SimilarityKey)>[
      (tabletSimilar, (a, b) => tabletSimilar(a, b)),
      (topicLevelSimilar, (a, b) => topicLevelSimilar(a, b)),
      (topicAndTypeSimilar, (a, b) => topicAndTypeSimilar(a, b)),
    ]) {
      expect(
        dump(computeWrongProgress(l, similar: fast)),
        dump(computeWrongProgress(l, similar: slow)),
      );
    }
  });

  test('performans: 2000 yanlış x 5000 kayıt makul sürede', () {
    var seed = 3;
    int rnd(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
    final vocab = [for (var i = 0; i < 400; i++) 'k$i'];
    final l = [
      for (var i = 0; i < 5000; i++)
        rec(
          i < 2000 ? w : (i % 2 == 0 ? c : w),
          rnd(365),
          id: 'p$i',
          topic: 'T${rnd(60)}',
          types: {'t${rnd(3)}'},
          text: i % 3 == 0
              ? List.generate(6, (_) => vocab[rnd(400)]).join(' ')
              : '',
        ),
    ];
    final sw = Stopwatch()..start();
    final r = computeWrongProgress(l);
    sw.stop();
    expect(r.length, greaterThanOrEqualTo(2000));
    expect(sw.elapsedMilliseconds, lessThan(3000));
  });

  group('TopicProgress.status: tüm W lerin benzerleri toplanır', () {
    LearnStatus topic(List<AttemptRecord> l) =>
        summarizeByTopic(computeWrongProgress(l, similar: topicLevelSimilar))
            .single
            .status;

    test('gelişiyor: toplam 3/5 doğru', () {
      final l = [
        rec(w, 0),
        rec(w, 0),
        rec(c, 1), rec(c, 2), rec(c, 3), rec(w, 4), rec(w, 5), // 3/5 her W için
      ];
      expect(topic(l), LearnStatus.improving);
    });

    test('yalnız veri yok: toplam < 3', () {
      expect(topic([rec(w, 0), rec(c, 1), rec(c, 2)]), LearnStatus.noData);
    });

    test('eşitlik: tam %50 gelişiyor, tam %80 öğrenilmiş', () {
      AttemptRecord row(int cN, int wN) => AttemptRecord(
        id: 'row$cN',
        at: _t0.add(const Duration(days: 1)),
        result: c,
        topicKey: 'T',
        correctN: cN,
        wrongN: wN,
      );
      expect(topic([rec(w, 0), row(2, 2)]), LearnStatus.improving); // 2/4
      expect(topic([rec(w, 0), row(4, 1)]), LearnStatus.learned); // 4/5
      expect(topic([rec(w, 0), row(1, 2)]), LearnStatus.struggling); // 1/3
    });
  });
}
