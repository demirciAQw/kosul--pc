// Okuldan, DYK'dan ve etütten çıkınca: meşguliyet hesabı, sorular, form ve pencere. Veriler uydurmadır.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/export/geri_yukleme.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/bugunku_sinav.dart';
import 'package:kocum/features/koc/domain/ders_ayikla.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/koc/domain/koc_yerel_cevap.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_form.dart';
import 'package:kocum/features/koc/presentation/koc_soruyor.dart';
import 'package:kocum/features/ses/ses_motoru.dart';
import 'package:kocum/features/takvim/data/oturum_plani_deposu.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/takvim/presentation/saat_eksik_karti.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

import '../ses/ses_yardimci.dart';
import 'gorev_yardimci.dart';

// 2026-11-30 Pazartesi.
DateTime _t(int s, [int d = 0]) => DateTime(2026, 11, 30, s, d);
TakvimKalemi _k(String id, TakvimTuru tur, String b, int bas, int bit) => TakvimKalemi(id: id, tur: tur, baslik: b, gunler: haftaIci, baslangicDk: bas, bitisDk: bit);

final _gun = [
  _k('m', TakvimTuru.ders, 'Matematik', 510, 600),
  _k('f', TakvimTuru.ders, 'Fizik', 620, 950), // 15:50
  _k('d', TakvimTuru.ders, 'DYK Kimya', 965, 1055), // 16:05–17:35
  _k('e1', TakvimTuru.etut, 'Etüt 1', 1140, 1190), // 19:00
  _k('e2', TakvimTuru.etut, 'Etüt 2', 1200, 1250), // 20:00–20:50
];

