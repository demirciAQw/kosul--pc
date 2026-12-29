import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/routes.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_cizelge_deposu.dart';
import 'package:kocum/features/koc/data/koc_form_kaydi.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/gun_cizelgesi.dart';
import 'package:kocum/features/koc/domain/koc_cizelge.dart';
import 'package:kocum/features/koc/domain/koc_gunluk.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_takvimi_screen.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/takvim/data/oturum_plani_deposu.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'koc_cizelge_test.dart' show KlasorMedya;

/// Salı akşamı. Bütün dersler ve kayıtlar uydurmadır.
final _simdi = DateTime(2026, 12, 22, 21);
final _gun = DateTime(2026, 12, 22);

TakvimKalemi _ders(String ad, int bas, int bit, {int gunler = haftaIci, TakvimTuru tur = TakvimTuru.ders}) =>
    TakvimKalemi(id: '$ad$bas', tur: tur, baslik: ad, gunler: gunler, baslangicDk: bas, bitisDk: bit);

final _program = [
  _ders('Matematik', 510, 550), _ders('Matematik', 560, 600), _ders('Fizik', 610, 650), _ders('Kimya', 660, 700), //
  _ders('Matematik', 710, 750), _ders('DYK Fizik', 930, 1000),
];

/// Telefonun dosya seçicisi yerine verilen dosyaları döner.
class _Secici extends Fake with MockPlatformInterfaceMixin implements FilePicker {
  _Secici(this.dosyalar);
  final List<PlatformFile> dosyalar;
  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #pickFiles ? Future<FilePickerResult?>.value(FilePickerResult(dosyalar)) : super.noSuchMethod(i);
}

