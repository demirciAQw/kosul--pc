import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/palette.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/koc/data/koc_gunluk_deposu.dart';
import 'package:kocum/features/koc/domain/koc_gunluk.dart';
import 'package:kocum/features/koc/domain/konu_durumu.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/data/oturum_plani_deposu.dart';
import 'package:kocum/features/takvim/data/sabit_program_tasima.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/sabit_program.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';
import 'package:kocum/features/yapilacaklar/presentation/yapilacaklar_screen.dart';

final _simdi = DateTime(2026, 11, 30, 12); // Pazartesi

Future<AppDatabase> _ac() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

Yapilacak _y(String ad, {DateTime? bas, DateTime? son, bool herGun = false, Set<String> biten = const {}, bool hatirlat = true, YapilacakDurumu durum = YapilacakDurumu.acik}) => Yapilacak(
    id: ad, baslik: ad, tur: YapilacakTuru.odev, durum: durum, createdAt: DateTime(2026, 11), baslangic: bas, sonTarih: son, herGun: herGun, bitenGunler: biten, otomatikHatirlat: hatirlat);

void main() {
  group('uzun ödev hatırlatmaları', () {
    List<(int, int, String)> h(Yapilacak y, {int gun = 30}) => [for (final x in yapilacakHatirlatmalari([y], _simdi, saatDk: 18 * 60, gun: gun)) (x.zaman.month, x.zaman.day, x.metin)];

    test('başlangıç günü, haftada bir, 7-3-1 gün kala, son gün ve ertesi gün', () {
      expect(h(_y('Proje', bas: DateTime(2026, 12, 2), son: DateTime(2026, 12, 20))), [
        (12, 2, 'Proje: bugün başlıyor, bitişe 18 gün'),
        (12, 6, 'Proje: bitişe 14 gün'),
        (12, 13, 'Proje: bitişe 7 gün'),
        (12, 17, 'Proje: bitişe 3 gün'),
        (12, 19, 'Proje: yarın son gün'),
        (12, 20, 'Proje: bugün son gün'),
        (12, 21, 'Proje: süresi dün doldu'),
      ]);
    });

    test('her günkü iş yapılan günde hatırlatmaz; bitince biter; kapalıysa ve tarihsizse hiç yok', () {
      expect(h(_y('Paragraf', son: DateTime(2026, 12, 2), herGun: true, biten: {'2026-11-30'})), [(12, 1, 'Paragraf: bugünkü kısmı, bitişe 1 gün'), (12, 2, 'Paragraf: son gün')]);
      expect(h(_y('x', son: DateTime(2026, 12, 2), hatirlat: false)), isEmpty);
      expect(h(_y('x')), isEmpty);
      expect(h(_y('x', son: DateTime(2026, 12, 2), durum: YapilacakDurumu.bitti)), isEmpty);
    });

    test('aynı güne düşenler tek bildirimde', () {
      final l = hatirlatmaBildirimleri(yapilacakHatirlatmalari([_y('A', son: DateTime(2026, 12, 1)), _y('B', son: DateTime(2026, 12, 1))], _simdi, saatDk: 18 * 60, gun: 1));
      expect(l.last.$2, 'Ödev ve görev (2)');
      expect(l.last.$3, 'A: bugün son gün\nB: bugün son gün');
    });
  });

  group('yapılacak deposu', () {
    test('başlangıç ve bitiş saklanır; bitiş başlangıçtan önce olamaz', () async {
      final d = YapilacakDeposu(await _ac(), clock: () => _simdi);
      final id = await d.ekle(baslik: 'Proje', baslangic: DateTime(2026, 12, 1), sonTarih: DateTime(2026, 12, 20), herGun: true);
      final y = (await d.bul(id))!;
      expect((y.baslangic, y.sonTarih, y.herGun, y.otomatikHatirlat, y.basladi(_simdi)), (DateTime(2026, 12, 1), DateTime(2026, 12, 20), true, true, false));
      expect(() => d.ekle(baslik: 'x', baslangic: DateTime(2026, 12, 2), sonTarih: DateTime(2026, 12, 1)), throwsArgumentError);
      expect(() => d.guncelle(id, sonTarih: () => DateTime(2026, 11, 1)), throwsArgumentError);
    });

    test('her günkü iş yalnız o gün işaretlenir, iş açık kalır; öbürü biter', () async {
      final d = YapilacakDeposu(await _ac(), clock: () => _simdi);
      final a = await d.ekle(baslik: 'Paragraf', herGun: true), b = await d.ekle(baslik: 'Test');
      await d.isaretle((await d.bul(a))!, true);
      await d.isaretle((await d.bul(b))!, true);
      final ya = (await d.bul(a))!, yb = (await d.bul(b))!;
      expect((ya.acik, ya.isaretli(_simdi), ya.isaretli(_simdi.add(const Duration(days: 1)))), (true, true, false));
      expect((yb.acik, yb.isaretli(_simdi)), (false, true));
      await d.isaretle(ya, false);
      expect((await d.bul(a))!.isaretli(_simdi), isFalse);
    });
  });

  testWidgets('kutu mavi tiklenir ve koç hemen o iş hakkında sorar; Şimdi değil kapatır', (t) async {
    late AppDatabase db;
    await t.runAsync(() async {
      db = await _ac();
      await YapilacakDeposu(db, clock: () => _simdi).ekle(baslik: 'Kimya fasikülü', tur: YapilacakTuru.odev, sonTarih: DateTime(2026, 12, 3));
    });
    Future<void> otur() async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    await t.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _simdi),
        kocMesajVarsayilanAcikProvider.overrideWithValue(true),
      ],
      child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => const YapilacaklarScreen())])),
    ));
    await otur();
    expect(find.textContaining('3 gün kaldı'), findsOneWidget);
    await t.tap(find.byType(Checkbox));
    await otur();
    expect((await t.runAsync(() => db.select(db.yapilacaklar).getSingle()))!.durum, 'bitti');
    expect(find.textContaining('"Kimya fasikülü"'), findsOneWidget);
    expect(find.text('Zorlandım'), findsOneWidget);
    await t.tap(find.byKey(const Key('koc-soru-gec')));
    await otur();
    expect((await t.runAsync(() => db.select(db.kocTakipler).getSingle()))!.durum, 'gecti');
    await t.tap(find.textContaining('Bitenler'));
    await otur();
    final kutu = t.widget<Checkbox>(find.byType(Checkbox));
    expect((kutu.value, kutu.activeColor), (true, KocumColors.blue));
    await t.pumpWidget(const SizedBox());
    await otur(); // sorgu akışları sahte saatte kapanır; beklenmezse veritabanı kapanamaz
  });

  group('eski sabit program', () {
    test('günü ve saati açık satır taşınır, okunamayan kaybolmaz', () {
      final p = sabitProgramCoz('Hafta içi 08:30-15:10 Okul\nPzt, Çar 19:00-20:30 Akşam etüdü\nCumartesi:\n10:00 - 12:00 Dershane\nArada spor yapıyorum');
      expect([for (final k in p.kalemler) (k.baslik, k.gunler, k.bas, k.bit, k.tur)], [
        ('Okul', haftaIci, 510, 910, TakvimTuru.ders),
        ('Akşam etüdü', gunMaskesi([1, 3]), 1140, 1230, TakvimTuru.etut),
        ('Dershane', gunMaskesi([6]), 600, 720, TakvimTuru.ders),
      ]);
      expect(p.okunamayan, ['Arada spor yapıyorum']);
    });

    test('tek saat uydurma aralık olmaz; iki işli ve belirsiz satır öğrenciye kalır', () {
      const kalanlar = ['Her gün 23:00 uyku', "Pazartesi 17:00'den sonra etüt", 'Salı 06:30 kalkış', 'Cuma 14.30 kurs', 'Hafta içi 08:30-15:10 okul 17:00-19:00 etüt', 'Pzt 2-3 matematik'];
      final p = sabitProgramCoz(kalanlar.join('\n'));
      expect(p.kalemler, isEmpty);
      expect(p.okunamayan, kalanlar);
      final iyi = sabitProgramCoz("Salı 17:00'den 19:00'a kadar kurs\nPzt 08:30-12:00 ve 13:00-15:00 okul\nHer gün 23-7 uyku\nCuma 18.30 20.00 etüt");
      expect(iyi.okunamayan, isEmpty);
      expect([for (final k in iyi.kalemler) (k.bas, k.bit)], [(1020, 1140), (510, 720), (780, 900), (1380, 420), (1110, 1200)]);
    });

    test('takvimdekiyle çakışıp aynısı olmayan satır kaybolmaz', () async {
      final db = await _ac();
      final takvim = TakvimDeposu(db, clock: () => _simdi);
      await takvim.ekle(tur: TakvimTuru.diger, baslik: 'Gitar', gunler: gunMaskesi([1]), baslangicDk: 1140, bitisDk: 1200);
      await db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: 'app.settings', metaValue: jsonEncode({'fixedSchedule': 'Pzt, Sal 18:00-20:00 spor'})));
      expect(await sabitProgramiTasi(db, takvim), 1);
      expect(await sabitProgramKalani(db), ['Pzt 18:00-20:00 Spor']);
    });

    test('takvime bir kez geçer, var olanla çiftlenmez, öbür ayarlara dokunmaz; eski yedekten dönünce yeniden çalışır', () async {
      final db = await _ac();
      final takvim = TakvimDeposu(db, clock: () => _simdi);
      await takvim.ekle(tur: TakvimTuru.ders, baslik: 'Matematik', gunler: gunMaskesi([1]), baslangicDk: 520, bitisDk: 560);
      Future<void> yaz() => db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(
          metaKey: 'app.settings', metaValue: jsonEncode({'fixedSchedule': 'Hafta içi 08:30-15:10 Okul\nBelirsiz satır', 'fastPhotos': true})));
      await yaz();
      expect(await sabitProgramiTasi(db, takvim), 1);
      expect(await sabitProgramiTasi(db, takvim), 0);
      final okul = (await takvim.hepsi()).firstWhere((k) => k.baslik == 'Okul');
      expect(maskeGunleri(okul.gunler), [2, 3, 4, 5], reason: 'pazartesi takvimde zaten ayrıntılı');
      expect(await sabitProgramKalani(db), ['Belirsiz satır']);
      final j = jsonDecode((await (db.select(db.appMeta)..where((m) => m.metaKey.equals('app.settings'))).getSingle()).metaValue) as Map;
      expect((j.containsKey('fixedSchedule'), j['fastPhotos']), (false, true));
      await yaz();
      expect(await sabitProgramiTasi(db, takvim), 0, reason: 'aynı saatler çiftlenmez');
      expect(await takvim.hepsi(), hasLength(2));
      await sabitProgramKalaniTemizle(db);
      expect(await sabitProgramKalani(db), isEmpty);
    });
  });

  group('çalışma saatleri', () {
    const etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Etüt', gunler: haftaIci, baslangicDk: 1140, bitisDk: 1200);

    test('etüt için gün başına tek satır; tek seferlik çalışma ayrı', () async {
      final d = OturumPlaniDeposu(await _ac(), clock: () => _simdi);
      final a = await d.yaz(gun: '2026-11-30', takvimId: 'e', baslangicDk: 1140, bitisDk: 1200, ne: 'Optik');
      expect(await d.yaz(gun: '2026-11-30', takvimId: 'e', durum: PlanDurumu.yarim, sonuc: '10 soru kaldı'), a);
      await d.yaz(gun: '2026-11-30', baslangicDk: 600, bitisDk: 660, ne: 'Deneme');
      final l = calismaSaatleri(const [etut], await d.hepsi(bas: '2026-11-30'), _simdi, gunSayisi: 2);
      expect([for (final c in l) (c.baslik, c.ne, c.durum)], [('Çalışma', 'Deneme', PlanDurumu.planli), ('Etüt', 'Optik', PlanDurumu.yarim), ('Etüt', '', PlanDurumu.planli)]);
      expect(calismaSaatiOzeti(l, DateTime(2026, 11, 30, 21)), allOf(contains('10 soru kaldı'), contains('SONUCU BELLİ DEĞİL'), contains('NE YAPILACAĞI BELLİ DEĞİL')));
    });

    test('okul çıkışı: ilk ders bloğunun sonu; akşam kursu okul sayılmaz', () {
      const l = [
        TakvimKalemi(id: '1', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: haftaIci, baslangicDk: 510, bitisDk: 720),
        TakvimKalemi(id: '2', tur: TakvimTuru.ders, baslik: 'Kimya', gunler: haftaIci, baslangicDk: 780, bitisDk: 910),
        TakvimKalemi(id: '3', tur: TakvimTuru.ders, baslik: 'Kurs', gunler: haftaIci, baslangicDk: 1080, bitisDk: 1200),
      ];
      expect(okulCikisi(l, _simdi), DateTime(2026, 11, 30, 15, 10));
      expect(okulDersleri(l, _simdi), ['Fizik', 'Kimya']);
      expect(okulCikisi(l, DateTime(2026, 12, 5)), isNull);
    });
  });

  group('koçun takvimi ve konu durumu', () {
    test('aynı not ikinci kez yazılmaz; öğrenci düzeltince kaynağı onun sözü olur', () async {
      final d = KocGunlukDeposu(await _ac(), clock: () => _simdi);
      expect(await d.yaz(gun: '2026-11-30', ders: 'AYT Fizik', konu: 'Optik', tur: GunlukTuru.zorlandi, metin: 'ayna soruları', kaynak: GunlukKaynagi.cikarim), isTrue);
      expect(await d.yaz(gun: '2026-11-30', ders: 'Fizik', konu: 'optik', tur: GunlukTuru.zorlandi, metin: 'ayna ve mercek', kaynak: GunlukKaynagi.ogrenciDedi), isFalse);
      final n = (await d.son(bas: '2026-11-30')).single;
      expect((n.metin, n.kaynak), ('ayna ve mercek', GunlukKaynagi.ogrenciDedi));
      await d.duzelt(n.id, 'mercek');
      final gun = (await d.aralik(DateTime(2026, 11, 30), DateTime(2026, 12, 1)))['2026-11-30']!;
      expect((gun.single.baslik, gun.single.metin), ('Zorlandı: Optik', 'mercek'));
    });

    test('işlendi ama yanlış sürüyor; işlendi hiç çalışılmadı; kitapta hiç dokunulmamış', () async {
      final db = await _ac();
      Future<void> okul(String id, String ders, String konu, DateTime t) =>
          db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: id, tarih: t, ders: ders, konu: konu, createdAt: t, updatedAt: t));
      Future<void> soru(String id, String ders, String konu, DateTime t) => db.into(db.questionCards).insert(QuestionCardsCompanion.insert(
          id: id, status: 'wrong', origin: 'independent', sourceName: 'x', subject: ders, difficulty: 3, searchText: '', createdAt: t, topicText: Value(konu)));
      await okul('1', 'AYT Matematik', 'Türev', DateTime(2026, 11, 10));
      await soru('a', 'AYT Matematik', 'Türevde teğet', DateTime(2026, 11, 20));
      await soru('b', 'AYT Matematik', 'Türev', DateTime(2026, 11, 25));
      await okul('2', 'AYT Kimya', 'Gazlar', DateTime(2026, 11, 12));
      await db.into(db.books).insert(BooksCompanion.insert(id: 'k', title: '345 AYT Fizik', examType: 'AYT', subject: 'Fizik', pageCount: 300, avgQuestionsPerPage: 3, createdAt: _simdi));
      await db.into(db.contentNodes).insert(ContentNodesCompanion.insert(id: 'u', bookId: 'k', level: 'unit', title: 'Atışlar', sortOrder: 0));
      for (final i in [1, 2]) {
        await db.into(db.contentNodes).insert(ContentNodesCompanion.insert(id: 't$i', bookId: 'k', parentId: const Value('u'), level: 'topic', title: 'Test $i', sortOrder: i, pageStart: Value(40 + i)));
      }
      final l = await KocGunlukDeposu(db, clock: () => _simdi).konuDurumu(_simdi);
      expect({for (final k in l) k.konu: k.hal}, {'Türev': KonuHali.hataSuruyor, 'Gazlar': KonuHali.calisilmadi, 'Atışlar': KonuHali.soruYok});
      final atis = l.firstWhere((k) => k.konu == 'Atışlar');
      expect((atis.siradakiTest!.siradaki, atis.siradakiTest!.sayfa), ('Test 1', 41));
      expect(atis.gerekce, contains('TAHMİN'));
      expect(konuDurumOzeti(l), allOf(contains('Türev'), contains('hiç dokunulmamış konu: 1')));
    });

    test('koçtan gizlenen soru hesaba girmez', () async {
      final db = await _ac();
      for (final i in [1, 2, 3]) {
        await db.into(db.questionCards).insert(QuestionCardsCompanion.insert(
            id: 'q$i', status: 'wrong', origin: 'independent', sourceName: 'x', subject: 'AYT Fizik', difficulty: 3, searchText: '', createdAt: _simdi, topicText: const Value('Optik')));
        await db.into(db.kocGizli).insert(KocGizliCompanion.insert(id: 'question_cards:q$i', tablo: 'question_cards', satirId: 'q$i', createdAt: _simdi));
      }
      expect(await KocGunlukDeposu(db, clock: () => _simdi).konuDurumu(_simdi), isEmpty);
    });
  });
}
