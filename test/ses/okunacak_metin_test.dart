import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/ses/domain/okunacak_metin.dart';
import 'package:kocum/features/ses/ses_motoru.dart';

void main() {
  test('biçim, bağlantı, tablo ve emoji okunmaz; matematik sözle söylenir', () {
    final l = okunacakCumleler('**Türev** ile başla 👍. x² + 3 = 7 olur.\n\n- 2. soruyu çöz\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\nBak: https://ornek.com/a?b=1');
    expect(l.first, 'Türev ile başla.');
    final hepsi = l.join(' ');
    expect(hepsi, contains('x kare artı 3 eşittir 7'));
    expect(hepsi, contains('2. soruyu çöz'));
    expect(hepsi, contains('Tabloyu sohbete yazdım.'));
    expect(hepsi, isNot(matches(RegExp(r'https|\*|\||👍'))));
  });

  test('kayıt bölümü okunmaz', () {
    expect(okunacakCumleler('Yazdım. Sırada fizik var.\n<kayit>\n{"a":"gizli"}\n</kayit>'), ['Yazdım.', 'Sırada fizik var.']);
  });

  test('cevap akarken liste yalnız sonuna eklenerek büyür ve sonunda tamamlanır', () {
    const tam = 'Aferin, 3.5 netlik artış güzel. Şimdi 10 soru çöz! Sonra bana 2. testi anlat. Örn. limit sorusu.\n<kayit>{"a":1}</kayit>';
    var once = const <String>[];
    for (var i = 1; i <= tam.length; i++) {
      final l = okunacakCumleler(tam.substring(0, i), suruyor: true);
      expect(l.length, greaterThanOrEqualTo(once.length), reason: tam.substring(0, i));
      expect(l.sublist(0, once.length), once, reason: tam.substring(0, i));
      once = l;
    }
    final son = okunacakCumleler(tam);
    expect(son.sublist(0, once.length), once);
    expect(son.first, 'Aferin, 3.5 netlik artış güzel.');
  });

  test('Android hata kodları', () {
    expect([7, 6, 2, 9, 12, 5].map(SesHatasi.kod), [SesHatasi.bos, SesHatasi.bos, SesHatasi.ag, SesHatasi.izin, SesHatasi.dil, SesHatasi.diger]);
  });
}
