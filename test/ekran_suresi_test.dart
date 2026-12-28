import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/ekran/domain/ekran_suresi.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';

void main() {
  const etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: herGun, baslangicDk: 19 * 60, bitisDk: 21 * 60);

  test('dünün etüdü tam, bugünün başlamış etüdü şimdiye kadar ölçülür', () {
    final simdi = DateTime(2026, 12, 22, 20, 0);
    final l = olcumAraliklari(takvim: const [etut], oturumlar: const [], simdi: simdi);
    expect(l, hasLength(2));
    expect(l[0].bas, DateTime(2026, 12, 21, 19));
    expect(l[0].bit, DateTime(2026, 12, 21, 21));
    expect(l[1].bas, DateTime(2026, 12, 22, 19));
    expect(l[1].bit, simdi);
    expect(l[1].id, startsWith('etut:'));
  });

  test('başlamamış etüt ve 5 dakikadan kısa oturum ölçülmez', () {
    final simdi = DateTime(2026, 12, 22, 18, 0);
    final l = olcumAraliklari(
      takvim: const [etut],
      oturumlar: [(DateTime(2026, 12, 22, 17), DateTime(2026, 12, 22, 17, 3)), (DateTime(2026, 12, 22, 15), DateTime(2026, 12, 22, 16))],
      simdi: simdi,
    );
    expect(l.map((a) => a.baglam), ['etut', 'oturum']);
  });

  test('özet: en yeni önce, ilk üç uygulama', () {
    final o = EkranOlcumu(
      id: 'x',
      bas: DateTime(2026, 12, 22, 19),
      bit: DateTime(2026, 12, 22, 21),
      toplamDk: 40,
      uygulamalar: const [UygulamaSuresi(ad: 'Instagram', dk: 25), UygulamaSuresi(ad: 'YouTube', dk: 10), UygulamaSuresi(ad: 'WhatsApp', dk: 4), UygulamaSuresi(ad: 'Saat', dk: 1)],
      baglam: 'etut',
    );
    final s = ekranOzeti([o], simdi: DateTime(2026, 12, 22, 22));
    expect(s, contains('Etüt 22.12 19:00–21:00 (120 dk): telefonda 40 dk'));
    expect(s, contains('Instagram 25 dk'));
    expect(s, isNot(contains('Saat 1 dk')));
    expect(ekranOzeti(const [], simdi: DateTime(2026, 12, 22)), '');
  });

  test('gün toplamı: bugün şimdiye kadar, geçmişten yalnız eksik olan ölçülür', () {
    final simdi = DateTime(2026, 12, 27, 11, 46);
    final ilk = gunAraliklari(simdi: simdi, olculen: const {});
    expect(ilk, hasLength(olculenGecmisGun + 1));
    expect((ilk.last.bas, ilk.last.bit, ilk.last.baglam), (DateTime(2026, 12, 27), simdi, 'gun'));
    expect((ilk.first.bas, ilk.first.bit), (DateTime(2026, 12, 24), DateTime(2026, 12, 25)));
    // Dün tam ölçüldüyse yeniden okunmaz; öğlene kadar ölçüldüyse okunur. Bugün hep okunur.
    final dun = ilk[ilk.length - 2];
    expect(gunAraliklari(simdi: simdi, olculen: {dun.id: dun.bit}), hasLength(olculenGecmisGun));
    expect(gunAraliklari(simdi: simdi, olculen: {dun.id: DateTime(2026, 12, 26, 12), ilk.last.id: simdi}), hasLength(olculenGecmisGun + 1));
  });

  test('özet: günler önce, uygulama uygulama; süren gün saatiyle', () {
    EkranOlcumu gun(DateTime bas, DateTime bit, int dk) => EkranOlcumu(
        id: '$bas', bas: bas, bit: bit, toplamDk: dk, baglam: 'gun', uygulamalar: const [UygulamaSuresi(ad: 'Instagram', dk: 75), UygulamaSuresi(ad: 'YouTube', dk: 20)]);
    final s = ekranOzeti([
      gun(DateTime(2026, 12, 26), DateTime(2026, 12, 27), 240),
      gun(DateTime(2026, 12, 27), DateTime(2026, 12, 27, 11, 46), 112),
      EkranOlcumu(id: 'e', bas: DateTime(2026, 12, 26, 19), bit: DateTime(2026, 12, 26, 20), toplamDk: 12, uygulamalar: const [], baglam: 'etut'),
      gun(DateTime(2026, 12, 22), DateTime(2026, 12, 22, 14), 60),
    ], simdi: DateTime(2026, 12, 27, 12));
    expect(s.split('\n'), [
      'Gün toplamı ve en çok kullanılan uygulamalar (Koçum ve ana ekran hariç):',
      '- 27.12 (00:00–11:46, gün sürüyor): 1 sa 52 dk; Instagram 1 sa 15 dk, YouTube 20 dk',
      '- 26.12: 4 sa; Instagram 1 sa 15 dk, YouTube 20 dk',
      'Etüt ve oturum sırasında:',
      '- Etüt 26.12 19:00–20:00 (60 dk): telefonda 12 dk',
    ]);
    // Eski günler tek tek değil, ortalama olarak gider.
    expect(
        ekranOzeti([
          for (var g = 23; g < 27; g++) gun(DateTime(2026, 12, g), DateTime(2026, 12, g + 1), 60 * (g - 22)),
        ], simdi: DateTime(2026, 12, 27, 12)),
        contains('- önceki 4 günün ortalaması: 2 sa 30 dk'));
  });
}
