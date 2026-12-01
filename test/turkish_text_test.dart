import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/text/turkish_text.dart';

void main() {
  group('compareTr', () {
    test('ayırt edici harfler: o<ö, c<ç, ı<i', () {
      expect(compareTr('Oran', 'Ölçme'), lessThan(0));
      expect(compareTr('Cisim', 'Çember'), lessThan(0));
      expect(compareTr('Işık', 'İç açı'), lessThan(0));
      expect(compareTr('İç açı', 'Işık'), greaterThan(0));
    });

    test('tam alfabe sırası', () {
      const sirali = ['a', 'b', 'c', 'ç', 'd', 'e', 'f', 'g', 'ğ', 'h', 'ı', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'ö', 'p', 'r', 's', 'ş', 't', 'u', 'ü', 'v', 'y', 'z'];
      final karisik = sirali.reversed.toList()..sort(compareTr);
      expect(karisik, sirali);
    });

    test('büyük/küçük fark etmez, önek önce, eşitlikte ham dizge', () {
      expect(compareTr('IŞIK', 'ışık'), isNot(0)); // ham dizge ayırır
      expect(compareTr('ışık', 'Işık'), greaterThan(0));
      expect(compareTr('Ara', 'Arama'), lessThan(0));
      expect(compareTr('x', 'x'), 0);
    });
  });
}
