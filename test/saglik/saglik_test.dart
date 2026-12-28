import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/database/health_tables.dart';
import 'package:kocum/features/koc/data/koc_veri_okuyucu.dart';
import 'package:kocum/features/saglik/data/saglik_deposu.dart';
import 'package:kocum/features/saglik/domain/saglik.dart';
import 'package:kocum/features/saglik/domain/saglik_kaynagi.dart';

/// Buradaki bütün uyku, stres ve adım değerleri uydurmadır.
final simdi = DateTime(2026, 3, 11, 10); // Çarşamba
const huawei = 'com.huawei.health';

HamUyku uyku(DateTime bas, int dk, {String paket = huawei, int? uyunan}) =>
    HamUyku(bas: bas, bit: bas.add(Duration(minutes: dk)), dk: uyunan ?? dk, paket: paket);

void main() {
  group('kurallar (saf)', () {
    test('süre okuma ve yazma', () {
      expect([sureCoz('6:40'), sureCoz('06:40'), sureCoz('0:30'), sureCoz('6:75'), sureCoz('6,5')], [400, 400, 30, null, null]);
      expect([sureMetni(400), sureMetni(420), sureMetni(45)], ['6 sa 40 dk', '7 sa', '45 dk']);
      expect(saglikGunAdi('2026-03-11'), '11 Mart');
    });

    test('uyku uyanılan güne yazılır; iki uygulama aynı geceyi yazdıysa Huawei sayılır, toplanmaz', () {
      final gece = DateTime(2026, 3, 10, 23, 30);
      final g = saglikGunleri(uyku: [uyku(gece, 450, paket: 'baska.uygulama'), uyku(gece.add(const Duration(minutes: 5)), 430, uyunan: 400)]);
      expect(g.single.gun, '2026-03-11');
      expect(g.single.uykuDk, 400);
      expect(g.single.kaynak, healthSourceConnect);
    });

    test('şekerleme ve üst üste binen kayıt sayılmaz; bölünmüş gece birleşir ve uyanılan güne yazılır', () {
      final gece = DateTime(2026, 3, 11, 0, 20);
      final g = saglikGunleri(uyku: [
        uyku(DateTime(2026, 3, 10, 22, 15), 95), // 23:50'de uyandı
        uyku(gece, 400),
        uyku(gece.add(const Duration(hours: 1)), 60),
        uyku(DateTime(2026, 3, 11, 15), 30),
      ]);
      expect((g.single.gun, g.single.uykuDk), ('2026-03-11', 495));
      expect((g.single.uykuBas, g.single.uykuBit), (DateTime(2026, 3, 10, 22, 15), DateTime(2026, 3, 11, 7)));
    });

    test('egzersiz: aynı antrenmanın ikinci kaydı sayılmaz, tür dökümü yazılır', () {
      final b = DateTime(2026, 3, 11, 8);
      HamEgzersiz e(DateTime bas, int dk, String tur) => HamEgzersiz(bas: bas, bit: bas.add(Duration(minutes: dk)), tur: tur);
      final g = saglikGunleri(adim: [('2026-03-11', 5400)], egzersiz: [e(b, 30, 'koşu'), e(b.add(const Duration(minutes: 1)), 28, 'egzersiz'), e(DateTime(2026, 3, 11, 18), 45, 'badminton')]);
      expect((g.single.adim, g.single.egzersizDk, g.single.egzersiz), (5400, 75, 'badminton 45 dk, koşu 30 dk'));
      expect(hareketMetni(g.single), '5.400 adım, egzersiz 1 sa 15 dk (badminton 45 dk, koşu 30 dk)');
    });

    test('geçerli değer: elle düzeltilen > ekran görüntüsü > telefon kaydı, tür tür', () {
      final s = saglikSec(const [
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, uykuDk: 480, adim: 3000),
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: 400, stresOrt: 34),
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceManual, uykuDk: 410),
      ]).single;
      expect((s.uyku!.uykuDk, s.stres!.stresOrt, s.hareket!.adim), (410, 34.0, 3000));
    });

    test('koça giden özet: yalnız açık türler; kapalıysa boş, uyku kapalıysa sormaz', () {
      const gunler = [
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, adim: 1200),
        SaglikGunu(gun: '2026-03-10', kaynak: healthSourceScreenshot, uykuDk: 400, stresOrt: 34, stresMaks: 78),
        SaglikGunu(gun: '2026-03-01', kaynak: healthSourceScreenshot, uykuDk: 300),
      ];
      String o(SaglikAyari a) => saglikOzeti(gunler, simdi: simdi, ayar: a);
      expect(o(const SaglikAyari()), '');
      expect(o(const SaglikAyari(hareket: true)),
          '- 2026-03-11 Çar (bugün, şu ana kadar): 1.200 adım\nSaatinin uyku kaydı ve stres paylaşılmıyor: görüntüsünü isteme.');
      expect(o(const SaglikAyari(uyku: true)),
          '- 2026-03-10 Sal: uyku 6 sa 40 dk [ekran görüntüsünden]; stres ortalama 34, en yüksek 78 /100 [ekran görüntüsünden]\nBu sabah biten gecenin uykusu kayıtlı değil.');
    });

    test('öğrencinin söylediği uyku paylaşım kapalıyken de gider; saatin kaydı ve stres gitmez', () {
      const gunler = [
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceSaid, uykuDk: 420, uykuVerim: 81),
        SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, uykuDk: 480, adim: 900),
        SaglikGunu(gun: '2026-03-10', kaynak: healthSourceScreenshot, uykuDk: 400, stresOrt: 34),
      ];
      expect(saglikOzeti(gunler, simdi: simdi, ayar: const SaglikAyari()),
          '- 2026-03-11 Çar (bugün, şu ana kadar): uyku 7 sa, verim %81 [öğrenciden]\nSaatinin uyku kaydı ve stres paylaşılmıyor: görüntüsünü isteme.');
      final s = saglikSec(gunler).first;
      expect((s.uyku!.uykuDk, s.verim), (480, 81), reason: 'ekranda ölçüm sözün önündedir, verim öbür kayıttan gelir');
    });

    test('özet: dün ve bugün satır, gerisi ortalama', () {
      final o = saglikOzeti([
        for (var i = 5; i < 12; i++) SaglikGunu(gun: '2026-03-${'$i'.padLeft(2, '0')}', kaynak: healthSourceScreenshot, uykuDk: 400 + i),
      ], simdi: simdi, ayar: const SaglikAyari(uyku: true));
      expect(RegExp('^- ', multiLine: true).allMatches(o), hasLength(2));
      expect(o, contains('Son 7 gün ortalaması: uyku 6 sa 48 dk (n=7)'));
    });

    test('ayar: varsayılan ve bozuk kayıt KAPALI; istenen izinler ayara göre', () {
      expect([SaglikAyari.ayristir(null).uyku, SaglikAyari.ayristir('x').hareket], [false, false]);
      expect(SaglikAyari.ayristir(const SaglikAyari(uyku: true).toJson()).uyku, isTrue);
      expect(istenenTurler(const SaglikAyari(hareket: true)), {SaglikTuru.adim, SaglikTuru.egzersiz});
      expect(istenenTurler(const SaglikAyari()), isEmpty);
    });
  });

  group('depo', () {
    late AppDatabase db;
    late SaglikDeposu depo;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      depo = SaglikDeposu(db, clock: () => simdi);
    });
    tearDown(() => db.close());

    Future<void> connect(List<SaglikGunu> g, {bool uyku = true, bool hareket = true}) =>
        depo.connectYaz(g, bas: '2026-03-01', bit: '2026-03-11', uyku: uyku, adim: hareket, egzersiz: hareket);

    test('Health Connect yeniden okununca kopya olmaz, silinen boşalır, okunmayan tür kalır', () async {
      await connect(const [SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, uykuDk: 400, adim: 100)]);
      await connect(const [SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, adim: 900)], uyku: false);
      expect([for (final g in await depo.son()) (g.uykuDk, g.adim)], [(400, 900)]);
      await connect(const [], hareket: false);
      expect([for (final g in await depo.son()) (g.uykuDk, g.adim)], [(null, 900)]);
    });

    test('ekran görüntüsü yalnız gördüğünü yazar; düzeltme öne geçer; gün silinince telefonun kaydı kalır', () async {
      await connect(const [SaglikGunu(gun: '2026-03-11', kaynak: healthSourceConnect, uykuDk: 480)]);
      await depo.ekrandanYaz(const SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: 400));
      await depo.ekrandanYaz(const SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, stresOrt: 34));
      var s = saglikSec(await depo.son()).single;
      expect((s.uyku!.uykuDk, s.stres!.stresOrt), (400, 34.0));
      // Özet ve yerel mesaj kuralı da aynı değeri görür.
      expect([for (final u in (await KocVeriOkuyucu(db).oku(simdi: simdi, uyku: true)).uyku!) u.dakika], [400]);
      await depo.duzelt('2026-03-11', uykuDk: 390);
      s = saglikSec(await depo.son()).single;
      expect((s.uyku!.uykuDk, s.uyku!.kaynak, s.stres!.stresOrt), (390, healthSourceManual, 34.0));
      await depo.gunuSil('2026-03-11');
      expect(saglikSec(await depo.son()).single.uyku!.uykuDk, 480);
      expect(await depo.hepsiniSil(), 1);
      expect(await depo.son(), isEmpty);
    });

    test('elle boşaltılan yanlış değer alttaki kaynaktan geri gelmez; dokunulmayan değer elle sayılmaz', () async {
      await depo.ekrandanYaz(const SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: 400, stresOrt: 90));
      await depo.duzelt('2026-03-11', stresOrt: 0);
      var s = saglikSec(await depo.son()).single;
      expect((s.uyku!.uykuDk, s.uyku!.kaynak, s.stres), (400, healthSourceScreenshot, null));
      await depo.duzelt('2026-03-11', uykuDk: 0);
      expect(saglikSec(await depo.son()), isEmpty);
      expect((await KocVeriOkuyucu(db).oku(simdi: simdi, uyku: true)).uyku, isEmpty);
      // Görüntüyü yeniden atarsa okunan geçerli olur; atılmayan tür boş kalır.
      await depo.ekrandanYaz(const SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: 410));
      s = saglikSec(await depo.son()).single;
      expect((s.uyku!.uykuDk, s.stres), (410, null));
    });

    test('ikinci görüntü ilkinde okunanı silmez', () async {
      SaglikGunu g({int? uyku, DateTime? bas, DateTime? bit, double? ort, double? maks}) =>
          SaglikGunu(gun: '2026-03-11', kaynak: healthSourceScreenshot, uykuDk: uyku, uykuBas: bas, uykuBit: bit, stresOrt: ort, stresMaks: maks);
      await depo.ekrandanYaz(g(uyku: 400, bas: DateTime(2026, 3, 11), bit: DateTime(2026, 3, 11, 7), ort: 34));
      await depo.ekrandanYaz(g(uyku: 400, maks: 80));
      var k = (await depo.son()).single;
      expect((k.stresOrt, k.stresMaks, k.uykuBas), (34.0, 80.0, DateTime(2026, 3, 11)));
      // Düzelen süre eski saatlerle, düzelen ortalama küçük kalan en yüksekle durmaz.
      await depo.ekrandanYaz(g(uyku: 300, ort: 85));
      k = (await depo.son()).single;
      expect((k.uykuDk, k.uykuBas, k.stresOrt, k.stresMaks), (300, null, 85.0, null));
    });

    test('ayar saklanır', () async {
      expect((await depo.ayarOku()).uyku, isFalse);
      await depo.ayarYaz(const SaglikAyari(uyku: true));
      expect((await depo.ayarOku()).uyku, isTrue);
    });
  });
}
