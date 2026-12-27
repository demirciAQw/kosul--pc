import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/gun_raporu.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/uzun/domain/uzun_gorev.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

final _sabah = DateTime(2026, 11, 30, 7); // Pazartesi
final _okulSonrasi = DateTime(2026, 11, 30, 15, 30);
final _cikis = DateTime(2026, 11, 30, 15);

void main() {
  group('ne zaman', () {
    RaporTuru? s(DateTime simdi, {DateTime? cikis, RaporKaydi? son}) => sonrakiRapor(simdi: simdi, okulCikisi: cikis, son: son);
    const acilis = RaporKaydi(gun: '2026-11-30', tur: RaporTuru.acilis), okul = RaporKaydi(gun: '2026-11-30', tur: RaporTuru.okul);

    test('ilk açılışta bir, okuldan sonra bir kez; dünkü rapor bugünü engellemez', () {
      expect(s(_sabah, cikis: _cikis), RaporTuru.acilis);
      expect(s(_sabah, cikis: _cikis, son: acilis), isNull);
      expect(s(_cikis.add(const Duration(minutes: 5)), cikis: _cikis, son: acilis), isNull, reason: 'daha yolda');
      expect(s(_okulSonrasi, cikis: _cikis, son: acilis), RaporTuru.okul);
      expect(s(_okulSonrasi, cikis: _cikis, son: okul), isNull);
      expect(s(_sabah, son: const RaporKaydi(gun: '2026-11-29', tur: RaporTuru.okul)), RaporTuru.acilis);
    });

    test('gün ilk kez okuldan sonra açılırsa yalnız okul raporu; okulsuz günde tek rapor; gece yarısı yeni gün değildir', () {
      expect(s(_okulSonrasi, cikis: _cikis), RaporTuru.okul);
      expect(s(_okulSonrasi, son: acilis), isNull);
      expect(s(DateTime(2026, 11, 30, 1)), isNull);
    });
  });

  test('içerik: geciken ve bugün biten kırmızı, uzaktakiler yalnız sayılır, uzun vadelinin sıradaki adımı', () {
    Yapilacak y(String id, String ad, {DateTime? son, bool bitti = false}) => Yapilacak(id: id, baslik: ad, tur: YapilacakTuru.odev, durum: bitti ? YapilacakDurumu.bitti : YapilacakDurumu.acik, createdAt: _sabah, sonTarih: son, ders: 'Fizik');
    final r = gunRaporu(
      tur: RaporTuru.acilis,
      simdi: _sabah,
      takvim: const [
        TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: 1, baslangicDk: 480, bitisDk: 900),
        TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: 1, baslangicDk: 1140, bitisDk: 1200),
      ],
      planlar: const [],
      yapilacaklar: [
        y('1', 'Föy', son: DateTime(2026, 11, 28)),
        y('2', 'Test', son: DateTime(2026, 11, 30)),
        y('3', 'Özet', son: DateTime(2026, 12, 2)),
        y('4', 'Dönem ödevi', son: DateTime(2027, 1, 20)),
        y('5', 'Biten', son: DateTime(2026, 11, 30), bitti: true),
      ],
      uzun: [UzunGorev(id: 'u', baslik: 'Proje', createdAt: _sabah, adimlar: const [UzunAdim('Konu seç')])],
    );
    expect(r.giris, 'Bugün Pazartesi. Okul çıkışı 15:00.');
    expect(r.bolumler.first.satirlar, ['Föy (Fizik): son günü 2 gün geçti', 'Test (Fizik): bugün son gün', 'Özet (Fizik): 2 gün kaldı', '1 iş daha var, listede duruyor.']);
    expect(r.bolumler.first.acil, {0, 1});
    expect(r.metin, contains('19:00'));
    expect(r.metin, contains('- Proje: sıradaki Konu seç'));
    expect(r.metin, isNot(contains('?')), reason: 'rapor soru sormaz; soruyu koçun sorusu sorar');
    expect(gunRaporu(tur: RaporTuru.acilis, simdi: _sabah, takvim: const [], planlar: const [], yapilacaklar: const [], uzun: const []).bos, isTrue);
  });

  test('kayıt gidiş geliş ve bozuk JSON', () {
    final k = RaporKaydi.ayristir(const RaporKaydi(gun: '2026-11-30', tur: RaporTuru.okul, kapali: true).toJson())!;
    expect((k.gun, k.tur, k.kapali), ('2026-11-30', RaporTuru.okul, true));
    expect(RaporKaydi.ayristir('{bozuk'), isNull);
    expect(RaporKaydi.ayristir('[]'), isNull);
  });

  test('isteğe raporun kısa hâli girer: içindekiler iki kez token tutmaz', () {
    final r = kocIstekKur(gecmis: [
      KocMesaj(id: '1', rol: 'ogrenci', metin: 'selam', zaman: _sabah),
      KocMesaj(id: 'r', rol: 'koc', metin: 'UZUN RAPOR', zaman: _sabah.add(const Duration(minutes: 1)), kaynak: kocRaporKaynagi),
      KocMesaj(id: '2', rol: 'ogrenci', metin: 'tamam', zaman: _sabah.add(const Duration(minutes: 2))),
    ], ozet: 'Ö');
    final m = r.mesajlar.map((t) => t.metin).join('\n');
    expect(m, contains(kocRaporKisaHali));
    expect(m, isNot(contains('UZUN RAPOR')));
  });

  test('servis: rapor sohbete bir kez düşer; okuldan sonra ödev sorusu ayrıca ve bir kez sorulur; kapalıysa verilmez', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var simdi = _sabah;
    var ayar = const KocMesajAyarlari(rapor: false);
    final sohbet = KocSohbetDeposu(db, clock: () => simdi);
    final servis = KocSoruServisi(db, sohbet: sohbet, ayarOku: () async => ayar, clock: () => simdi);
    await db.into(db.takvimKalemleri).insert(TakvimKalemleriCompanion.insert(id: 'd', tur: 'ders', baslik: 'Fizik', gunler: 127, baslangicDk: 480, bitisDk: 900, createdAt: _sabah, updatedAt: _sabah));
    expect(await servis.raporVer(), isNull);
    ayar = const KocMesajAyarlari();
    await YapilacakDeposu(db, clock: () => simdi).ekle(baslik: 'Föy', tur: YapilacakTuru.odev, sonTarih: DateTime(2026, 12, 1));
    expect((await servis.raporVer())!.tur, RaporTuru.acilis);
    expect(await servis.raporVer(), isNull);
    await servis.raporKapat();
    expect((await servis.raporIzle().first)!.kapali, isTrue);

    simdi = _okulSonrasi;
    expect((await servis.raporVer())!.tur, RaporTuru.okul);
    expect((await servis.raporIzle().first)!.kapali, isFalse, reason: 'yeni rapor yeniden görünür');
    final q = await servis.guncelle();
    expect(q!.olay, SoruOlayi.okul);
    expect(q.metin.toLowerCase(), contains('ödev'));
    expect(await servis.guncelle(), isNull);
    final m = await db.select(db.kocSohbet).get();
    expect([for (final x in m) if (x.kaynak == kocRaporKaynagi) x.id], ['r-2026-11-30-acilis', 'r-2026-11-30-okul']);
  });

  test('ödev yazıldıysa ödev sorulmaz, işlenen sorulur; ikisi de yazıldıysa hiç sorulmaz', () {
    expect(okulSorusu('g', const ['Fizik'], odevVar: true)!.metin.toLowerCase(), isNot(contains('ödev')));
    expect(okulSorusu('g', const ['Fizik'], konuVar: true)!.metin.toLowerCase(), contains('ödev'));
    expect(okulSorusu('g', const ['Fizik'], konuVar: true, odevVar: true), isNull);
    expect(hizliCevaplar(okulSorusu('g', const ['Fizik'])!), ['Bugün ödev yok']);
    expect(hizliCevaplar(okulSorusu('g', const ['Fizik'], odevVar: true)!), isEmpty);
  });
}
