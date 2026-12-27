import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/uzun/data/uzun_gorev_deposu.dart';
import 'package:kocum/features/uzun/domain/uzun_gorev.dart';
import 'package:kocum/features/uzun/presentation/uzun_gorevler_karti.dart';
import 'package:kocum/features/uzun/presentation/uzun_gorevler_screen.dart';

final _simdi = DateTime(2026, 12, 28, 18);

Future<AppDatabase> _ac() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

void main() {
  UzunGorev g(String id, {DateTime? son, UzunDurum durum = UzunDurum.suruyor, List<UzunAdim> adimlar = const [], int gunOnce = 0, String bekledigi = ''}) =>
      UzunGorev(id: id, baslik: 'Görev $id', createdAt: _simdi.subtract(Duration(days: gunOnce)), sonTarih: son, durum: durum, adimlar: adimlar, bekledigi: bekledigi);

  group('kurallar', () {
    test('sıra: süren, bekleyen, biten; içinde son günü yakın olan üstte, günsüz altta', () {
      final l = uzunSirala([g('a'), g('b', son: DateTime(2027, 3)), g('c', durum: UzunDurum.bitti), g('d', son: DateTime(2027, 1)), g('e', durum: UzunDurum.bekliyor)]);
      expect([for (final x in l) x.id], ['d', 'b', 'a', 'e', 'c']);
    });

    test('durgun görev sorulur: normalde 7, son günü yakınsa 3 gün; biten sorulmaz', () {
      expect(uzunSorulur(g('a', gunOnce: 6), _simdi), isFalse);
      expect(uzunSorulur(g('a', gunOnce: 7), _simdi), isTrue);
      expect(uzunSorulur(g('a', gunOnce: 3, son: _simdi.add(const Duration(days: 10))), _simdi), isTrue);
      expect(uzunSorulur(g('a', gunOnce: 30, durum: UzunDurum.bitti), _simdi), isFalse);
      // Yeni biten adım sayacı sıfırlar.
      expect(uzunSorulur(g('a', gunOnce: 30, adimlar: [UzunAdim('x', bitti: _simdi)]), _simdi), isFalse);
    });

    test('soru sıradaki adımı söyler; bekleyende beklediğini; koçun merak sorularına girer', () {
      final a = g('a', gunOnce: 9, adimlar: [UzunAdim('Konu seç', bitti: DateTime(2026, 12, 1)), const UzunAdim('Rapor yaz')]);
      expect(uzunSoruMetni(a), contains('"Rapor yaz"'));
      expect(uzunSoruMetni(g('b', durum: UzunDurum.bekliyor, bekledigi: 'föy')), contains('"föy" bekliyordun'));
      expect(uzunSoruMetni(g('c')), contains('ilk küçük adım'));
      final m = merakAdaylari(MerakGirdisi(simdi: _simdi, uzun: [a]));
      expect(m.any((s) => s.metin.contains('Rapor yaz')), isTrue);
    });

    test('koç bağlamı: yalnız açık görevler, hiç yoksa boş', () {
      expect(uzunGorevOzeti([g('a', durum: UzunDurum.bitti)], _simdi), '');
      final m = uzunGorevOzeti([g('a', son: DateTime(2027, 1, 7), adimlar: const [UzunAdim('İlk')])], _simdi);
      expect(m, '- [a] Görev a, son 2027-01-07 (10 gün), 0/1 adım, sıradaki 1. İlk, son ilerleme 0 gün önce');
      expect(uzunGorevOzeti([for (var i = 0; i < 10; i++) g('$i')], _simdi), endsWith('(2 görev daha)'));
    });

    test('son günü olan açık görev hatırlatmaya girer', () {
      expect([for (final y in uzunHatirlatilacaklar([g('a'), g('b', son: DateTime(2027)), g('c', son: DateTime(2027), durum: UzunDurum.bitti)])) y.id], ['b']);
    });
  });

  group('depo', () {
    test('adım, gelişme, bekleme ve kapatma; geri alınabilir', () async {
      final db = await _ac();
      final d = UzunGorevDeposu(db, clock: () => _simdi);
      final id = await d.ekle(baslik: ' Proje ', adimlar: ['Bir', ' ', 'İki']);
      await d.adimIsaretle(id, 0, true);
      await d.gelismeEkle(id, 'Başladım');
      await d.gelismeEkle(id, 'Başladım'); // yeniden denenen tur
      await d.guncelle(id, durum: UzunDurum.bekliyor, bekledigi: 'föy');
      var x = (await d.bul(id))!;
      expect((x.baslik, x.biten, x.siradaki, x.gelismeler.length, x.bekledigi), ('Proje', 1, 1, 1, 'föy'));
      await d.guncelle(id, durum: UzunDurum.bitti);
      x = (await d.bul(id))!;
      expect((x.bekledigi, x.bittiAt), ('', _simdi));
      expect(() => d.ekle(baslik: ' '), throwsArgumentError);
      expect(() => d.adimIsaretle(id, 5, true), throwsArgumentError);
      expect(() => d.ekle(baslik: 'x', adimlar: [for (var i = 0; i < 31; i++) '$i']), throwsArgumentError);
    });

    test('koçun yazdığı görev oturumuyla geri alınır', () async {
      final db = await _ac();
      final l = LedgerService(db);
      await l.withSource('claude', session: 'koc:1', body: () => UzunGorevDeposu(db, clock: () => _simdi).ekle(baslik: 'x'));
      expect(await UzunGorevDeposu(db).hepsi(), hasLength(1));
      expect(await db.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'uzun_gorevler' AND kaynak = 'claude'").get(), hasLength(1));
    });
  });

  testWidgets('kart sıradaki adımı gösterir, kutusu adımı bitirir; görev sayfasında durum değişir', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    late AppDatabase db;
    late String id;
    await t.runAsync(() async {
      db = await _ac();
      id = await UzunGorevDeposu(db, clock: () => _simdi).ekle(baslik: 'TÜBİTAK projesi', adimlar: ['Konu seç', 'Rapor yaz'], sonTarih: DateTime(2027, 1, 7));
    });
    Future<void> otur() async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Widget kur(Widget w) => ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db), clockProvider.overrideWithValue(() => _simdi)],
          child: MaterialApp(home: w),
        );
    await t.pumpWidget(kur(const Scaffold(body: SingleChildScrollView(child: UzunGorevlerKarti()))));
    await otur();
    expect(find.text('Sıradaki: Konu seç'), findsOneWidget);
    expect(find.textContaining('10 gün kaldı'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('uzun-adim-$id')));
    await otur();
    expect(find.text('Sıradaki: Rapor yaz'), findsOneWidget);
    expect(find.textContaining('1/2 adım'), findsOneWidget);

    await t.pumpWidget(kur(UzunGorevScreen(id: id)));
    await otur();
    await t.tap(find.text('Bitti'));
    await otur();
    late UzunGorev son;
    await t.runAsync(() async => son = (await UzunGorevDeposu(db).bul(id))!);
    expect(son.durum, UzunDurum.bitti);
    await t.pumpWidget(const SizedBox());
    await otur(); // sorgu akışları sahte saatte kapanır; beklenmezse veritabanı kapanamaz
  });
}
