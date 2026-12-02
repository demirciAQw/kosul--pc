// "Bu hatayı öğrendim mi?" hesabı (docs/TABLET_PDF.md, bölüm I). Saf Dart.
// Tablet (soru düzeyi) ve telefon (konu düzeyi) aynı fonksiyondan geçer;
// yalnızca benzerlik anahtarı değişir.
import '../../../core/text/turkish_text.dart';

/// Öğrenme durumu.
enum LearnStatus {
  learned('Öğrenilmiş'),
  struggling('Hâlâ sorunlu'),
  improving('Gelişiyor'),
  noData('Henüz veri yok');

  const LearnStatus(this.label);

  /// Ekranda görünen Türkçe etiket.
  final String label;
}

/// Bir denemenin sonucu.
enum AttemptResult { correct, wrong, blank }

/// Tek bir çözülen soru (ya da telefonda tek bir konu/test satırı).
///
/// Telefon birikimli veri tutar: bir satır birden çok soruyu özetleyebilir
/// ([correctN]/[wrongN]/[blankN]). Varsayılan sayılar sonuca göre 1/0/0 (tablet:
/// tek soru). Bir satır W olunca TEK W sayılır (sayılar yalnız o satır SONRADAN
/// benzer olarak sayılırken toplanır).
class AttemptRecord {
  AttemptRecord({
    required this.id,
    required this.at,
    required this.result,
    this.topicKey,
    this.types = const <String>{},
    this.text = '',
    int? correctN,
    int? wrongN,
    int? blankN,
  }) : correctN = correctN ?? (result == AttemptResult.correct ? 1 : 0),
       wrongN = wrongN ?? (result == AttemptResult.wrong ? 1 : 0),
       blankN = blankN ?? (result == AttemptResult.blank ? 1 : 0);

  final String id;
  final DateTime at;
  final AttemptResult result;
  final String? topicKey;
  final Set<String> types;

  /// Soru metni; boş olabilir (telefonda doğru sorunun metni yoktur).
  final String text;

  /// Bu kaydın temsil ettiği doğru / yanlış / boş soru sayıları.
  final int correctN;
  final int wrongN;
  final int blankN;

  /// Kelime kümesi; kayıt başına bir kez hesaplanır.
  late final Set<String> words = _wordsOf(text);

  bool get isMiss => result != AttemptResult.correct;
}

/// Benzerlik anahtarı: iki kayıt benzer mi? Simetrik olmalı.
typedef SimilarityKey = bool Function(AttemptRecord a, AttemptRecord b);

/// Gelişim için gereken en az benzer kayıt sayısı.
const int kMinSimilarForVerdict = 3;

/// Metin yolunun işleyebilmesi için her iki metinde en az kelime sayısı
/// (kısa metinler tesadüfen benzer çıkar).
const int kMinTextWords = 4;

/// Telefon: yalnız konu eşit (konu boşsa benzer değil).
bool topicLevelSimilar(AttemptRecord a, AttemptRecord b) =>
    a.topicKey != null && a.topicKey == b.topicKey;

/// Aynı konu VE kesişen tür; taraflardan biri türsüzse yalnız konu.
bool topicAndTypeSimilar(AttemptRecord a, AttemptRecord b) {
  if (!topicLevelSimilar(a, b)) return false;
  if (a.types.isEmpty || b.types.isEmpty) return true;
  return a.types.any(b.types.contains);
}

/// Kelime kümesi (normalizeTr: küçük harf, Türkçe ı->i katlaması).
Set<String> _wordsOf(String s) =>
    normalizeTr(s).split(' ').where((w) => w.isNotEmpty).toSet();

/// İki kümenin (kesişim, birleşim) sayıları; küçük olanı gezer.
(int, int) _interUnion(Set<String> a, Set<String> b) {
  final small = a.length <= b.length ? a : b;
  final large = identical(small, a) ? b : a;
  var inter = 0;
  for (final w in small) {
    if (large.contains(w)) inter++;
  }
  return (inter, a.length + b.length - inter);
}

