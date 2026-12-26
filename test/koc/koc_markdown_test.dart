import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/koc/domain/koc_markdown.dart';

void main() {
  test('satır içi biçimler', () {
    expect(mdSatir('a **kalın** *eğik* `kod` ~~çizili~~'), const [
      MdParca('a '),
      MdParca('kalın', kalin: true),
      MdParca(' '),
      MdParca('eğik', italik: true),
      MdParca(' '),
      MdParca('kod', kod: true),
      MdParca(' '),
      MdParca('çizili', cizili: true),
    ]);
    expect(mdSatir('**kalın *iç* son**'), const [MdParca('kalın ', kalin: true), MdParca('iç', kalin: true, italik: true), MdParca(' son', kalin: true)]);
    expect(mdSatir('[site](https://ornek.com/a)'), const [MdParca('site', baglanti: 'https://ornek.com/a')]);
  });

  test('yarım ve yanlış biçim düz yazı kalır', () {
    for (final s in ['**yarım', '3 * 4 * 5 = 60', 'ders_adi_yaz', r'5$ ile 10$ arası', '[x](javascript:alert)', 'a ** b ** c']) {
      expect(mdSatir(s), [MdParca(s)], reason: s);
    }
    expect(mdSatir(r'\*yıldız\*'), const [MdParca('*yıldız*')]);
  });

  test('bloklar: başlık, liste, alıntı, kod, tablo, çizgi', () {
    final b = mdCoz('# Başlık\nilk satır\nikinci satır\n\n- a\n  - b\n1. bir\n- [x] bitti\n> alıntı\n\n---\n```dart\n**kod**\n```\n| Ders | Net |\n|---|:-:|\n| Mat | **30** |\n| Fen |\n');
    expect(b.map((x) => x.runtimeType).toList(), [MdBaslik, MdParagraf, MdMadde, MdMadde, MdMadde, MdMadde, MdAlinti, MdCizgi, MdKod, MdTablo]);
    expect((b[1] as MdParagraf).parcalar.single.metin, 'ilk satır\nikinci satır');
    expect([for (final m in b.whereType<MdMadde>()) (m.girinti, m.isaret)], [(0, '•'), (1, '•'), (0, '1.'), (0, '☑')]);
    expect((b[8] as MdKod).metin, '**kod**');
    final t = b[9] as MdTablo;
    expect([t.basliklar.length, t.satirlar.length, t.satirlar[1].length], [2, 2, 2]);
    expect(t.satirlar[0][1], const [MdParca('30', kalin: true)]);
  });

  test('akarken her ara durum hatasız çözülür', () {
    const s = '## Çözüm\n1. **Adım** \$x^2\$ ve `a`\n```\nkod\n```\n| a | b |\n|--|--|\n| 1 | 2 |\n> son \\(\\frac{1}{2}\\)';
    for (var i = 0; i <= s.length; i++) {
      mdCoz(s.substring(0, i));
    }
    expect(mdCoz('```\nkapanmamış'), hasLength(1));
  });

  test('LaTeX okunur yazıya döner', () {
    expect(latexDuz(r'\frac{a+1}{2}'), '(a+1)/2');
    expect(latexDuz(r'x^{2}+x_1 \leq \sqrt{3}'), 'x²+x₁ ≤ √3');
    expect(latexDuz(r'\frac{\sqrt{b^2-4ac}}{2a}'), '(√(b²-4ac))/2a');
    expect(latexDuz(r'\lim_{x \to 0} \sin 30^\circ'), 'lim_(x → 0) sin 30°');
    expect(latexDuz(r'\text{hız} = 5\,m/s'), 'hız = 5 m/s');
    expect(mdDuz(r'Sonuç $x^2=4$ ve $$\int f$$'), 'Sonuç x²=4 ve ∫ f');
  });

  test('düz yazı: paylaşma ve önizleme', () {
    expect(mdDuz('## Plan\n- **Fizik** 20 soru\n- Kimya'), 'Plan\n• Fizik 20 soru\n• Kimya');
  });
}
