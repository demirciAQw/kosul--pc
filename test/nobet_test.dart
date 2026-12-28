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
/// Odak modu kapalı: nöbetin kendi pencereleri.
const _acik = NobetAyari(acik: true, odak: false);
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

  group('odak modu', () {
    const secili = NobetAyari(engelli: {'com.instagram.android': 'Instagram'});
    // Uydurma program: hafta içi iki ders, cuma öğleden sonrası başka saatte; akşam etüdü ve DYK.
    const takvim = [
      TakvimKalemi(id: '1', tur: TakvimTuru.ders, baslik: 'Matematik', gunler: haftaIci, baslangicDk: 9 * 60, bitisDk: 9 * 60 + 40),
      TakvimKalemi(id: '2', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: 15, baslangicDk: 12 * 60 + 45, bitisDk: 13 * 60 + 25),
      TakvimKalemi(id: '3', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: 16, baslangicDk: 13 * 60 + 5, bitisDk: 13 * 60 + 45),
      TakvimKalemi(id: '4', tur: TakvimTuru.ders, baslik: 'DYK Kimya', gunler: 34, baslangicDk: 16 * 60, bitisDk: 17 * 60),
      TakvimKalemi(id: '5', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: haftaIci, baslangicDk: 19 * 60, bitisDk: 20 * 60),
      TakvimKalemi(id: '6', tur: TakvimTuru.uyku, baslik: 'Uyku', gunler: herGun, baslangicDk: 23 * 60, bitisDk: 8 * 60 + 15),
    ];
    List<NobetPenceresi> p(NobetAyari a, DateTime simdi, {List<TakvimKalemi> t = takvim, List<Yapilacak> isler = const [], List<OturumPlani> planlar = const [], KocMesajAyarlari mesaj = const KocMesajAyarlari(), int gun = 1}) =>
        nobetPencereleri(ayar: a, mesaj: mesaj, takvim: t, planlar: planlar, yapilacaklar: isler, simdi: simdi, gunSayisi: gun);
    List<(DateTime, DateTime)> aralik(List<NobetPenceresi> l) => [for (final x in l) (x.bas, x.bit)];

    test('ders, etüt ve DYK saatinde kendi açılır; teneffüs boş; cumanın saati ayrı', () {
      final sali = p(secili, _s(1, 6));
      expect(aralik(sali), [(_s(1, 9), _s(1, 9, 40)), (_s(1, 12, 45), _s(1, 13, 25)), (_s(1, 16), _s(1, 17)), (_s(1, 19), _s(1, 20))]);
      expect(sali.every((x) => x.engel && !x.uyar), isTrue);
      expect(sali.first.metin, 'Matematik, 09:00–09:40');
      expect(aralik(p(secili, _s(4, 6))), [(_s(4, 9), _s(4, 9, 40)), (_s(4, 13, 5), _s(4, 13, 45)), (_s(4, 19), _s(4, 20))]);
    });

    test('hafta sonu uyanınca başlar, 12:00\'de biter; DYK ayrıca; saat seçilebilir, kapatılabilir', () {
      expect(aralik(p(secili, _s(5, 6))), [(_s(5, 8, 15), _s(5, 12)), (_s(5, 16), _s(5, 17))]);
      expect(aralik(p(secili, _s(6, 6))), [(_s(6, 8, 15), _s(6, 12))]);
      expect(aralik(p(secili, _s(6, 6), t: const [])), [(_s(6, 7), _s(6, 12))]);
      expect(aralik(p(secili.copyWith(haftaSonuBas: 10 * 60), _s(6, 6))), [(_s(6, 10), _s(6, 12))]);
      expect(p(secili.copyWith(haftaSonu: false), _s(6, 6)), isEmpty);
      // Hafta sonu sabahındaki ders iki pencere yapmaz.
      const ders = TakvimKalemi(id: '7', tur: TakvimTuru.ders, baslik: 'DYK', gunler: 32, baslangicDk: 9 * 60, bitisDk: 13 * 60);
      expect(aralik(p(secili, _s(5, 6), t: const [ders])), [(_s(5, 7), _s(5, 9)), (_s(5, 9), _s(5, 13))]);
    });

    test('bu saatlerde nöbet uyarmaz; ödev nöbeti ve kararlaştırılan saat uyarmayı sürdürür', () {
      const t = [
        TakvimKalemi(id: '1', tur: TakvimTuru.ders, baslik: 'Dersler', gunler: haftaIci, baslangicDk: 9 * 60, bitisDk: 13 * 60 + 25),
        TakvimKalemi(id: '5', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: haftaIci, baslangicDk: 19 * 60, bitisDk: 20 * 60),
        TakvimKalemi(id: '6', tur: TakvimTuru.uyku, baslik: 'Uyku', gunler: herGun, baslangicDk: 23 * 60, bitisDk: 8 * 60 + 15),
      ];
      final l = p(secili.copyWith(acik: true), _s(0, 6), t: t, isler: [_odev('a', _s(1, 0))], planlar: const [OturumPlani(id: 'p', gun: '2026-11-30', baslangicDk: 1290, bitisDk: 1320, ne: 'Test')]);
      expect([for (final x in l) (x.bas, x.uyar, x.engel)], [
        (_s(0, 9), false, true),
        (_s(0, 14, 25), true, false),
        (_s(0, 19), false, true),
        (_s(0, 20), true, false),
        (_s(0, 21, 30), true, true),
        (_s(0, 22), true, false),
      ]);
      // Uygulama seçilmese de derste ve etütte sessizdir.
      final bos = p(const NobetAyari(acik: true), _s(0, 6), t: t, isler: [_odev('a', _s(1, 0))]);
      expect(aralik(bos), [(_s(0, 14, 25), _s(0, 19)), (_s(0, 20), _s(0, 23))]);
    });

    test('koçun susturulması odak modunu kapatmaz; seçim yoksa ya da kapalıysa pencere yok', () {
      expect(p(secili, _s(0, 6), mesaj: KocMesajAyarlari(susBitis: _s(3, 0))), hasLength(3));
      expect(p(const NobetAyari(), _s(0, 6)), isEmpty);
      expect(p(secili.copyWith(odak: false), _s(0, 6)), isEmpty);
      expect(p(secili, _s(0, 9, 20)).first.bas, _s(0, 9), reason: 'süren ders de sayılır');
    });

    test('eksik bölüm bilinir; ayar saklanır; WhatsApp hep açık', () {
      expect(odakGunleri(takvim), {OdakBolumu.ders: 5, OdakBolumu.etut: 5, OdakBolumu.dyk: 2});
      expect(odakGunleri(const [_okul]), {OdakBolumu.ders: 5, OdakBolumu.etut: 0, OdakBolumu.dyk: 0});
      final a = NobetAyari.coz(secili.copyWith(odak: false, haftaSonu: false, haftaSonuBas: 570, titresim: false).toJson());
      expect(a.engelli, {'com.instagram.android': 'Instagram'});
      expect((a.odak, a.haftaSonu, a.haftaSonuBas, a.titresim, a.acik), (false, false, 570, false, false));
      // 10.7'den kalan kayıtta bu alanlar yok: odak modu açık gelir.
      expect(NobetAyari.coz('{"acik":true}').odak, isTrue);
      expect(odaktaHepAcik, contains('com.whatsapp'));
    });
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