void main() {
  group('görünüm (saf)', () {
    test('dersler programdan, konular kayıttan; art arda aynı ders tek satır', () {
      final l = gunCizelgesi(gun: _gun, simdi: _simdi, takvim: _program, okul: [
        OkulKaydi(id: 'o1', tarih: _gun, ders: 'AYT Matematik', konu: 'Türev'),
        OkulKaydi(id: 'o2', tarih: _gun, ders: 'Fizik', konu: 'Tork', dyk: true),
        OkulKaydi(id: 'o3', tarih: _gun, ders: 'Tarih', konu: 'Tanzimat'),
        OkulKaydi(id: 'o4', tarih: _gun, ders: 'Müzik', konu: 'Nota', basDk: 780, bitDk: 820),
      ], bosZaman: const [
        BosZamanSatiri(id: 'b1', ne: 'Boş Kimya dersi: kitap okudum', etiketler: ['ders']),
        BosZamanSatiri(id: 'b2', ne: 'Basketbol', sure: '1:00'),
      ]);
      expect([for (final s in l) (s.bas == null ? null : saatMetni(s.bas!.hour * 60 + s.bas!.minute), s.baslik, s.girdiler.map((g) => g.metin).join('|'), s.bekliyor)], [
        ('08:30', 'Matematik', 'Türev', false),
        ('10:10', 'Fizik', '', true),
        ('11:00', 'Kimya', 'boş geçti: kitap okudum', false),
        // Aynı ders sabah yazıldı: öğleden önceki ikinci saat ayrıca beklenmez.
        ('11:50', 'Matematik', '', false),
        ('13:00', 'Müzik', 'Nota', false),
        ('15:30', 'DYK Fizik', 'Tork', false),
        (null, 'Tarih', 'Tanzimat', false),
        (null, 'Boş zaman', 'Basketbol, 1:00', false),
      ]);
      expect(l.first.bit, DateTime(2026, 12, 22, 10));
    });

    test('saatli kayıt kendi saatindeki derse girer', () {
      final l = gunCizelgesi(gun: _gun, simdi: _simdi, takvim: _program, okul: [OkulKaydi(id: 'o', tarih: _gun, ders: 'Matematik', konu: 'İntegral', basDk: 710, bitDk: 750)]);
      expect([for (final s in l) if (s.girdiler.isNotEmpty) s.bas!.hour], [11]);
    });

    test('gelmemiş saat ve eski haftanın boş programı yazılmaz', () {
      expect(gunCizelgesi(gun: _gun, simdi: DateTime(2026, 12, 22, 10, 15), takvim: _program).map((s) => s.baslik), ['Matematik', 'Fizik']);
      final eski = DateTime(2026, 12, 8);
      expect(gunCizelgesi(gun: eski, simdi: _simdi, takvim: _program), isEmpty);
      expect(gunCizelgesi(gun: eski, simdi: _simdi, takvim: _program, okul: [OkulKaydi(id: 'o', tarih: eski, ders: 'Fizik', konu: 'Optik')]).single.baslik, 'Fizik');
    });

    test('"Okul" diye tek kalem girildiyse konular onun altına gelir', () {
      final l = gunCizelgesi(gun: _gun, simdi: _simdi, takvim: [_ders('Okul', 510, 910)], okul: [OkulKaydi(id: 'o', tarih: _gun, ders: 'Fizik', konu: 'Optik')]);
      expect((l.single.baslik, l.single.girdiler.single.metin), ('Okul', 'Fizik: Optik'));
    });

    test('"Okul" kalemi: saatli kayıt da altına gelir', () {
      final l = gunCizelgesi(gun: _gun, simdi: _simdi, takvim: [_ders('Okul', 510, 910)], okul: [OkulKaydi(id: 'o', tarih: _gun, ders: 'Fizik', konu: 'Optik', basDk: 610, bitDk: 650)]);
      expect(l.single.girdiler.single.metin, 'Fizik: Optik');
    });

    test('boş geçen ders kendi saatinde ve türünde görünür', () {
      List<String> bos(List<String> etiketler) => [
            for (final s in gunCizelgesi(gun: _gun, simdi: _simdi, takvim: _program, bosZaman: [BosZamanSatiri(id: 'b', ne: 'Boş ${etiketler.contains('dyk') ? 'Fizik' : 'Matematik'} dersi', etiketler: ['ders', ...etiketler])]))
              if (s.girdiler.isNotEmpty) '${s.bas!.hour} ${s.baslik}',
          ];
      expect(bos([]), ['8 Matematik']);
      expect(bos(['11:50']), ['11 Matematik']);
      expect(bos(['dyk']), ['15 DYK Fizik']);
    });

    test('yapılmayan ve sonucu bilinmeyen etüt koça olduğu gibi gider', () {
      final etut = _ders('Akşam etüdü', 1110, 1160, tur: TakvimTuru.etut);
      String metin(PlanDurumu d, {DateTime? simdi}) => cizelgeMetni(
            gunCizelgesi(gun: _gun, simdi: simdi ?? _simdi, calismalar: calismaSaatleri([etut], [OturumPlani(id: 'p', gun: '2026-12-22', baslangicDk: 1110, bitisDk: 1160, takvimId: etut.id, ne: 'föy', durum: d)], _gun)),
            bas: DateTime(2026, 12, 22, 18), son: simdi ?? _simdi, planAyrintisi: false);
      final yarin = DateTime(2026, 12, 23, 9);
      expect(metin(PlanDurumu.yapilmadi, simdi: yarin), contains('Akşam etüdü: föy, yapmadı'), reason: 'dünkü etüt başka bölümde gitmez');
      expect(metin(PlanDurumu.planli, simdi: yarin), contains('föy (planlıydı, sonucu belli değil)'));
      expect(metin(PlanDurumu.yapilmadi), contains('18:00–21:00'), reason: 'yapılmayan etüt boşluğu kapatmaz');
    });

    test('etüt, oturum, blok ve notlar saat sırasında; kopya bloklar yinelenmez', () {
      final etut = _ders('Akşam etüdü', 1110, 1160, tur: TakvimTuru.etut);
      final plan = OturumPlani(id: 'p', gun: '2026-12-22', baslangicDk: 1110, bitisDk: 1160, takvimId: etut.id, ne: 'föy', durum: PlanDurumu.yarim, sonuc: '10 soru');
      final l = gunCizelgesi(
        gun: _gun,
        simdi: _simdi,
        calismalar: calismaSaatleri([etut], [plan], _gun),
        oturumlar: [BitenOturum(id: 's', bas: DateTime(2026, 12, 22, 18, 35), bit: DateTime(2026, 12, 22, 19), dersler: const {'AYT Fizik'}, bolumler: const ['Tork testi, 8 doğru 2 yanlış 0 boş'])],
        bloklar: [
          CizelgeKaydi(id: 'u', baslangic: DateTime(2026, 12, 21, 23, 50), bitis: DateTime(2026, 12, 22, 6, 45), tur: CizelgeTuru.uyku, kaynak: CizelgeKaynagi.ogrenciDedi),
          CizelgeKaydi(id: 'oturum:s', baslangic: DateTime(2026, 12, 22, 18, 35), bitis: DateTime(2026, 12, 22, 19), tur: CizelgeTuru.calisma, kaynak: CizelgeKaynagi.oturum),
          CizelgeKaydi(id: 'c', baslangic: DateTime(2026, 12, 22, 16), bitis: DateTime(2026, 12, 22, 17), tur: CizelgeTuru.calisma, kaynak: CizelgeKaynagi.ogrenciDedi, ders: 'Kimya', aciklama: '30 soru'),
        ],
        notlar: const [GunlukNotu(id: 'n', gun: '2026-12-22', tur: GunlukTuru.gun, metin: 'yorgundu', kaynak: GunlukKaynagi.cikarim)],
      );
      expect([for (final s in l) '${s.baslik}: ${s.girdiler.single.metin}'], ['Uyku: ', 'Çalışma: Kimya: 30 soru', 'Akşam etüdü: föy, yarım kaldı, 10 soru', 'Oturum: AYT Fizik: Tork testi, 8 doğru 2 yanlış 0 boş', 'Günün notu: yorgundu']);
      final m = cizelgeMetni(l, bas: _gun, son: _simdi, planAyrintisi: false);
      expect(m, contains('- 18:30–19:20 Akşam etüdü\n'), reason: 'bugünkü etüdün içeriği Çalışma saatleri bölümünde');
      expect(cizelgeMetni(l, bas: _gun, son: _simdi), contains('- 18:30–19:20 Akşam etüdü: föy, yarım kaldı, 10 soru\n'));
      expect(m, isNot(contains('ÇELİŞKİ')), reason: 'etüt içindeki oturum çelişki değildir');
      expect(m, isNot(contains('yorgundu')), reason: 'notlar koça kendi bölümünde gider');
    });

    test('koça giden metin: yazılmamış dersler tek satır, kimlikler düzeltmek için var', () {
      final l = gunCizelgesi(gun: _gun, simdi: _simdi, takvim: _program, okul: [OkulKaydi(id: 'o1', tarih: _gun, ders: 'Fizik', konu: 'Optik', notAldi: true)]);
      expect(cizelgeMetni(l, bas: DateTime(2026, 12, 22, 8), son: _simdi), '''
- 08:30–10:00 programda 1 ders, ne işlendiği yazılmadı
- 10:10–10:50 Fizik: [o1] Optik (not aldı)
- 11:00–12:30 programda 2 ders, ne işlendiği yazılmadı
- 15:30–16:40 programda 1 ders, ne işlendiği yazılmadı
Bilinmeyen aralıklar (uydurma, uygun anda sor): 12:30–15:30, 16:40–21:00''');
    });
  });

  group('kayıt', () {
    late AppDatabase db;
    late KocCizelgeDeposu depo;
    late KocAracYurutucu y;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      depo = KocCizelgeDeposu(db, clock: () => _simdi);
      y = KocAracYurutucu(
        db: db,
        araclar: KocAraclari(db, kanal: 'uygulama', clock: () => _simdi),
        takvim: TakvimDeposu(db, clock: () => _simdi),
        yapilacak: YapilacakDeposu(db, clock: () => _simdi),
        kutuphane: DriftLibraryRepository(db),
        anlik: DriftAnlikRepository(db),
        gizli: KocGizliDeposu(db, clock: () => _simdi),
        clock: () => _simdi,
      );
    });
    tearDown(() => db.close());
    Future<KocAracCevabi> koc(String ad, Map<String, Object?> g) => y.calistir(ad, g, oturum: 't');
    Future<List<String>> satirlar() async => [for (final s in await depo.gun(_gun)) '${s.baslik}: ${s.girdiler.map((g) => g.metin).join('|')}'];

    test('telefon formu, koç ve öğrenci aynı çizelgede görünür; hiçbir şey iki kez yazılmaz', () async {
      final takvim = TakvimDeposu(db, clock: () => _simdi);
      await takvim.ekle(tur: TakvimTuru.ders, baslik: 'Fizik', gunler: herGun, baslangicDk: 540, bitisDk: 580);
      await takvim.ekle(tur: TakvimTuru.ders, baslik: 'DYK Kimya', gunler: herGun, baslangicDk: 930, bitisDk: 1000);
      await KocFormKaydi(db, clock: () => _simdi).dersler(_gun, const [DersCevabi(ders: 'Fizik', konu: 'Optik')]);
      await koc('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'Kimya', 'konu': 'Mol', 'dyk': true});
      await koc('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'Fizik', 'konu': 'optik'});
      await koc('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'Müzik', 'konu': 'Nota', 'saat': '10:00-10:40'});
      await koc('cizelge_yaz', {'baslangic': '2026-12-22T17:00', 'bitis': '2026-12-22T17:30', 'tur': 'yol', 'kaynak': 'ogrenci_dedi', 'guven': 2});
      await depo.cizelgeEkle(baslangic: DateTime(2026, 12, 22, 19), bitis: DateTime(2026, 12, 22, 20), tur: CizelgeTuru.calisma, ders: 'Biyoloji', aciklama: '25 soru', kaynak: CizelgeKaynagi.ogrenciDedi);
      expect(await satirlar(), ['Fizik: Optik', 'Müzik: Nota', 'DYK Kimya: Mol', 'Yol: ', 'Çalışma: Biyoloji: 25 soru']);
      expect((await koc('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'X', 'konu': 'Y', 'saat': '11:00'})).hata, isTrue);
    });

    test('koç başlangıcı düzeltir; öğrencinin düzelttiği onun sözü olur; silinen gelmez', () async {
      await koc('cizelge_yaz', {'baslangic': '2026-12-22T15:00', 'bitis': '2026-12-22T16:00', 'tur': 'calisma', 'aciklama': 'test', 'kaynak': 'cikarim', 'guven': 1});
      var b = (await depo.gun(_gun)).single.girdiler.single.blok!;
      expect((await koc('cizelge_duzelt', {'id': b.id, 'baslangic': '2026-12-22T15:20'})).hata, isFalse);
      expect((await koc('cizelge_duzelt', {'id': b.id, 'baslangic': '2026-12-22T17:00'})).hata, isTrue, reason: 'bitişten sonra');
      expect((await koc('cizelge_duzelt', {'id': b.id, 'baslangic': '2026-12-23T17:00', 'bitis': '2026-12-23T18:00'})).hata, isTrue, reason: 'gelecek');
      b = (await depo.gun(_gun)).single.girdiler.single.blok!;
      expect(b.baslangic, DateTime(2026, 12, 22, 15, 20));
      await depo.cizelgeYerineYaz(b.id, baslangic: b.baslangic, bitis: b.bitis, tur: CizelgeTuru.calisma, aciklama: '12 soru', ders: 'Kimya');
      b = (await depo.gun(_gun)).single.girdiler.single.blok!;
      expect((b.aciklama, b.ders, b.kaynak), ('12 soru', 'Kimya', CizelgeKaynagi.elle));
      // Eliyle yazdığını koç değiştirirse sohbette görünür.
      expect((await koc('cizelge_duzelt', {'id': b.id, 'bitis': '2026-12-22T16:10'})).ozet, isNotNull);
      await depo.cizelgeSil(b.id);
      expect(await depo.gun(_gun), isEmpty);
    });

    test('takvim sonradan değişse de geçmiş etüt kendi saatiyle durur', () async {
      final planlar = OturumPlaniDeposu(db, clock: () => _simdi);
      await planlar.yaz(gun: '2026-12-21', takvimId: 'silinmis', baslangicDk: 1110, bitisDk: 1160, ne: 'föy', durum: PlanDurumu.tamam);
      final s = (await depo.gun(DateTime(2026, 12, 21))).single;
      expect((s.baslik, s.bas, s.girdiler.single.metin), ('Etüt', DateTime(2026, 12, 21, 18, 30), 'föy, tamamladı'));
    });

    test('oturumun her bölümü kendi sonucuyla; boş eski gün sorulmaz', () async {
      await db.into(db.studySessions).insert(StudySessionsCompanion.insert(id: 's', status: 'completed', startedAt: DateTime(2026, 12, 22, 16), endedAt: Value(DateTime(2026, 12, 22, 17))));
      for (final (i, ad, d) in [(0, 'Türev testi', 9), (1, 'Limit testi', 2)]) {
        await db.into(db.sessionItems).insert(SessionItemsCompanion.insert(id: 'i$i', sessionId: 's', label: ad, pages: const [], sortOrder: i, subject: const Value('AYT Matematik'), correct: Value(d), wrong: Value(10 - d), blank: const Value(0)));
      }
      final s = (await depo.gun(_gun)).single;
      expect([for (final g in s.girdiler) g.metin], ['Türev testi, 9 doğru 1 yanlış 0 boş', 'Limit testi, 2 doğru 8 yanlış 0 boş']);
      expect((await koc('gunluk_oku', {'bas': '2026-10-01', 'bit': '2026-10-01'})).metin, isNot(contains('Bilinmeyen')));
    });

    test('koçun saati öğrencininkini ezmez; aynı konu başka saatte yeni kayıttır', () async {
      await depo.okulEkle(tarih: _gun, ders: 'Matematik', konu: 'Türev', basDk: 510, bitDk: 550);
      await koc('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'Matematik', 'konu': 'Türev', 'saat': '11:50-12:30'});
      expect([for (final o in await depo.okul(bas: _gun)) o.basDk], [510, 710]);
    });

    test('tek gün gunluk_oku: çizelge ve notlar, okul kaydı bir kez', () async {
      await depo.okulEkle(tarih: _gun, ders: 'Fizik', konu: 'Optik');
      await koc('gunluk_yaz', {'gun': '2026-12-22', 'tur': 'gun', 'metin': 'iyi geçti', 'kaynak': 'ogrenci_dedi'});
      final m = (await koc('gunluk_oku', {'bas': '2026-12-22', 'bit': '2026-12-22'})).metin;
      expect('Optik'.allMatches(m), hasLength(1));
      expect(m, contains('iyi geçti'));
    });

    test('koçtan gizli ders notunun varlığı koça gitmez, öğrenci görür', () async {
      await db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'o', tarih: _gun, ders: 'Fizik', konu: 'Optik', notAldi: const Value(true), notId: const Value('n1'), createdAt: _simdi, updatedAt: _simdi));
      await KocGizliDeposu(db, clock: () => _simdi).ekle('study_notes', 'n1');
      expect((await depo.gun(_gun)).single.girdiler.single.metin, 'Optik');
      Future<String> metin() async => (await koc('gunluk_oku', {'bas': '2026-12-22', 'bit': '2026-12-22'})).metin;
      expect(await metin(), isNot(contains('not')), reason: 'gizli notun varlığı söylenmez');
      await KocGizliDeposu(db, clock: () => _simdi).kaldir('study_notes', 'n1');
      expect(await metin(), contains('Optik (notu kayıtlı)'));
    });
  });

  group('ekran', () {
    Future<AppDatabase> kur(WidgetTester t, {Future<void> Function(AppDatabase)? once}) async {
      final db = AppDatabase(NativeDatabase.memory());
      final c = ProviderContainer(overrides: [appDatabaseProvider.overrideWithValue(db), clockProvider.overrideWithValue(() => _simdi)]);
      // 360 dp genişlik: dar telefonda taşmamalı.
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        c.dispose();
        await t.runAsync(db.close);
      });
      await t.runAsync(() async {
        await TakvimDeposu(db, clock: () => _simdi).ekle(tur: TakvimTuru.ders, baslik: 'Fizik', gunler: herGun, baslangicDk: 540, bitisDk: 580);
        await TakvimDeposu(db, clock: () => _simdi).ekle(tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: herGun, baslangicDk: 1110, bitisDk: 1160);
        await once?.call(db);
      });
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: KocTakvimiScreen())));
      return db;
    }

    Future<void> otur(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    testWidgets('derse dokunup işlenen yazılır, "Ekle" ile çalışma eklenir', (t) async {
      final db = await kur(t);
      await otur(t);
      expect(find.text('09:00–09:40'), findsOneWidget);
      await t.tap(find.text('Fizik'));
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-kaydet')));
      await otur(t);
      expect(find.text('Ne işlediğinizi yaz.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('cizelge-ne')), 'Optik');
      await t.tap(find.byKey(const Key('cizelge-kaydet')));
      await otur(t);
      final o = (await t.runAsync(() => db.select(db.okuldaIslenen).getSingle()))!;
      expect((o.ders, o.konu, o.yer, o.basDk, o.bitDk, o.kaynak), ('Fizik', 'Optik', 'okul', 540, 580, 'ben'));
      expect(find.textContaining('Optik'), findsOneWidget);

      await t.tap(find.byKey(const Key('cizelge-ekle')));
      await otur(t);
      await t.enterText(find.byKey(const Key('cizelge-ne')), '30 soru çözdüm');
      await t.tap(find.byKey(const Key('cizelge-kaydet')));
      await otur(t);
      expect(find.text('20:00–21:00'), findsOneWidget);
      expect(find.textContaining('30 soru çözdüm'), findsOneWidget);

      // Aynı kayıt düzelir ve silinir.
      await t.tap(find.textContaining('30 soru çözdüm'));
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-sil')));
      await otur(t);
      expect(find.textContaining('30 soru çözdüm'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('takip edilecek dosya: rafa girer, istek hazır yazılır, gönderilmez; okunamayan tür yalnız saklanır', (t) async {
      final db = AppDatabase(NativeDatabase.memory());
      final klasor = (await t.runAsync(() => Directory.systemTemp.createTemp('koc_takip')))!;
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _simdi),
        mediaStorageProvider.overrideWithValue(KlasorMedya(klasor)),
      ]);
      final yol = GoRouter(initialLocation: '/', routes: [
        GoRoute(path: '/', builder: (_, _) => const KocTakvimiScreen()),
        GoRoute(path: AppRoutes.koc, builder: (_, _) => const Scaffold(body: Text('SOHBET'))),
      ]);
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        yol.dispose();
        c.dispose();
        await t.runAsync(() async {
          await db.close();
          await klasor.delete(recursive: true);
        });
      });
      await t.runAsync(() async {
        await File('${klasor.path}/plan.txt').writeAsString('Pazartesi: Türev testi 5');
        await File('${klasor.path}/ses.mp3').writeAsBytes(List.filled(64, 0));
      });
      c.listen(kocYazilacakProvider, (_, _) {});
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp.router(routerConfig: yol)));
      await otur(t);

      Future<void> ekle(String ad, int boyut) async {
        FilePicker.platform = _Secici([PlatformFile(name: ad, size: boyut, path: '${klasor.path}/$ad')]);
        await t.tap(find.byKey(const Key('cizelge-dosya')));
        await otur(t);
        await t.tap(find.byKey(const Key('koc-ek-dosya')));
        for (var i = 0; i < 6; i++) {
          await otur(t);
        }
      }

      await ekle('ses.mp3', 64);
      expect(find.text('SOHBET'), findsNothing);
      expect(c.read(kocYazilacakProvider), isNull);
      await ekle('plan.txt', 25);
      expect(find.text('SOHBET'), findsOneWidget);
      final raf = (await t.runAsync(() => db.select(db.kocDosyalar).get()))!;
      expect({for (final r in raf) r.ad: r.rafta}, {'ses.mp3': true, 'plan.txt': true});
      final istek = c.read(kocYazilacakProvider)!;
      expect(istek.ekler, [raf.firstWhere((r) => r.ad == 'plan.txt').yol]);
      expect(istek.metin, allOf(startsWith('Bu dosyayı takip et'), contains('Her akşam bana bunu soran bir görev'), contains('günlük çizelgeme bak')));
      expect(await t.runAsync(() => db.select(db.kocSohbet).get()), isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('ders boş geçti: konu olarak değil boş ders olarak yazılır; etüt kendi formunu açar', (t) async {
      final db = await kur(t);
      await otur(t);
      await t.tap(find.text('Fizik'));
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-bos')));
      await t.pump();
      await t.tap(find.byKey(const Key('cizelge-kaydet')));
      await otur(t);
      expect(await t.runAsync(() => db.select(db.okuldaIslenen).get()), isEmpty);
      expect(find.textContaining('boş geçti'), findsOneWidget);

      await t.tap(find.text('Akşam etüdü'));
      await otur(t);
      await t.enterText(find.byKey(const Key('calisma-ne')), 'Fizik föyü');
      await t.tap(find.byKey(const Key('calisma-kaydet')));
      await otur(t);
      final p = (await t.runAsync(() => OturumPlaniDeposu(db).hepsi(bas: '2026-12-22')))!;
      expect(p.single.ne, 'Fizik föyü');
      expect(find.textContaining('Fizik föyü'), findsOneWidget);
    });

    testWidgets('elle eklenen okul kaydına saat uydurulmaz: kendi dersine girer', (t) async {
      final db = await kur(t);
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-ekle')));
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-tur-Okul')));
      await t.pump();
      await t.enterText(find.byKey(const Key('cizelge-ders')), 'Fizik');
      await t.enterText(find.byKey(const Key('cizelge-ne')), 'Optik');
      await t.tap(find.byKey(const Key('cizelge-kaydet')));
      await otur(t);
      expect((await t.runAsync(() => db.select(db.okuldaIslenen).getSingle()))!.basDk, isNull);
      expect(find.text('Ne işlediğinizi yaz'), findsNothing);
      expect(find.text('Saati yazılmayanlar ve notlar'), findsNothing);
    });

    testWidgets('önceki güne geçilir, gelecek gün kapalıdır', (t) async {
      await kur(t, once: (db) => KocCizelgeDeposu(db, clock: () => _simdi).okulEkle(tarih: DateTime(2026, 12, 21), ders: 'Tarih', konu: 'Tanzimat'));
      await otur(t);
      await t.tap(find.byKey(const Key('cizelge-gun-23')));
      await otur(t);
      expect(find.text('Salı 22.12'), findsOneWidget);
      await t.tap(find.byKey(const Key('cizelge-gun-21')));
      await otur(t);
      expect(find.text('Pazartesi 21.12'), findsOneWidget);
      expect(find.textContaining('Tanzimat'), findsOneWidget);
      expect(find.text('Saati yazılmayanlar ve notlar'), findsOneWidget);
    });
  });
}
