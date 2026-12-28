// Koçun görevleri, tabloları, formları ve dosya rafı: kayıtlar, saklama ve ekranlar. Veriler uydurmadır.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart' show KocAracCevabi;
import 'package:kocum/features/koc/data/koc_form_kaydi.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_gorev_deposu.dart';
import 'package:kocum/features/koc/data/koc_gun_kayitlari.dart';
import 'package:kocum/features/koc/data/koc_tablo_deposu.dart';
import 'package:kocum/features/koc/domain/koc_gorev.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/koc/domain/koc_tablo.dart';
import 'package:kocum/features/koc/presentation/koc_dosyalar_screen.dart';
import 'package:kocum/features/koc/presentation/koc_form.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/nobet/data/anlasma_deposu.dart';
import 'package:kocum/features/nobet/domain/anlasma.dart';
import 'package:kocum/features/saglik/data/saglik_deposu.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

import 'koc_cizelge_test.dart' show KlasorMedya;

final _simdi = DateTime(2026, 12, 1, 20); // Salı

void main() {
  group('kayıtlar', () {
    late AppDatabase db;
    late Directory klasor;
    late KocAracYurutucu y;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      klasor = await Directory.systemTemp.createTemp('koc_tanima');
      y = KocAracYurutucu(
        db: db,
        araclar: KocAraclari(db, kanal: 'uygulama', clock: () => _simdi),
        takvim: TakvimDeposu(db, clock: () => _simdi),
        yapilacak: YapilacakDeposu(db, clock: () => _simdi),
        kutuphane: DriftLibraryRepository(db),
        anlik: DriftAnlikRepository(db),
        gizli: KocGizliDeposu(db, clock: () => _simdi),
        medya: KlasorMedya(klasor),
        clock: () => _simdi,
      );
    });
    tearDown(() async {
      await db.close();
      await klasor.delete(recursive: true);
    });
    Future<KocAracCevabi> c(String ad, Map<String, Object?> g) => y.calistir(ad, g, oturum: 't', mesajId: 'm1');

    test('yeni tablo: açılır, telefon sorsun diye görevi olur, satır yazılır, okunur, sütun eklenir, arşivlenir', () async {
      final r = await c('tablo_kur', {
        'ad': 'Su',
        'sutunlar': [{'ad': 'Miktar', 'tur': 'sayi', 'birim': 'ml'}],
        'soru': 'Bugün kaç ml su içtin?',
        'an': 'aksam',
      });
      expect(r.hata, isFalse);
      expect(r.ozet, 'Yeni tablo açtım: Su');
      final t = (await y.tablolar.hepsi()).singleWhere((t) => t.ad == 'Su');
      final g = (await y.gorevler.hepsi()).singleWhere((g) => !g.hazir);
      expect((g.tabloId, g.soru, g.an), (t.id, 'Bugün kaç ml su içtin?', GorevAni.aksam));

      expect((await c('tablo_yaz', {'tablo': 'Su', 'gun': '2026-12-01', 'degerler': {'Miktar': '1500'}, 'etiketler': ['okul']})).hata, isFalse);
      await c('tablo_yaz', {'tablo': 'Su', 'gun': '2026-12-01', 'degerler': {'Miktar': '1500'}});
      expect((await c('tablo_yaz', {'tablo': 'Su', 'gun': '2026-12-01', 'degerler': {'Miktar': 'çok'}})).hata, isTrue);
      expect((await c('tablo_yaz', {'tablo': 'Su', 'gun': '2026-12-02', 'degerler': {'Miktar': '1'}})).hata, isTrue, reason: 'gelecek gün');
      expect((await c('tablo_yaz', {'tablo': 'Yok', 'gun': '2026-12-01', 'degerler': {'Miktar': '1'}})).hata, isTrue);
      final o = await c('tablo_oku', {'tablo': 'Su'});
      expect(o.metin, contains('Miktar (ml)'));
      expect('2026-12-01'.allMatches(o.metin), hasLength(1), reason: 'aynı satır iki kez yazılmaz');
      expect(o.metin, contains('#okul'));

      await c('tablo_kur', {'id': t.id, 'sutunlar': [{'ad': 'Not', 'tur': 'metin'}]});
      expect((await y.tablolar.bul('Su'))!.sutunlar.map((s) => s.ad), ['Miktar', 'Not']);
      await c('tablo_kur', {'id': t.id, 'durum': 'arsiv'});
      expect(await tabloAdlari(db), isEmpty, reason: 'arşivdeki tablo sorulmaz');
      await c('tablo_kur', {'id': t.id, 'durum': 'acik'});
      expect(await tabloAdlari(db), hasLength(1));
      expect((await y.gorevler.bul(g.id))!.durum, GorevDurumu.acik);
      await c('tablo_kur', {'id': t.id, 'durum': 'arsiv'});
      expect(tabloDizini(await y.tablolar.dizin()), 'uyku, okul, dyk_etut, bos_zaman');
    });

    test('görev: koç açar ve bitirir; öğrencinin kapattığını açamaz; hazır görevi bitiremez; sayısı sınırlı', () async {
      expect((await c('gorev_yaz', {'baslik': 'Kitap okudun mu', 'soru': 'Bugün kaç sayfa okudun?', 'an': 'aksam'})).ozet, contains('Kendime görev ekledim'));
      expect((await c('gorev_yaz', {'baslik': 'kitap okudun mu'})).metin, startsWith('Zaten vardı'));
      final id = (await y.gorevler.hepsi()).singleWhere((g) => !g.hazir).id;
      await y.gorevler.guncelle(id, durum: GorevDurumu.kapali);
      expect((await c('gorev_yaz', {'id': id, 'durum': 'acik'})).hata, isTrue);
      expect((await c('gorev_yaz', {'id': gorevUyku, 'durum': 'bitti'})).hata, isTrue);
      for (var i = 0; i < enCokKocGorevi; i++) {
        expect((await c('gorev_yaz', {'baslik': 'g$i'})).hata, isFalse);
      }
      expect((await c('gorev_yaz', {'baslik': 'fazla'})).hata, isTrue);
    });

    test('uyku paylaşımı kapalıyken öğrencinin söylediği yazılır, koç onu görür; saatin ölçtüğü gitmez', () async {
      await db.into(db.saglikGunluk).insert(SaglikGunlukCompanion.insert(id: 'hc', gun: '2026-11-30', kaynak: 'health_connect', createdAt: _simdi, updatedAt: _simdi).copyWith(uykuToplamDk: const Value(333)));
      expect((await SaglikDeposu(db).ayarOku()).uyku, isFalse);
      final r = await c('uyku_stres_yaz', {'gun': '2026-12-01', 'uyku': '07:30', 'verim': 88});
      expect(r.hata, isFalse, reason: r.metin);
      final o = await c('tablo_oku', {'tablo': 'uyku'});
      expect(o.metin, contains('2026-12-01'));
      expect(o.metin, contains('88'));
      expect(o.metin, isNot(contains('2026-11-30')));
      final hepsi = await y.tablolar.satirlar(hazirTablolar.first, bas: '2026-11-01', bit: '2026-12-01');
      expect(hepsi, hasLength(2), reason: 'öğrenci kendi ekranında ikisini de görür');
    });

    test('DYK kaydı okul listesine karışmaz, DYK ve etüt tablosunda görünür', () async {
      await c('okulda_islenen_yaz', {'tarih': '2026-12-01', 'ders': 'Fizik', 'konu': 'Optik'});
      await c('okulda_islenen_yaz', {'tarih': '2026-12-01', 'ders': 'Fizik', 'konu': 'Tork', 'dyk': true});
      expect((await c('tablo_oku', {'tablo': 'okul'})).metin, allOf(contains('Optik'), isNot(contains('Tork'))));
      expect((await c('tablo_oku', {'tablo': 'dyk_etut'})).metin, allOf(contains('Tork'), isNot(contains('Optik'))));
      expect((await c('tablo_yaz', {'tablo': 'okul', 'gun': '2026-12-01', 'degerler': {'Ders': 'x'}})).hata, isTrue);
    });

    test('anlaşma: koç yalnız teklif eder', () async {
      final r = await c('anlasma_yaz', {'metin': 'Her gün 40 soru', 'bitis': '2026-12-07'});
      expect(r.ozet, contains('telefonu sallayıp'));
      final a = (await AnlasmaDeposu(db).hepsi()).single;
      expect(a.durum, AnlasmaDurumu.teklif);
      expect((await c('anlasma_yaz', {'id': a.id})).hata, isFalse);
      await AnlasmaDeposu(db).ilkCevap(true);
      expect((await c('anlasma_yaz', {'id': ilkAnlasmaId})).hata, isTrue, reason: 'nöbeti koç kapatamaz');
    });
  });

  test('süre: saat, dakika ve birimsiz sayı', () {
    expect([for (final x in ['7:30', '7,5', '45 dk', '45', '7', '7 sa 30 dk', '1.5 saat', 'çok']) sureDkCoz(x)], [450, 450, 45, 45, 420, 450, 90, null]);
  });

  group('formlar', () {
    late AppDatabase db;
    late KocFormKaydi f;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      f = KocFormKaydi(db, clock: () => _simdi);
    });
    tearDown(() => db.close());

    test('dersler: işlenen, boş geçen ve DYK kendi yerine; aynı konu iki kez yazılmaz', () async {
      final l = [
        const DersCevabi(ders: 'Matematik', konu: 'Türev'),
        const DersCevabi(ders: 'Tarih'),
        const DersCevabi(ders: 'Müzik', bosGecti: true, konu: 'kitap okudum'),
        const DersCevabi(ders: 'Fizik', dyk: true, konu: 'Tork'),
      ];
      expect(await f.dersler(_simdi, l), 3);
      await f.dersler(_simdi, l);
      final d = KocTabloDeposu(db, clock: () => _simdi);
      Future<List<TabloSatiri>> oku(String id) => d.satirlar(hazirTablolar.firstWhere((t) => t.id == id), bas: '2026-12-01', bit: '2026-12-01');
      expect([for (final s in await oku(tabloOkul)) s.degerler], [{'Ders': 'Matematik', 'Konu': 'Türev'}]);
      expect([for (final s in await oku(tabloDyk)) s.degerler['Ne']], ['Tork']);
      expect([for (final s in await oku(tabloBos)) s.degerler['Ne']], ['Boş Müzik dersi: kitap okudum']);
      expect((await gunKayitlari(db, _simdi)).bosZaman, isFalse, reason: 'boş ders akşamki soruyu kapatmaz');
      await f.bosZaman(_simdi, 'Yürüyüş');
      await f.bosZaman(_simdi, 'Yürüyüş');
      expect(await oku(tabloBos), hasLength(3), reason: 'öğrencinin kendi yazdığı yinelenebilir');
      expect((await gunKayitlari(db, _simdi)).bosZaman, isTrue);
    });

    test('uyku sayı olarak yazılır, sonraki form ondan başlar; boş zaman telefon ölçümüyle birleşir', () async {
      expect(await f.uykuOnerisi(), 420);
      await f.uyku(_simdi, 385);
      expect(await f.uykuOnerisi(), 385);
      expect(() => f.uyku(_simdi, 5), throwsArgumentError);
      await f.bosZaman(_simdi, 'Basketbol', dk: 60);
      await db.into(db.ekranSuresi).insert(EkranSuresiCompanion.insert(
          id: 'gun:1', baslangic: DateTime(2026, 12).millisecondsSinceEpoch ~/ 1000, bitis: _simdi.millisecondsSinceEpoch ~/ 1000, toplamDk: 90, uygulamalar: const Value('[{"ad":"Instagram","dk":60}]')));
      final s = (await KocTabloDeposu(db, clock: () => _simdi).satirlar(hazirTablolar.last, bas: '2026-12-01', bit: '2026-12-01')).single;
      expect(s.degerler['Ne'], 'Basketbol');
      expect(s.degerler[telefonSutunu], contains('Instagram'));
    });
  });

  group('ekranlar', () {
    Future<(AppDatabase, ProviderContainer, Directory)> kur(WidgetTester t, Widget w, {Future<void> Function(AppDatabase, Directory)? once}) async {
      final db = AppDatabase(NativeDatabase.memory());
      final klasor = (await t.runAsync(() => Directory.systemTemp.createTemp('koc_dosyalar')))!;
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _simdi),
        mediaStorageProvider.overrideWithValue(KlasorMedya(klasor)),
      ]);
      t.view.physicalSize = const Size(2400, 9000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        c.dispose();
        await t.runAsync(() async {
          await db.close();
          await klasor.delete(recursive: true);
        });
      });
      // Veri ekran açılmadan yazılır: açık akışlarla aynı anda yazmak sahte saatte kilitlenir.
      if (once != null) await t.runAsync(() => once(db, klasor));
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: w)));
      return (db, c, klasor);
    }

    Future<void> otur(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    testWidgets('Koçun dosyaları: görevler, tablolar, anlaşma ve dosyalar; görev kapanır', (t) async {
      final (db, _, _) = await kur(t, const KocDosyalarScreen(), once: (db, klasor) async {
        await File('${klasor.path}/not.txt').writeAsString('uydurma');
        await db.into(db.kocDosyalar).insert(KocDosyalarCompanion.insert(yol: 'not.txt', ad: 'Notlar.txt', tur: 'metin', boyut: 7, createdAt: 1));
        await KocDosyaDeposu(db).rafaKoy('not.txt', boyut: 7);
        await AnlasmaDeposu(db, clock: () => _simdi).ilkCevap(true);
      });
      await otur(t);
      expect(find.text('Kaç saat uyuduğunu sormak'), findsOneWidget);
      expect(find.byKey(const Key('tablo-uyku')), findsOneWidget);
      expect(find.text('DYK ve etüt'), findsOneWidget);
      expect(find.text(ilkAnlasmaMetni), findsOneWidget);
      expect(find.text('Notlar.txt'), findsOneWidget);
      await t.tap(find.byKey(const Key('gorev-anahtar-$gorevBos')));
      await otur(t);
      expect((await t.runAsync(() => KocGorevDeposu(db).bul(gorevBos)))!.durum, GorevDurumu.kapali);
    });

    testWidgets('uyku formu: süre değişir, kaydedilir, istek gitmez', (t) async {
      final (db, _, _) = await kur(t, const SizedBox());
      final soru = KocSoru(id: '', olay: SoruOlayi.uyku, anahtar: 'uyku:2026-12-01', metin: 'Dün gece kaç saat uyudun?');
      var kapandi = false;
      final c = ProviderScope.containerOf(t.element(find.byType(SizedBox).first));
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: Scaffold(body: KocFormu(soru: soru, kapat: () => kapandi = true)))));
      await otur(t);
      expect(find.text('7 sa'), findsOneWidget);
      await t.tap(find.byKey(const Key('uyku-cok')));
      await t.pump();
      await t.tap(find.byKey(const Key('form-kaydet')));
      await otur(t);
      expect(kapandi, isTrue);
      final s = await t.runAsync(() => db.select(db.saglikGunluk).getSingle());
      expect((s!.gun, s.uykuToplamDk, s.kaynak), ('2026-12-01', 435, 'ogrenci_dedi'));
    });

    testWidgets('okul formu ders programından gelir', (t) async {
      final (db, c, _) = await kur(t, const SizedBox());
      await t.runAsync(() => TakvimDeposu(db).ekle(tur: TakvimTuru.ders, baslik: 'Kimya', gunler: herGun, baslangicDk: 540, bitisDk: 580));
      final soru = KocSoru(id: '', olay: SoruOlayi.okul, anahtar: 'okul:2026-12-01', metin: 'Okul nasıldı?');
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: Scaffold(body: KocFormu(soru: soru, kapat: () {})))));
      await otur(t);
      expect(find.textContaining('Kimya'), findsOneWidget);
      await t.enterText(find.byKey(const Key('form-konu-0')), 'Mol');
      await t.pump();
      await t.tap(find.byKey(const Key('form-kaydet')));
      await otur(t);
      final o = await t.runAsync(() => db.select(db.okuldaIslenen).getSingle());
      expect((o!.ders, o.konu, o.yer, gunAnahtariYaz(o.tarih)), ('Kimya', 'Mol', 'okul', '2026-12-01'));
    });
  });
}