/// Kelime kümesi Jaccard benzerliği (normalizeTr ile); biri boşsa 0.
double textJaccard(String a, String b) {
  final sa = _wordsOf(a);
  final sb = _wordsOf(b);
  if (sa.isEmpty || sb.isEmpty) return 0;
  final (inter, union) = _interUnion(sa, sb);
  return inter / union;
}

/// Tablet: (1) konu + tür, ya da (2) iki metin de en az [kMinTextWords]
/// kelimeyse Jaccard >= 0,5.
bool tabletSimilar(AttemptRecord a, AttemptRecord b) {
  if (topicAndTypeSimilar(a, b)) return true;
  final sa = a.words, sb = b.words;
  if (sa.length < kMinTextWords || sb.length < kMinTextWords) return false;
  final lo = sa.length < sb.length ? sa.length : sb.length;
  final hi = sa.length < sb.length ? sb.length : sa.length;
  if (lo * 2 < hi) return false; // Jaccard <= lo/hi < 0,5
  final (inter, union) = _interUnion(sa, sb);
  // 2 * inter >= union  <=>  Jaccard >= 0,5 (kayan nokta sınırı yok).
  return inter * 2 >= union;
}

/// Bir yanlış/boş kaydın sonraki benzerlerle gelişimi.
class WrongProgress {
  const WrongProgress({
    required this.wrong,
    required this.correct,
    required this.wrongCount,
    required this.blankCount,
    required this.status,
  });

  /// Yanlış/boş yapılan kayıt (W).
  final AttemptRecord wrong;

  /// W'den sonraki benzerlerden doğru / yanlış / boş sayıları.
  final int correct;
  final int wrongCount;
  final int blankCount;
  final LearnStatus status;

  int get total => correct + wrongCount + blankCount;
}

/// Eşikler (tam sayı karşılaştırma): >=3 benzer; >=%80 doğru öğrenilmiş,
/// <%50 sorunlu, arası gelişiyor.
LearnStatus statusFor(int correct, int total) {
  if (total < kMinSimilarForVerdict) return LearnStatus.noData;
  if (correct * 5 >= total * 4) return LearnStatus.learned;
  if (correct * 2 < total) return LearnStatus.struggling;
  return LearnStatus.improving;
}

int _byTimeThenId(AttemptRecord a, AttemptRecord b) {
  final c = a.at.compareTo(b.at);
  return c != 0 ? c : a.id.compareTo(b.id);
}

/// [list] (zamana göre sıralı) içinde zamanı [t]'den SONRA olan ilk indeks.
int _firstAfter(List<AttemptRecord> list, DateTime t) {
  var lo = 0, hi = list.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (list[mid].at.isAfter(t)) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return lo;
}

