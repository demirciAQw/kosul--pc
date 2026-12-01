/// Türkçe'ye duyarlı metin normalizasyonu ve bulanık benzerlik ölçümü.
/// Kitap konu adlarını MEB ağacıyla eşleştirmek ve aramada kullanılır.
library;

const _fold = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', 'â': 'a', 'î': 'i', 'û': 'u'};
final _nonAlnum = RegExp(r'[^a-z0-9]+');

/// "YAŞ PROBLEMLERİ" → "yas problemleri", "Kâr-Zarar" → "kar zarar"
///
/// Dart'ın `toLowerCase()`'i yerel ayardan bağımsızdır: 'İ' → 'i̇' (noktalı
/// birleşik karakter) üretir. Bu yüzden 'İ' ve 'I' önce elle çevrilir.
String normalizeTr(String input) {
  final lowered = input.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
  final buffer = StringBuffer();
  for (final ch in lowered.split('')) {
    buffer.write(_fold[ch] ?? ch);
  }
  return buffer.toString().replaceAll(_nonAlnum, ' ').trim();
}

/// Karakter ikilileri; Türkçe'nin ek yapısına ("problemi" / "problemleri")
/// kelime bazlı karşılaştırmadan çok daha toleranslıdır.
Set<String> bigramsOf(String normalized) {
  final s = ' $normalized ';
  return {for (var i = 0; i < s.length - 1; i++) s.substring(i, i + 2)};
}

/// Sørensen–Dice katsayısı: 0 (hiç benzemez) … 1 (aynı).
double diceCoefficient(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final (small, large) = a.length <= b.length ? (a, b) : (b, a);
  final common = small.where(large.contains).length;
  return 2 * common / (a.length + b.length);
}

/// Türkçe küçük harf: "İşlem hatası" → "işlem hatası" (noktasız/noktalı i doğru).
String lowerTr(String input) => input.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// "DOĞRUSAL FONKSİYONLARLA DENKLE..." → "Doğrusal Fonksiyonlarla Denkle..."
/// Bağlaçlar ("ve", "ile") küçük kalır.
String titleCaseTr(String input) {
  const small = {'ve', 'ile', 'veya', 'ya', 'da', 'de'};
  final words = lowerTr(input).split(' ');
  return [
    for (var i = 0; i < words.length; i++)
      if (words[i].isEmpty || (i > 0 && small.contains(words[i])))
        words[i]
      else
        _upperFirstTr(words[i]),
  ].join(' ');
}

String _upperFirstTr(String w) {
  final first = w[0];
  final up = first == 'i' ? 'İ' : (first == 'ı' ? 'I' : first.toUpperCase());
  return up + w.substring(1);
}

const _alphabetTr = 'abcçdefgğhıijklmnoöprsştuüvyz';

int _rankTr(int unit) {
  final i = _alphabetTr.indexOf(String.fromCharCode(unit));
  // Alfabe dışı (rakam, boşluk, q/w/x...) harflerden önce, kod sırasıyla.
  return i < 0 ? unit : 0x10000 + i;
}

/// Türkçe sözlük sırası: abcçdefgğhıijklmnoöprsştuüvyz. [lowerTr] sonrası harf harf karşılaştırır
/// ('ç' c'den sonra, 'ı' i'den ÖNCE); kısa önek önce gelir; eşitse ham dizgeye göre (kararlı).
int compareTr(String a, String b) {
  final x = lowerTr(a).codeUnits, y = lowerTr(b).codeUnits;
  final n = x.length < y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final c = _rankTr(x[i]).compareTo(_rankTr(y[i]));
    if (c != 0) return c;
  }
  final c = x.length.compareTo(y.length);
  return c != 0 ? c : a.compareTo(b);
}
