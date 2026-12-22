import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_cesidi.dart';

void main() {
  const metinler = ['Bugün 3 saat çalıştın, nasıl geçti?', 'Yatma saatin geldi, yarın devam ederiz.'];

  test('geçerli çeşitler alınır; sayısı değişen, soru olmaktan çıkan ve uzun olan atılır', () {
    final m = kocMesajCesitAyristir(
      'Tabii: {"1": "3 saatlik çalışman nasıldı?", "2": "Uyku vakti; yarın kaldığın yerden."}',
      metinler,
    );
    expect(m, {metinler[0]: '3 saatlik çalışman nasıldı?', metinler[1]: 'Uyku vakti; yarın kaldığın yerden.'});
    expect(kocMesajCesitAyristir('{"1": "4 saatlik çalışman nasıldı?"}', metinler), isEmpty);
    expect(kocMesajCesitAyristir('{"1": "3 saat çalıştın."}', metinler), isEmpty);
    expect(kocMesajCesitAyristir('{"2": "${'a' * 130}"}', metinler), isEmpty);
    expect(kocMesajCesitAyristir('JSON yok', metinler), isEmpty);
  });

  test('kullanıcı metni numaralı; saklama gidiş dönüş', () {
    final t = kocMesajCesitKullaniciMetni(metinler, const ['Eski mesaj']);
    expect(t, contains('1. ${metinler[0]}'));
    expect(t, contains('- Eski mesaj'));
    final z = DateTime(2026, 12, 22, 9);
    final o = kocMesajCesitOku(kocMesajCesitYaz(z, {'a': 'b'}));
    expect(o.zaman, z);
    expect(o.cesit, {'a': 'b'});
    expect(kocMesajCesitOku('bozuk').cesit, isEmpty);
  });
}