/// Her yanlış/boş kayıt için gelişimi hesaplar (girdi sırasından bağımsız;
/// sonuç W'nin zamanına, sonra kimliğe göre sıralı). Yalnız W'den KESİN sonra
/// gelen kayıtlar sayılır (zaman süzgeci; aynı an sayılmaz).
///
/// Hız: kayıtlar bir kez sıralanır, W'den sonrası ikili aramayla başlar. Varsayılan
/// anahtarlarda ([topicLevelSimilar], [topicAndTypeSimilar], [tabletSimilar])
/// adaylar konu kovasından (tablet için ek olarak yeterli metni olanlardan)
/// alınır; özel [similar] verilirse tüm sonraki kayıtlar taranır.
///
/// [forceMiss]: sonucu "doğru" olsa bile W sayılacak kayıt kimlikleri (kart sonradan yanlışa
/// çevrilmişse ilk işaretleme satırı gibi); bu kayıtlar "sonraki benzer" olarak yine kendi
/// sonucuyla sayılır.
List<WrongProgress> computeWrongProgress(
  Iterable<AttemptRecord> records, {
  SimilarityKey similar = tabletSimilar,
  Set<String> forceMiss = const <String>{},
}) {
  final sorted = records.toList()..sort(_byTimeThenId);
  final byTopic = <String, List<AttemptRecord>>{};
  final texty = <AttemptRecord>[];
  final isTablet = similar == tabletSimilar;
  final useTopic =
      isTablet ||
      similar == topicLevelSimilar ||
      similar == topicAndTypeSimilar;
  if (useTopic) {
    for (final r in sorted) {
      final k = r.topicKey;
      if (k != null) byTopic.putIfAbsent(k, () => <AttemptRecord>[]).add(r);
      if (isTablet && r.words.length >= kMinTextWords) texty.add(r);
    }
  }
  final out = <WrongProgress>[];
  for (final w in sorted) {
    if (!w.isMiss && !forceMiss.contains(w.id)) continue;
    var c = 0, x = 0, b = 0;
    void visit(List<AttemptRecord> list, {String? skipTopic}) {
      for (var i = _firstAfter(list, w.at); i < list.length; i++) {
        final r = list[i];
        if (skipTopic != null && r.topicKey == skipTopic) continue;
        if (!similar(w, r)) continue;
        c += r.correctN;
        x += r.wrongN;
        b += r.blankN;
      }
    }

    if (!useTopic) {
      visit(sorted);
    } else {
      final k = w.topicKey;
      if (k != null) visit(byTopic[k] ?? const <AttemptRecord>[]);
      // Konu kovası tabletSimilar'ın metin yolunu da kapsar; metin kovasında
      // aynı konuyu tekrar sayma.
      if (isTablet && w.words.length >= kMinTextWords) {
        visit(texty, skipTopic: k);
      }
    }
    out.add(
      WrongProgress(
        wrong: w,
        correct: c,
        wrongCount: x,
        blankCount: b,
        status: statusFor(c, c + x + b),
      ),
    );
  }
  return out;
}

/// Bir konunun özeti: yanlışların durum dağılımı ve genel durum.
///
/// Genel durum [status]: konudaki TÜM yanlışların sonraki benzerleri toplanır
/// ([sumCorrect]/[sumTotal]) ve aynı eşiklerle [statusFor] uygulanır. Aynı
/// sonraki kayıt birden çok W'nin benzeri olabilir; her W için ayrı sayılır.
class TopicProgress {
  const TopicProgress({
    required this.topicKey,
    required this.wrongTotal,
    required this.learned,
    required this.struggling,
    required this.improving,
    required this.noData,
    required this.sumCorrect,
    required this.sumTotal,
  });

  final String topicKey;
  final int wrongTotal;
  final int learned;
  final int struggling;
  final int improving;
  final int noData;

  /// Konudaki tüm W'lerin sonraki benzerlerinden doğru / toplam.
  final int sumCorrect;
  final int sumTotal;

  LearnStatus get status => statusFor(sumCorrect, sumTotal);
}

/// Konu bazında özet (konusuz kayıtlar atlanır); konu anahtarına göre sıralı.
List<TopicProgress> summarizeByTopic(Iterable<WrongProgress> progress) {
  final map = <String, List<WrongProgress>>{};
  for (final p in progress) {
    final k = p.wrong.topicKey;
    if (k == null) continue;
    map.putIfAbsent(k, () => <WrongProgress>[]).add(p);
  }
  int n(List<WrongProgress> l, LearnStatus s) =>
      l.where((p) => p.status == s).length;
  final keys = map.keys.toList()..sort();
  return [
    for (final k in keys)
      TopicProgress(
        topicKey: k,
        wrongTotal: map[k]!.length,
        learned: n(map[k]!, LearnStatus.learned),
        struggling: n(map[k]!, LearnStatus.struggling),
        improving: n(map[k]!, LearnStatus.improving),
        noData: n(map[k]!, LearnStatus.noData),
        sumCorrect: map[k]!.fold(0, (a, p) => a + p.correct),
        sumTotal: map[k]!.fold(0, (a, p) => a + p.total),
      ),
  ];
}