void main() {
  group('saf', () {
    test('meşguliyet: dersler ve DYK tek parça, teneffüs ve ara dahil; boşta null', () {
      for (final t in [_t(8, 30), _t(10, 10), _t(15, 55), _t(17, 34)]) {
        expect(mesgulBitisi(_gun, t), _t(17, 35), reason: '$t');
      }
      expect(mesgulBitisi(_gun, _t(17, 35)), isNull);
      expect(mesgulBitisi(_gun, _t(18)), isNull);
      expect(mesgulBitisi(_gun, _t(19, 55)), _t(20, 50), reason: 'etüt arası');
      expect(mesgulBitisi(const [], _t(10)), _t(16), reason: 'program yoksa hafta içi okul sayılır');
      expect(mesgulBitisi(const [], _t(10), varsayilanOkul: false), isNull);
      expect(mesgulBitisi(const [], DateTime(2026, 12, 5, 10)), isNull);
      final uyku = [const TakvimKalemi(id: 'u', tur: TakvimTuru.uyku, baslik: 'Uyku', gunler: herGun, baslangicDk: 1410, bitisDk: 420)];
      expect(mesgulBitisi(uyku, DateTime(2026, 12, 6, 3)), DateTime(2026, 12, 6, 7), reason: 'gece yarısını aşan uyku');
    });

    test('art arda etütler tek çıkıştır, araya boşluk girince iki', () {
      final l = calismaSaatleri(_gun, const [], _t(0));
      expect([for (final c in etutCikislari(l)) c.baslik], ['Etüt 2']);
      expect([for (final c in etutBlogu(l, l.last)) c.baslik], ['Etüt 1', 'Etüt 2']);
      final ayri = calismaSaatleri([_gun[3], _k('e3', TakvimTuru.etut, 'Gece etüdü', 1260, 1300)], const [], _t(0));
      expect(etutCikislari(ayri), hasLength(2));
    });

    test('anlatılan söz derslere ayrılır; boş ders ve gün notu ayrılır', () {
      const d = ['Matematik', 'Fizik', 'Türk Dili ve Edebiyatı'];
      final r = dersleriAyikla('Günüm iyiydi matematikte türev gördük fizik boştu edebiyatta servetifünun işledik', d);
      expect(r.dersler[0], (konu: 'Türev', bos: false));
      expect(r.dersler[1]!.bos, isTrue);
      expect(r.dersler[2], (konu: 'Servetifünun', bos: false));
      expect(r.gun, 'Günüm iyiydi');
      expect(dersleriAyikla('yorucuydu', d).gun, 'yorucuydu');
      expect(dersleriAyikla('limit işledik', const ['Matematik']).dersler[0]!.konu, 'Limit');
    });

    test('bugünkü sınav: tarih biçimleri, yapılacaklar; başka günün sınavı girmez', () {
      final g = _t(0);
      for (final s in ['2026-11-30', '30.11.2026', '30/11', '30 Kasım 2026', '30 kasım pazartesi']) {
        expect(tarihGecer(s, g), isTrue, reason: s);
      }
      expect(tarihGecer('29.11.2026', g), isFalse);
      Yapilacak y(String b, int gun) => Yapilacak(id: b, baslik: b, tur: YapilacakTuru.gorev, durum: YapilacakDurumu.acik, createdAt: g, sonTarih: DateTime(2026, 11, gun));
      expect(bugunkuSinavlar(const [], [y('Fizik sınavı', 30), y('Kimya yazılısı', 29), y('Çamaşır', 30)], g), ['Fizik sınavı']);
      expect(okulSorusu('okul:x', const ['Fizik'], sinavlar: const ['Fizik sınavı']).metin, startsWith('Fizik sınavı nasıl geçti'));
    });

    test('"okulum bitti", "DYK\'dan çıktım", "etütten çıktım" telefonda anlaşılır; uzun söz koça gider', () {
      SoruOlayi? o(String m) => switch (yerelIstek(m, _t(17))) { YerelCikis(:final olay) => olay, _ => null };
      for (final s in ['okulum bitti', 'Okuldan çıktım', 'okul bitti hocam', 'okuldan geldim.']) {
        expect(o(s), SoruOlayi.okul, reason: s);
      }
      for (final s in ['DYK bitti', "DYK'm bitti", "DYK'dan çıktım", 'dykdan çıktım', 'kurstan çıktım']) {
        expect(o(s), SoruOlayi.kurs, reason: s);
      }
      for (final s in ['etüt bitti', 'etütten çıktım', 'etütüm bitti']) {
        expect(o(s), SoruOlayi.calisma, reason: s);
      }
      expect(o('okul bitti ama çok yoruldum'), isNull);
      expect(o('okul ne zaman bitti'), isNull);
    });
  });

  group('servis', () {
    late AppDatabase db;
    late KocSoruServisi s;
    var simdi = _t(8);
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      simdi = _t(8);
      s = KocSoruServisi(db, sohbet: KocSohbetDeposu(db, clock: () => simdi), ayarOku: () async => const KocMesajAyarlari(), clock: () => simdi);
      for (final k in _gun) {
        await TakvimDeposu(db, clock: () => simdi).ekle(tur: k.tur, baslik: k.baslik, gunler: k.gunler, baslangicDk: k.baslangicDk, bitisDk: k.bitisDk);
      }
    });
    tearDown(() => db.close());
    Future<void> okulYaz() => db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'o', tarih: _t(12), ders: 'Fizik', konu: 'Optik', createdAt: simdi, updatedAt: simdi));

    test('günün akışı: DYK çıkışı → etüt çıkışı (okuldaki konuyla) → yanlışlar; içindeyken pencere açılmaz', () async {
      simdi = _t(17);
      expect((await s.guncelle())?.olay.cikis ?? false, isFalse, reason: 'DYK sürüyor');
      simdi = _t(17, 40);
      final okul = (await s.guncelle())!;
      expect(okul.olay, anyOf(SoruOlayi.okul, SoruOlayi.kurs));
      expect((await s.acilacakSoru())!.id, okul.id);
      await s.acildiYaz(okul);
      expect(await s.acilacakSoru(), isNull, reason: 'pencere bir kez açılır');
      await okulYaz();
      await db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'k', tarih: _t(17), ders: 'Kimya', konu: 'Mol', yer: const Value('dyk'), createdAt: simdi, updatedAt: simdi));
      await s.cevapla(okul.id);
      simdi = _t(19, 55);
      expect((await s.guncelle())?.olay.cikis ?? false, isFalse, reason: 'etüt arası');
      simdi = _t(20, 55);
      final etut = (await s.guncelle())!;
      expect(etut.olay, SoruOlayi.calisma);
      expect(etut.metin, allOf(contains('Etüt 2 bitti'), contains('Optik')));
      final e2 = (await TakvimDeposu(db).hepsi()).firstWhere((k) => k.baslik == 'Etüt 2');
      await OturumPlaniDeposu(db, clock: () => simdi).yaz(gun: '2026-11-30', takvimId: e2.id, baslangicDk: 1200, bitisDk: 1250, ne: 'Optik testi', durum: PlanDurumu.tamam);
      await s.cevapla(etut.id);
      final y = (await s.guncelle())!;
      expect(y.olay, SoruOlayi.yanlis);
      expect(y.metin, contains('Yanlış çıkan'));
      await s.cevapla(y.id);
      expect((await s.guncelle())?.olay, isNot(SoruOlayi.yanlis));
    });

    test('"etütten çıktım" deyince saat beklenmez; "şimdi değil" denmiş soru geri gelir; yazılmışsa null', () async {
      simdi = _t(17, 40);
      final a = (await s.ciktim(SoruOlayi.okul))!;
      await s.gec(a.id);
      expect((await s.ciktim(SoruOlayi.okul))!.id, a.id);
      await okulYaz();
      expect(await s.ciktim(SoruOlayi.okul), isNull);
      simdi = _t(20, 40);
      expect((await s.ciktim(SoruOlayi.calisma))!.metin, contains('Etüt 2'));
    });

    test('geri yüklenen veritabanı: bildirim izni yeniden sorulur, eski telefonun beklettiği bildirimler düşer', () async {
      await db.into(db.appMeta).insert(AppMetaCompanion.insert(metaKey: 'bildirim.izin_soruldu', metaValue: '1'));
      await db.customInsert("INSERT INTO koc_bildirimler (id, bildirim_no, sablon, metin, zaman, durum) VALUES ('a', 5200, 'okul_donusu', 'x', 1, 'planli'), ('b', 5201, 'okul_donusu', 'x', 1, 'gonderildi')");
      await geriYuklemeSonrasi(db);
      expect(await (db.select(db.appMeta)..where((m) => m.metaKey.equals('bildirim.izin_soruldu'))).get(), isEmpty);
      expect([for (final r in await db.customSelect('SELECT durum FROM koc_bildirimler ORDER BY id').get()) r.read<String>('durum')], ['iptal', 'gonderildi']);
    });
  });

  group('ekranlar', () {
    Future<(AppDatabase, SahteSes)> kur(WidgetTester t, Widget w, {DateTime? simdi, Future<void> Function(AppDatabase)? once}) async {
      final db = AppDatabase(NativeDatabase.memory());
      final ses = SahteSes();
      t.view.physicalSize = const Size(1200, 4000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        await gorevleriKapat(db);
        await once?.call(db);
      });
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => simdi ?? _t(21)),
        sesMotoruProvider.overrideWithValue(ses),
        sesAktifProvider.overrideWithValue(true),
      ]);
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        c.dispose();
        await t.runAsync(db.close);
      });
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)))));
      return (db, ses);
    }

    Future<void> otur(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> program(AppDatabase db) async {
      for (final k in _gun) {
        await TakvimDeposu(db).ekle(tur: k.tur, baslik: k.baslik, gunler: k.gunler, baslangicDk: k.baslangicDk, bitisDk: k.bitisDk);
      }
    }

    testWidgets('okul formu sesle dolar; elle yazılan korunur; dünkü konu tek dokunuş; gün notu kaydolur', (t) async {
      const soru = KocSoru(olay: SoruOlayi.okul, anahtar: 'okul:2026-11-30', metin: 'Günün nasıl geçti?');
      final (db, ses) = await kur(t, KocFormu(soru: soru, kapat: () {}), once: (db) async {
        await program(db);
        await db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'dun', tarih: DateTime(2026, 11, 27, 12), ders: 'Fizik', konu: 'Tork', createdAt: _t(1), updatedAt: _t(1)));
      });
      await otur(t);
      expect(find.text('Yine Tork'), findsOneWidget);
      await t.tap(find.text('Yine Tork'));
      await t.pump();
      await t.tap(find.text('Sesle anlat'));
      await otur(t);
      ses.olay(const SesKismi('Yorucuydu matematikte'));
      ses.olay(const SesSon('Yorucuydu matematikte türev gördük fizikte optik işledik'));
      await t.pump();
      expect(t.widget<TextField>(find.byKey(const Key('form-konu-0'))).controller!.text, 'Türev');
      expect(t.widget<TextField>(find.byKey(const Key('form-konu-1'))).controller!.text, 'Tork', reason: 'öğrencinin seçtiği');
      expect(t.widget<TextField>(find.byKey(const Key('form-gun'))).controller!.text, 'Yorucuydu');
      await t.tap(find.byKey(const Key('form-kaydet')));
      await otur(t);
      final o = (await t.runAsync(() => (db.select(db.okuldaIslenen)..where((o) => o.id.isNotValue('dun'))).get()))!;
      expect({for (final x in o) (x.ders, x.konu)}, {('Matematik', 'Türev'), ('Fizik', 'Tork')});
      final g = (await t.runAsync(() => db.select(db.kocGunluk).get()))!.single;
      expect((g.gun, g.metin, g.kaynak), ('2026-11-30', 'Yorucuydu', 'ogrenci_dedi'));
    });

    testWidgets('art arda iki etüt tek cevapla yazılır, ardından yanlışlar sorulur', (t) async {
      String anahtar = '';
      final (db, _) = await kur(t, Consumer(builder: (c, ref, _) => KocFormu(soru: KocSoru(olay: SoruOlayi.calisma, anahtar: anahtar, metin: 'Ne çalıştın?'), kapat: () {})), once: (db) async {
        await program(db);
        final e2 = (await TakvimDeposu(db).hepsi()).firstWhere((k) => k.baslik == 'Etüt 2');
        anahtar = 'calisma:etut:${e2.id}:2026-11-30';
      });
      await otur(t);
      expect(find.text('Bitirdim'), findsOneWidget);
      await t.tap(find.text('Bitirdim'));
      await t.enterText(find.byKey(const Key('form-metin')), 'Optik testi');
      await t.pump();
      await t.tap(find.byKey(const Key('form-kaydet')));
      await otur(t);
      final p = (await t.runAsync(() => OturumPlaniDeposu(db).hepsi(bas: '2026-11-30')))!;
      expect([for (final x in p) (x.durum, x.ne)], [(PlanDurumu.tamam, 'Optik testi'), (PlanDurumu.tamam, 'Optik testi')]);
    });

    testWidgets('yanlış sorusunun düğmeleri; "Çıkmadı" kapatır', (t) async {
      late KocSoru s;
      var kapandi = false;
      final (db, _) = await kur(t, Builder(builder: (c) => KocSoruyor(soru: s, kapat: () => kapandi = true)), once: (db) async {
        s = (await KocSoruServisi(db, sohbet: KocSohbetDeposu(db), ayarOku: () async => const KocMesajAyarlari(), clock: () => _t(21)).sor(yanlisSorusu('calisma:x')))!;
      });
      expect(find.text('Fotoğraf çek'), findsOneWidget);
      expect(find.byKey(const Key('koc-soru-cevap')), findsNothing);
      await t.tap(find.byKey(const Key('yanlis-yok')));
      await otur(t);
      expect(kapandi, isTrue);
      expect((await t.runAsync(() => db.select(db.kocTakipler).getSingle()))!.durum, 'cevaplandi');
    }, skip: false);

    testWidgets('eksik saat kartı: girilmeyenleri sayar, "Yok" denen bir daha sorulmaz', (t) async {
      final (_, _) = await kur(t, const SaatEksikKarti(), once: (db) => TakvimDeposu(db).ekle(tur: TakvimTuru.ders, baslik: 'Okul', gunler: haftaIci, baslangicDk: 480, bitisDk: 960));
      await otur(t);
      expect(find.byKey(const Key('saat-ekle-ders')), findsNothing);
      expect(find.byKey(const Key('saat-ekle-dyk')), findsOneWidget);
      await t.tap(find.byKey(const Key('saat-yok-etut')));
      await otur(t);
      expect(find.byKey(const Key('saat-ekle-etut')), findsNothing);
      await t.tap(find.byKey(const Key('saat-ekle-dyk')));
      await otur(t);
      expect(find.text('Başlangıç 16:00'), findsOneWidget);
      await t.tap(find.text('Kaydet'));
      await otur(t);
      expect(find.byKey(const Key('saat-eksik')), findsNothing);
    });

    testWidgets('aynı sorunun penceresi iki kez açılmaz', (t) async {
      late BuildContext c;
      await kur(t, Builder(builder: (x) {
        c = x;
        return const SizedBox(height: 10);
      }));
      const s = KocSoru(olay: SoruOlayi.uyku, anahtar: 'uyku:2026-11-30', metin: 'Kaç saat uyudun?');
      kocFormuAc(c, s);
      kocFormuAc(c, s);
      await otur(t);
      expect(find.byType(KocFormu), findsOneWidget);
    });
  });
}
