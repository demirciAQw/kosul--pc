import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

void main() {
  group('takvim', () {
    const ders = TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'Okul', gunler: haftaIci, baslangicDk: 8 * 60, bitisDk: 15 * 60);
    const uyku = TakvimKalemi(id: 'u', tur: TakvimTuru.uyku, baslik: 'Uyku', gunler: herGun, baslangicDk: 23 * 60, bitisDk: 7 * 60);
    const yurt = TakvimKalemi(id: 'y', tur: TakvimTuru.yurt, baslik: 'Yurt', gunler: herGun, baslangicDk: 18 * 60, bitisDk: 23 * 60);

    test('saat ve gün yardımcıları', () {
      expect(saatCoz('7:30'), 450);
      expect(saatCoz('07.30'), 450);
      expect(saatCoz('19'), 1140);
      expect(saatCoz('24:30'), isNull);
      expect(saatMetni(450), '07:30');
      expect(gunlerMetni(haftaIci), 'Hafta içi');
      expect(gunlerMetni(gunMaskesi([1, 3])), 'Pzt, Çar');
      expect(maskeGunleri(haftaSonu), [6, 7]);
    });

    test('gece yarısını geçen uyku dünden taşar; koç ders ve uykuda sessiz, yurtta değil', () {
      final pzt0230 = DateTime(2026, 12, 21, 2, 30); // Pazartesi
      expect(uyku.kapsar(pzt0230), isTrue);
      expect(uyku.sureDk, 8 * 60);
      expect(kocSessizMi(const [ders, uyku, yurt], DateTime(2026, 12, 21, 10)), isTrue);
      expect(kocSessizMi(const [ders, uyku, yurt], DateTime(2026, 12, 21, 19)), isFalse);
      expect(kocSessizMi(const [ders], DateTime(2026, 12, 26, 10)), isFalse); // Cumartesi
    });

    test('boş aralıklar sessiz kalemler arasından', () {
      final l = bosAraliklar(const [ders, uyku, yurt], DateTime(2026, 12, 21));
      expect(l, [(7 * 60, 8 * 60), (15 * 60, 23 * 60)]);
      expect(bosAraliklar(const [], DateTime(2026, 12, 21)), [(7 * 60, 23 * 60)]);
    });

    test('özet saat uydurmaz, boşsa söyler', () {
      expect(takvimOzeti(const []), contains('uydurma'));
      expect(takvimOzeti(const [ders]), contains('Ders: Okul, Hafta içi 08:00–15:00 [d]'));
    });
  });

  group('yapılacaklar', () {
    final simdi = DateTime(2026, 12, 22, 12);
    Yapilacak y(String id, {DateTime? son, YapilacakDurumu durum = YapilacakDurumu.acik}) =>
        Yapilacak(id: id, baslik: id, tur: YapilacakTuru.odev, durum: durum, createdAt: DateTime(2026, 12, 1), sonTarih: son);

    test('son tarih günü bitmeden gecikmiş sayılmaz', () {
      expect(y('a', son: DateTime(2026, 12, 22)).gecikmis(simdi), isFalse);
      expect(y('a', son: DateTime(2026, 12, 21)).gecikmis(simdi), isTrue);
      expect(y('a', son: DateTime(2026, 12, 21), durum: YapilacakDurumu.bitti).gecikmis(simdi), isFalse);
    });

    test('sıralama: geciken, tarihli, tarihsiz, biten', () {
      final l = yapilacakSirala([
        y('tarihsiz'),
        y('biten', durum: YapilacakDurumu.bitti),
        y('yarin', son: DateTime(2026, 12, 23)),
        y('geciken', son: DateTime(2026, 12, 20)),
      ], simdi);
      expect(l.map((e) => e.id), ['geciken', 'yarin', 'tarihsiz', 'biten']);
      expect(yapilacakOzeti(l, simdi), contains('GECİKTİ'));
      expect(yapilacakOzeti(l, simdi), isNot(contains('biten')));
    });
  });
}
