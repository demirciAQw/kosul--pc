import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/nobet/data/anlasma_deposu.dart';
import 'package:kocum/features/nobet/domain/anlasma.dart';
import 'package:kocum/features/nobet/domain/nobet.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

/// Pazartesi.
final _gun = DateTime(2026, 11, 30);
DateTime _s(int gun, int saat, [int dk = 0]) => DateTime(2026, 11, 30 + gun, saat, dk);
const _acik = NobetAyari(acik: true);
const _okul = TakvimKalemi(id: 'o', tur: TakvimTuru.ders, baslik: 'Matematik', gunler: 31, baslangicDk: 510, bitisDk: 900);

Yapilacak _odev(String id, DateTime? son, {YapilacakTuru tur = YapilacakTuru.odev, YapilacakDurumu durum = YapilacakDurumu.acik}) =>
    Yapilacak(id: id, baslik: 'Ödev $id', tur: tur, durum: durum, createdAt: _gun, sonTarih: son);

List<(DateTime, DateTime)> _p({NobetAyari ayar = _acik, KocMesajAyarlari mesaj = const KocMesajAyarlari(), List<TakvimKalemi> takvim = const [_okul], List<OturumPlani> planlar = const [], List<Yapilacak> isler = const [], DateTime? simdi, int gun = 1}) =>
    [for (final p in nobetPencereleri(ayar: ayar, mesaj: mesaj, takvim: takvim, planlar: planlar, yapilacaklar: isler, simdi: simdi ?? _s(0, 6), gunSayisi: gun)) (p.bas, p.bit)];

void main() {
  group('ödev', () {
    test('okuldan bir saat sonra başlar, sessiz saatte biter; yalnız bugün ve yarın teslim edilen ödev', () {
      expect(_p(isler: [_odev('a', _s(1, 0))]), [(_s(0, 16), _s(0, 23, 30))]);
      expect(_p(isler: [_odev('a', _s(0, 0))]), hasLength(1));
      expect(_p(isler: [_odev('a', _s(2, 0))]), isEmpty);
      expect(_p(isler: [_odev('a', _s(-1, 0))]), isEmpty, reason: 'geçmiş ödev sonsuza kadar uyarmaz');
      expect(_p(isler: [_odev('a', null)]), isEmpty);
      expect(_p(isler: [_odev('a', _s(1, 0), tur: YapilacakTuru.gorev)]), isEmpty);
    });

    test('işaretlenince hemen biter; biri kalırsa sürer', () {
      expect(_p(isler: [_odev('a', _s(1, 0), durum: YapilacakDurumu.bitti)]), isEmpty);
      expect(_p(isler: [_odev('a', _s(1, 0), durum: YapilacakDurumu.bitti), _odev('b', _s(1, 0))]), hasLength(1));
      expect(_p(ayar: const NobetAyari(), isler: [_odev('a', _s(1, 0))]), isEmpty);
      expect(_p(ayar: _acik.copyWith(odev: false), isler: [_odev('a', _s(1, 0))]), isEmpty);
    });

    test('DYK sonrası beklenir; akşam dersinde ve yemekte susar; yatma saatinde biter', () {
      const dyk = TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'DYK Fizik', gunler: 1, baslangicDk: 930, bitisDk: 1020);
      const yemek = TakvimKalemi(id: 'y', tur: TakvimTuru.yemek, baslik: 'Akşam yemeği', gunler: 127, baslangicDk: 1140, bitisDk: 1170);
      expect(_p(takvim: const [_okul, dyk, yemek], mesaj: const KocMesajAyarlari(yatma: 22 * 60), isler: [_odev('a', _s(1, 0))]), [(_s(0, 18), _s(0, 19)), (_s(0, 19, 30), _s(0, 22))]);
    });

    test('hafta sonu 12:00\'de başlar; sonraki günler de kurulur', () {
      final l = _p(isler: [_odev('a', _s(6, 0))], simdi: _s(4, 12), gun: 3);
      expect(l, [(_s(5, 12), _s(5, 23, 30)), (_s(6, 12), _s(6, 23, 30))]);
    });
  });

  test('çalışma saati: etüt süresince; tamamlanınca durur; ödev penceresi üstüne binmez', () {
    const etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Etüt 1', gunler: 127, baslangicDk: 19 * 60, bitisDk: 20 * 60);
    expect(_p(takvim: const [_okul, etut]), [(_s(0, 19), _s(0, 20))]);
    expect(_p(takvim: const [_okul, etut], planlar: const [OturumPlani(id: 'p', gun: '2026-11-30', baslangicDk: 1140, bitisDk: 1200, takvimId: 'e', durum: PlanDurumu.tamam)]), isEmpty);
    expect(_p(takvim: const [_okul, etut], isler: [_odev('a', _s(1, 0))]), [(_s(0, 16), _s(0, 19)), (_s(0, 19), _s(0, 20)), (_s(0, 20), _s(0, 23, 30))]);
  });

  test('uygulama engeli: nöbet kapalıyken de çalışma saatinde; okul dersi yalnız istenirse ve uyarısız', () {
    const etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Etüt 1', gunler: 127, baslangicDk: 19 * 60, bitisDk: 20 * 60);
    List<NobetPenceresi> p(NobetAyari a, {List<Yapilacak> isler = const [], List<OturumPlani> planlar = const []}) =>
        nobetPencereleri(ayar: a, mesaj: const KocMesajAyarlari(), takvim: const [_okul, etut], planlar: planlar, yapilacaklar: isler, simdi: _s(0, 6), gunSayisi: 1);
    const secili = NobetAyari(engelli: {'com.instagram.android': 'Instagram'});
    var l = p(secili);
    expect([for (final x in l) (x.bas, x.uyar, x.engel)], [(_s(0, 19), false, true)]);
    l = p(secili.copyWith(engelDers: true));
    expect([for (final x in l) (x.bas, x.bit, x.uyar, x.engel)], [(_s(0, 8, 30), _s(0, 15), false, true), (_s(0, 19), _s(0, 20), false, true)]);
    // Nöbet açıkken aynı pencere hem uyarır hem engeller; ödev penceresi engellemez.
    l = p(secili.copyWith(acik: true), isler: [_odev('a', _s(1, 0))]);
    expect([for (final x in l) (x.bas, x.uyar, x.engel)], [(_s(0, 16), true, false), (_s(0, 19), true, true), (_s(0, 20), true, false)]);
    // "Tamamladım" denince engel de kalkar; seçim boşsa engel yok.
    expect(p(secili, planlar: const [OturumPlani(id: 'p', gun: '2026-11-30', baslangicDk: 1140, bitisDk: 1200, takvimId: 'e', durum: PlanDurumu.tamam)]), isEmpty);
    expect(p(const NobetAyari(engelDers: true)), isEmpty);
    final a = NobetAyari.coz(secili.copyWith(engelDers: true, titresim: false).toJson());
    expect(a.engelli, {'com.instagram.android': 'Instagram'});
    expect((a.engelDers, a.titresim, a.acik), (true, false, false));
  });

  test('susturma, uyku ve gece: nöbet yok', () {
    expect(_p(isler: [_odev('a', _s(1, 0))], mesaj: KocMesajAyarlari(susBitis: _s(3, 0))), isEmpty);
    const gece = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Gece', gunler: 127, baslangicDk: 23 * 60, bitisDk: 60);
    expect(_p(takvim: const [_okul, gece]), [(_s(0, 23), _s(0, 23, 30))]);
  });

  test('ayar: yazılıp okunur; bozuksa kapalı', () {
    final a = NobetAyari.coz(const NobetAyari(acik: true, flas: false, izinli: {'com.x': 'X'}).toJson());
    expect((a.acik, a.flas, a.calisma), (true, false, true));
    expect(a.izinli, {'com.x': 'X'});
    expect(NobetAyari.coz('bozuk').acik, isFalse);
    expect(NobetAyari.coz(null).acik, isFalse);
  });

  test('anlaşma: teklif el sıkışınca geçerli; tek teklif; reddedilen kalmaz; koça özet', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final d = AnlasmaDeposu(db, clock: () => _s(0, 17));
    await d.teklifEt('Haftada 200 soru');
    final id = await d.teklifEt('  Haftada   300 soru ', bitis: '2026-12-06');
    var l = await d.hepsi();
    expect((l.single.metin, l.single.durum), ('Haftada 300 soru', AnlasmaDurumu.teklif));
    expect(anlasmaOzeti(l, _s(0, 18)), contains('TEKLİF'));
    await d.reddet(id);
    expect(await d.hepsi(), isEmpty);
    final id2 = await d.teklifEt('Haftada 300 soru', bitis: '2026-12-06');
    await d.elSikis(id2);
    await d.reddet(id2);
    l = await d.hepsi();
    expect(anlasmaOzeti(l, _s(0, 18)), '- [$id2] Haftada 300 soru (el sıkışıldı 2026-11-30, son 2026-12-06)');
    expect(anlasmaOzeti(l, _s(9, 18)), '');
    await d.bitir(id2);
    expect(anlasmaOzeti(await d.hepsi(), _s(0, 18)), '');
    expect(() => d.teklifEt(' '), throwsArgumentError);

    expect(await d.ilkSoruldu(), isFalse);
    await d.ilkCevap(true);
    expect(await d.ilkSoruldu(), isTrue);
    expect(anlasmaOzeti(await d.hepsi(), _s(0, 18)), contains(ilkAnlasmaMetni));
  });
}
