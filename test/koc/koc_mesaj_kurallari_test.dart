import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/text/turkish_text.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';

// 2026-11-30 Pazartesi.
DateTime g(int saat, [int dk = 0, int gun = 30, int ay = 11]) => DateTime(2026, ay, gun, saat, dk);

KocBildirimKaydi kayit(DateTime z, {String sablon = 'anlik_yok', String durum = 'gonderildi', bool cevap = false, String metin = ''}) =>
    KocBildirimKaydi(zaman: z, sablon: sablon, durum: durum, cevaplandi: cevap ? z.add(const Duration(minutes: 5)) : null, metin: metin);

KocMesajGirdisi girdi(
  DateTime simdi, {
  KocMesajAyarlari ayar = const KocMesajAyarlari(),
  List<KocBildirimKaydi> gecmis = const [],
  DateTime? sonAnlik,
  int calisma = 0,
  int planKalan = 0,
  int? uyku,
  bool gunVerisi = true,
  List<DateTime> okul = const [],
  DateTime? oturumBitis,
  List<(DateTime, String)> takipler = const [],
  String? deneme,
}) =>
    KocMesajGirdisi(
      simdi: simdi,
      ayar: ayar,
      gecmis: gecmis,
      sonAnlik: sonAnlik,
      bugunCalismaDk: calisma,
      planKalan: planKalan,
      dunUykuDk: uyku,
      gunVerisiVar: gunVerisi,
      okulBitisleri: okul,
      sonOturumBitis: oturumBitis,
      takipler: takipler,
      denemeFotoEksik: deneme,
    );

/// Her zaman bir tetikleyici veren girdi: 3 gündür Anlık yok.
DateTime eskiAnlik(DateTime t) => t.subtract(const Duration(hours: 72));

void main() {
  group('ayarlar', () {
    test('varsayılan: telefonda açık, tablette (kısa kenar >= 600 dp) kapalı', () {
      expect(varsayilanAcikMi(411), isTrue);
      expect(varsayilanAcikMi(599.9), isTrue);
      expect(varsayilanAcikMi(600), isFalse);
      expect(KocMesajAyarlari.ayristir(null, varsayilanAcik: false).acik, isFalse);
      expect(KocMesajAyarlari.ayristir(null, varsayilanAcik: true).acik, isTrue);
      // Kaydedilmiş seçim varsayılanı ezer.
      expect(KocMesajAyarlari.ayristir('{"acik":true}', varsayilanAcik: false).acik, isTrue);
    });

    test('JSON gidiş geliş; bozuk metin varsayılana düşer', () {
      final a = KocMesajAyarlari(acik: false, siklik: MesajSikligi.sik, sessizBasla: 22 * 60, sessizBit: 6 * 60 + 30, yatma: 23 * 60, susBitis: g(9), gunlukHedefDk: 90);
      final b = KocMesajAyarlari.ayristir(a.toJson());
      expect((b.acik, b.siklik, b.sessizBasla, b.sessizBit, b.yatma, b.susBitis, b.gunlukHedefDk), (false, MesajSikligi.sik, 22 * 60, 390, 23 * 60, g(9), 90));
      expect(KocMesajAyarlari.ayristir('{bozuk').sessizBasla, 23 * 60 + 30);
      expect(KocMesajAyarlari.ayristir('{"yatma":99999,"gunluk_hedef_dk":-5}').yatma, isNull);
      expect(KocMesajAyarlari.ayristir('{"gunluk_hedef_dk":-5}').gunlukHedefDk, 120);
    });

    test('3 gün sus = şimdi + 72 saat', () {
      final a = const KocMesajAyarlari().ucGunSus(g(10));
      expect(a.susBitis, g(10).add(const Duration(hours: 72)));
      expect(a.susuyor(g(10)), isTrue);
      expect(a.susuyor(g(10).add(const Duration(hours: 72))), isFalse);
    });

    test('dkMetni', () {
      expect(dkMetni(23 * 60 + 30), '23:30');
      expect(dkMetni(7 * 60 + 5), '07:05');
    });
  });

  group('kural: kapalı', () {
    test('kapalıyken hiçbir şey yok', () {
      final k = kocMesajKarari(girdi(g(19, 30), ayar: const KocMesajAyarlari(acik: false), sonAnlik: eskiAnlik(g(19, 30))));
      expect((k.varMi, k.neden), (false, 'kapali'));
    });
  });

  group('kural: sus', () {
    test('susBitis öncesi yok, sonrası var', () {
      final ayar = const KocMesajAyarlari().ucGunSus(g(10));
      final once = g(10).add(const Duration(hours: 71));
      final sonra = g(10).add(const Duration(hours: 73)); // 03.12 11:00
      expect(kocMesajKarari(girdi(once, ayar: ayar, sonAnlik: eskiAnlik(once))).neden, 'sus');
      expect(kocMesajKarari(girdi(sonra, ayar: ayar, sonAnlik: eskiAnlik(sonra))).varMi, isTrue);
    });
  });

  group('kural: sessiz saat', () {
    test('sessizMi: gece yarısını aşan ve aşmayan aralık', () {
      expect(sessizMi(23 * 60 + 30, 23 * 60 + 30, 7 * 60), isTrue);
      expect(sessizMi(2 * 60, 23 * 60 + 30, 7 * 60), isTrue);
      expect(sessizMi(6 * 60 + 59, 23 * 60 + 30, 7 * 60), isTrue);
      expect(sessizMi(7 * 60, 23 * 60 + 30, 7 * 60), isFalse);
      expect(sessizMi(23 * 60 + 29, 23 * 60 + 30, 7 * 60), isFalse);
      expect(sessizMi(13 * 60, 13 * 60, 14 * 60), isTrue);
      expect(sessizMi(14 * 60, 13 * 60, 14 * 60), isFalse);
      expect(sessizMi(5, 100, 100), isFalse);
    });

    test('sessiz saatte yok, dışında var', () {
      for (final t in [g(23, 45), g(2), g(6, 59)]) {
        expect(kocMesajKarari(girdi(t, sonAnlik: eskiAnlik(t))).neden, 'sessiz', reason: '$t');
      }
      expect(kocMesajKarari(girdi(g(7), sonAnlik: eskiAnlik(g(7)))).varMi, isTrue);
    });

    test('ayarlanan sessiz saat uygulanır', () {
      const ayar = KocMesajAyarlari(sessizBasla: 13 * 60, sessizBit: 14 * 60);
      expect(kocMesajKarari(girdi(g(13, 30), ayar: ayar, sonAnlik: eskiAnlik(g(13, 30)))).neden, 'sessiz');
      expect(kocMesajKarari(girdi(g(23, 45), ayar: ayar, sonAnlik: eskiAnlik(g(23, 45)))).varMi, isTrue);
    });
  });

  group('kural: yatma', () {
    const ayar = KocMesajAyarlari(yatma: 22 * 60 + 30);

    test('yatma saatinde tek, sessiz, soru olmayan mesaj', () {
      final k = kocMesajKarari(girdi(g(22, 30), ayar: ayar));
      expect(k.varMi, isTrue);
      expect(k.sablon, MesajSablonu.yatma);
      expect(k.metin, 'Yatma saatin geldi, yarın devam ederiz.');
      expect(k.metin!.contains('?'), isFalse);
    });

    test('yatma saati ayarlı değilse yatma mesajı yok', () {
      expect(kocMesajKarari(girdi(g(22, 30))).varMi, isFalse);
    });

    test('sessiz saat kesin: yatma saati sessiz saate düşerse hatırlatma gelmez', () {
      final k = kocMesajKarari(girdi(g(23, 45), ayar: const KocMesajAyarlari(yatma: 23 * 60 + 45)));
      expect((k.varMi, k.neden), (false, 'sessiz'));
      final p = kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari(yatma: 23 * 60 + 45)));
      expect(p.where((m) => m.sablon == MesajSablonu.yatma), isEmpty);
    });

    test('yatma mesajından sonra o gece hiçbir mesaj yok, sabah yeniden başlar', () {
      final yatmaKaydi = kayit(g(22, 30), sablon: 'yatma');
      for (final t in [g(23), g(23, 50), g(2, 0, 1, 12), g(6, 30, 1, 12)]) {
        final k = kocMesajKarari(girdi(t, ayar: ayar, gecmis: [yatmaKaydi], sonAnlik: eskiAnlik(t)));
        expect(k.neden, anyOf('yatma_sonrasi', 'sessiz'), reason: '$t');
        expect(k.varMi, isFalse, reason: '$t');
      }
      // Sessiz saat bitince (07:00) gece biter.
      final sabah = g(7, 0, 1, 12);
      expect(kocMesajKarari(girdi(sabah, ayar: ayar, gecmis: [yatmaKaydi], sonAnlik: eskiAnlik(sabah))).varMi, isTrue);
      // Ertesi akşam yatma yeniden gider.
      expect(kocMesajKarari(girdi(g(22, 30, 1, 12), ayar: ayar, gecmis: [yatmaKaydi])).sablon, MesajSablonu.yatma);
    });

    test('yatma mesajından sonra sessiz saat dışında da (yatma 21:00) sabaha kadar yok', () {
      const a = KocMesajAyarlari(yatma: 21 * 60);
      final gecmis = [kayit(g(21), sablon: 'yatma')];
      final k = kocMesajKarari(girdi(g(22), ayar: a, gecmis: gecmis, sonAnlik: eskiAnlik(g(22))));
      expect(k.neden, 'yatma_sonrasi');
    });

    test('yatma cevapsız sayılmaz: art arda iki yatma mesajı sonraki soruyu engellemez', () {
      final gecmis = [kayit(g(22, 30, 28), sablon: 'yatma'), kayit(g(22, 30, 29), sablon: 'yatma')];
      expect(gecmis.any((r) => r.cevapsiz), isFalse);
      final k = kocMesajKarari(girdi(g(13), ayar: ayar, gecmis: gecmis, sonAnlik: eskiAnlik(g(13))));
      expect(k.varMi, isTrue);
    });

    test('iptal edilmiş yatma kaydı gece kilidi kurmaz', () {
      final k = kocMesajKarari(girdi(g(23), ayar: ayar, gecmis: [kayit(g(22, 30), sablon: 'yatma', durum: 'iptal')], sonAnlik: eskiAnlik(g(23))));
      expect(k.neden, isNot('yatma_sonrasi'));
    });
  });

  group('kural: günlük tavan', () {
    List<KocBildirimKaydi> cevapli(int n) => [for (var i = 0; i < n; i++) kayit(g(8 + i), cevap: true)];

    test('az: tavan 2, normal ve sık: 3', () {
      const az = KocMesajAyarlari(siklik: MesajSikligi.az);
      expect(kocMesajKarari(girdi(g(19), ayar: az, gecmis: cevapli(1), sonAnlik: eskiAnlik(g(19)))).varMi, isTrue);
      expect(kocMesajKarari(girdi(g(19), ayar: az, gecmis: cevapli(2), sonAnlik: eskiAnlik(g(19)))).neden, 'tavan');
      const normal = KocMesajAyarlari();
      expect(kocMesajKarari(girdi(g(19), ayar: normal, gecmis: cevapli(2), sonAnlik: eskiAnlik(g(19)))).varMi, isTrue);
      expect(kocMesajKarari(girdi(g(19), ayar: normal, gecmis: cevapli(3), sonAnlik: eskiAnlik(g(19)))).neden, 'tavan');
      const sik = KocMesajAyarlari(siklik: MesajSikligi.sik);
      expect(kocMesajKarari(girdi(g(21), ayar: sik, gecmis: cevapli(3), sonAnlik: eskiAnlik(g(21)))).neden, 'tavan');
    });

    test('günde en çok 3: yatma varken ona bir yer ayrılır', () {
      const ayar = KocMesajAyarlari(siklik: MesajSikligi.sik, yatma: 22 * 60 + 30);
      // 2 cevaplı mesaj var: 3. soru YOK (yatma payı), yatma VAR.
      expect(kocMesajKarari(girdi(g(20), ayar: ayar, gecmis: cevapli(2), sonAnlik: eskiAnlik(g(20)))).neden, 'tavan');
      expect(kocMesajKarari(girdi(g(22, 30), ayar: ayar, gecmis: cevapli(2))).sablon, MesajSablonu.yatma);
      // 3 mesaj dolmuşsa yatma da gitmez (sert tavan).
      expect(kocMesajKarari(girdi(g(22, 30), ayar: ayar, gecmis: cevapli(3))).neden, 'tavan');
    });

    test('önceki günlerin mesajları bugünün tavanına sayılmaz; iptaller sayılmaz', () {
      final gecmis = [for (var i = 0; i < 5; i++) kayit(g(9 + i, 0, 29), cevap: true), kayit(g(9), durum: 'iptal'), kayit(g(10), durum: 'iptal')];
      expect(kocMesajKarari(girdi(g(19), gecmis: gecmis, sonAnlik: eskiAnlik(g(19)))).varMi, isTrue);
    });
  });

  group('kural: cevap geçmişi', () {
    test('art arda 2 cevapsızdan sonra son mesajdan 24 saat sus', () {
      final gecmis = [kayit(g(13, 0, 28)), kayit(g(10, 0, 29))];
      final once = girdi(g(9, 59, 30), gecmis: gecmis, sonAnlik: eskiAnlik(g(10)));
      expect(kocMesajKarari(once).neden, 'ardisik_cevapsiz');
      final sonra = girdi(g(10, 1, 30), gecmis: gecmis, sonAnlik: eskiAnlik(g(10)));
      expect(kocMesajKarari(sonra).varMi, isTrue);
    });

    test('arada cevaplanan mesaj zinciri keser', () {
      final gecmis = [kayit(g(13, 0, 28)), kayit(g(13, 0, 29), cevap: true), kayit(g(10, 0, 30))];
      // Bugün 10:00'da bir cevapsız var: aynı gün ikinci soru yok ama 24 saat susma değil.
      expect(kocMesajKarari(girdi(g(13), gecmis: gecmis, sonAnlik: eskiAnlik(g(13)))).neden, 'bugun_cevapsiz');
    });

    test('cevapsız mesajdan sonra aynı gün tekrar sorulmaz; cevaplandıysa sorulur', () {
      final cevapsiz = [kayit(g(13))];
      expect(kocMesajKarari(girdi(g(19, 30), gecmis: cevapsiz, sonAnlik: eskiAnlik(g(19, 30)))).neden, 'bugun_cevapsiz');
      final cevapli = [kayit(g(13), cevap: true)];
      expect(kocMesajKarari(girdi(g(19, 30), gecmis: cevapli, sonAnlik: eskiAnlik(g(19, 30)))).varMi, isTrue);
    });

    test('dünkü tek cevapsız mesaj bugünkü soruyu engellemez', () {
      expect(kocMesajKarari(girdi(g(13), gecmis: [kayit(g(19, 30, 29))], sonAnlik: eskiAnlik(g(13)))).varMi, isTrue);
    });
  });

  group('tetikleyiciler', () {
    test('anlik_yok (son temas): 48 saatten az yok, 48 saat ve üstü var, hiç temas yoksa yok', () {
      final t = g(13);
      expect(kocMesajKarari(girdi(t, sonAnlik: t.subtract(const Duration(hours: 47)))).varMi, isFalse);
      final k = kocMesajKarari(girdi(t, sonAnlik: t.subtract(const Duration(hours: 49))));
      expect((k.sablon, k.metin), (MesajSablonu.anlikYok, '2 gündür konuşmadık; bu günlerde neler yaptın?'));
      expect(kocMesajKarari(girdi(t, sonAnlik: t.subtract(const Duration(hours: 100)))).metin, '4 gündür konuşmadık; bu günlerde neler yaptın?');
      expect(kocMesajKarari(girdi(t)).varMi, isFalse);
    });

    test('plan_engel: 17:00 sonrası, bekleyen görev, hedefin yarısından az çalışma', () {
      expect(kocMesajKarari(girdi(g(19, 30), planKalan: 3, calisma: 30)).metin, 'Bugünkü planda ne engelledi?');
      expect(kocMesajKarari(girdi(g(16, 59), planKalan: 3, calisma: 30)).varMi, isFalse);
      expect(kocMesajKarari(girdi(g(17), planKalan: 3, calisma: 59)).sablon, MesajSablonu.planEngel);
      expect(kocMesajKarari(girdi(g(19, 30), planKalan: 3, calisma: 60)).varMi, isFalse); // yarısı tamam
      expect(kocMesajKarari(girdi(g(19, 30), planKalan: 0, calisma: 0)).varMi, isFalse); // plan yok
      expect(kocMesajKarari(girdi(g(19, 30), planKalan: 3, calisma: 0, gunVerisi: false)).varMi, isFalse);
      const ayar = KocMesajAyarlari(gunlukHedefDk: 240);
      expect(kocMesajKarari(girdi(g(19, 30), ayar: ayar, planKalan: 3, calisma: 100)).sablon, MesajSablonu.planEngel);
    });

    test('uyku_kisa: 13:00 öncesi ve 6 saatten kısa uyku', () {
      final k = kocMesajKarari(girdi(g(10), uyku: 300));
      expect((k.sablon, k.metin), (MesajSablonu.uykuKisa, 'Dün gece kısa uyumuşsun, bugün nasılsın?'));
      expect(RegExp(r'\d').hasMatch(k.metin!), isFalse); // sağlık türevi: sayı yok
      expect(saglikTurevSablonlari, contains('uyku_kisa'));
      expect(kocMesajKarari(girdi(g(10), uyku: 360)).varMi, isFalse);
      expect(kocMesajKarari(girdi(g(13), uyku: 300)).varMi, isFalse);
      expect(kocMesajKarari(girdi(g(10))).varMi, isFalse);
      expect(kocMesajKarari(girdi(g(10), uyku: 0)).varMi, isFalse);
      expect(kocMesajKarari(girdi(g(10), uyku: 300, gunVerisi: false)).varMi, isFalse);
    });

    test('hedef_gecti', () {
      expect(kocMesajKarari(girdi(g(15), calisma: 125)).sablon, MesajSablonu.hedefGecti);
      expect(kocMesajKarari(girdi(g(15), calisma: 119)).varMi, isFalse);
    });

    test('öncelik: anlik_yok > plan_engel > uyku_kisa > hedef_gecti', () {
      final t = g(19, 30);
      expect(kocMesajKarari(girdi(t, sonAnlik: eskiAnlik(t), planKalan: 2, calisma: 10)).sablon, MesajSablonu.anlikYok);
      expect(kocMesajKarari(girdi(t, planKalan: 2, calisma: 130)).sablon, MesajSablonu.hedefGecti);
      expect(kocMesajKarari(girdi(t, planKalan: 2, calisma: 10)).sablon, MesajSablonu.planEngel);
    });

    test('tetikleyici yoksa mesaj yok', () {
      expect(kocMesajKarari(girdi(g(13))).neden, 'tetikleyici_yok');
    });
  });

  group('şablon denetimi', () {
    final metinler = <String>[
      yatmaMetni,
      planEngelMetni,
      hedefGectiMetni,
      for (final n in [2, 3, 10, 30]) anlikYokMetni(n),
      uykuKisaMetni,
      okulDonusuMetni,
      oturumSonrasiMetni,
      denemeFotoMetni('Özdebir TYT'),
    ];

    test('yasak sözcük yok', () {
      for (final m in metinler) {
        final n = ' ${normalizeTr(m)} ';
        for (final y in yasakSozcukler) {
          expect(n.contains(' ${normalizeTr(y)} '), isFalse, reason: '"$m" içinde "$y"');
          expect(n.contains(normalizeTr(y)) && y.contains(' '), isFalse, reason: '"$m" içinde "$y"');
        }
      }
    });

    test('tek cümle: sonda tek noktalama, ortada cümle sonu yok', () {
      for (final m in metinler) {
        expect(RegExp(r'[.?!]$').hasMatch(m), isTrue, reason: m);
        expect(RegExp(r'[.?!]').allMatches(m), hasLength(1), reason: m);
        expect(m.contains('\n'), isFalse, reason: m);
      }
    });

    test('plandan çıkan her metin şablon listesindedir', () {
      final p = kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari(siklik: MesajSikligi.sik, yatma: 22 * 60 + 30), sonAnlik: eskiAnlik(g(8)), uyku: 300, planKalan: 2));
      expect(p, isNotEmpty);
      for (final m in p) {
        expect(RegExp(r'[.?!]$').hasMatch(m.metin), isTrue);
        expect(RegExp(r'[.?!]').allMatches(m.metin), hasLength(1));
      }
    });
  });

  group('48 saat benzetim', () {
    test('kapalı ya da susuyorsa boş', () {
      expect(kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari(acik: false), sonAnlik: eskiAnlik(g(8)))), isEmpty);
      expect(kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari().ucGunSus(g(8)), sonAnlik: eskiAnlik(g(8)))), isEmpty);
    });

    test('planlanan mesaj cevapsız sayılır: aynı gün ikinci soru yok, gün başına bir', () {
      final p = kocMesajPlani(girdi(g(8), sonAnlik: eskiAnlik(g(8))));
      expect([for (final m in p) m.zaman], [g(13), g(13, 0, 1, 12)]);
    });

    test('yalnız gelecekteki ve 48 saat içindeki adaylar', () {
      final p = kocMesajPlani(girdi(g(14), ayar: const KocMesajAyarlari(siklik: MesajSikligi.sik), sonAnlik: eskiAnlik(g(14))));
      for (final m in p) {
        expect(m.zaman.isAfter(g(14)), isTrue);
        expect(m.zaman.isAfter(g(14).add(const Duration(hours: 48))), isFalse);
      }
    });

    test('yatma her akşam bir tane ve ardından sabaha kadar mesaj yok', () {
      const ayar = KocMesajAyarlari(siklik: MesajSikligi.sik, yatma: 21 * 60 + 30);
      final p = kocMesajPlani(girdi(g(8), ayar: ayar, sonAnlik: eskiAnlik(g(8))));
      final yatmalar = [for (final m in p) if (m.sablon == MesajSablonu.yatma) m.zaman];
      expect(yatmalar, [g(21, 30), g(21, 30, 1, 12)]);
      for (final y in yatmalar) {
        final sabah = DateTime(y.year, y.month, y.day + 1, 7);
        expect([for (final m in p) if (m.zaman.isAfter(y) && m.zaman.isBefore(sabah)) m], isEmpty);
      }
    });

    test('günde en çok 3 mesaj, hiçbiri sessiz saatte değil', () {
      const ayar = KocMesajAyarlari(siklik: MesajSikligi.sik, yatma: 23 * 60 + 40);
      final p = kocMesajPlani(girdi(g(6), ayar: ayar, sonAnlik: eskiAnlik(g(6)), planKalan: 3, uyku: 200));
      final gunler = <int, int>{};
      for (final m in p) {
        gunler[m.zaman.day] = (gunler[m.zaman.day] ?? 0) + 1;
        if (m.sablon != MesajSablonu.yatma) expect(sessizMi(m.zaman.hour * 60 + m.zaman.minute, 23 * 60 + 30, 7 * 60), isFalse);
      }
      expect(gunler.values.every((n) => n <= 3), isTrue, reason: '$gunler');
    });

    test('art arda 2 cevapsız: sonraki mesaj son mesajdan 24 saat sonra', () {
      final gecmis = [kayit(g(19, 30, 28)), kayit(g(19, 30, 29))];
      final p = kocMesajPlani(girdi(g(8), gecmis: gecmis, sonAnlik: eskiAnlik(g(8))));
      expect(p.first.zaman, g(19, 30)); // 13:00 adayı 24 saat dolmadığı için elenir
    });

    test('yatma, art arda cevapsız susmasından etkilenmez', () {
      const ayar = KocMesajAyarlari(yatma: 21 * 60 + 30);
      final gecmis = [kayit(g(19, 30, 28)), kayit(g(19, 30, 29))];
      final p = kocMesajPlani(girdi(g(8), ayar: ayar, gecmis: gecmis, sonAnlik: eskiAnlik(g(8))));
      expect([for (final m in p) if (m.sablon == MesajSablonu.yatma) m.zaman], [g(21, 30), g(21, 30, 1, 12)]);
    });

    test('Anlık not düşünce tetikleyici kalkar (plan yeniden hesaplanınca boş)', () {
      final p = kocMesajPlani(girdi(g(8), sonAnlik: g(7)));
      expect(p, isEmpty);
    });
  });

  group('gecSaatBaglami', () {
    test('yatma saati geçmişse tam metin', () {
      expect(gecSaatBaglami(g(23, 40), 23 * 60, 7 * 60),
          'Saat 23:40; öğrencinin yatma saati (23:00) geçti. Yanıtını bir iki cümleyle kısa kes ve yatmasını söyle.');
      expect(gecSaatBaglami(g(1, 15, 1, 12), 23 * 60, 7 * 60), startsWith('Saat 01:15; öğrencinin yatma saati (23:00) geçti.'));
    });

    test('yatma öncesi, sabah ve yatma yoksa null', () {
      expect(gecSaatBaglami(g(22, 59), 23 * 60, 7 * 60), isNull);
      expect(gecSaatBaglami(g(7), 23 * 60, 7 * 60), isNull);
      expect(gecSaatBaglami(g(12), 23 * 60, 7 * 60), isNull);
      expect(gecSaatBaglami(g(23, 40), null, 7 * 60), isNull);
    });

    test('yatma gece yarısından sonra (00:30)', () {
      expect(gecSaatBaglami(g(1), 30, 7 * 60), isNotNull);
      expect(gecSaatBaglami(g(0, 10), 30, 7 * 60), isNull);
    });
  });

  group('olay mesajları (v10)', () {
    test('okul dönüşü son dersten 20 dk sonra, günde bir', () {
      final p = kocMesajPlani(girdi(g(8), okul: [g(15, 10), g(15, 10, 1, 12)]));
      final okul = [for (final m in p) if (m.sablon == MesajSablonu.okulDonusu) m];
      expect([for (final m in okul) m.zaman], [g(15, 30), g(15, 30, 1, 12)]);
      expect(okul.first.metin, okulDonusuMetni);
      // Bugün zaten soruldu: ikinci kez yok.
      final k = kocMesajKarari(girdi(g(16), gecmis: [kayit(g(15, 30), sablon: 'okul_donusu')]),
          olay: KocOlay(g(16), MesajSablonu.okulDonusu, okulDonusuMetni));
      expect(k.neden, 'olay_tekrar');
    });

    test('oturumdan 7 dk sonra sorar; geçmişte kalan oturum için sormaz', () {
      final p = kocMesajPlani(girdi(g(14), oturumBitis: g(13, 58)));
      expect([for (final m in p) if (m.sablon == MesajSablonu.oturumSonrasi) m.zaman], [g(14, 5)]);
      final eski = kocMesajPlani(girdi(g(14), oturumBitis: g(13, 50)));
      expect(eski.where((m) => m.sablon == MesajSablonu.oturumSonrasi), isEmpty);
    });

    test('olay "bugün cevapsız" kuralına takılmaz ama sessiz saate ve tavana uyar', () {
      final olay = KocOlay(g(15), MesajSablonu.oturumSonrasi, oturumSonrasiMetni);
      expect(kocMesajKarari(girdi(g(15), gecmis: [kayit(g(13))]), olay: olay).sablon, MesajSablonu.oturumSonrasi);
      final gece = KocOlay(g(23, 30), MesajSablonu.takip, 'Matematik denemesinin nedenini konuşalım mı?');
      expect(kocMesajKarari(girdi(g(23, 30)), olay: gece).neden, 'sessiz');
      final dolu = [kayit(g(10), cevap: true), kayit(g(12), cevap: true), kayit(g(14), cevap: true)];
      expect(kocMesajKarari(girdi(g(15), gecmis: dolu), olay: olay).neden, 'tavan');
    });

    test('takip: koçun sorusu kendi saatinde, aynı gün aynı soru bir kez', () {
      const soru = 'Matematik denemesinde neden düştüğünü konuşalım mı?';
      final p = kocMesajPlani(girdi(g(8), takipler: [(g(17), soru)]));
      expect([for (final m in p) if (m.sablon == MesajSablonu.takip) (m.zaman, m.metin)], [(g(17), soru)]);
      final k = kocMesajKarari(girdi(g(18), gecmis: [kayit(g(17), sablon: 'takip', metin: soru)]), olay: KocOlay(g(18), MesajSablonu.takip, soru));
      expect(k.neden, 'olay_tekrar');
    });

    test('deneme fotoğrafı eksikse sorar, 3 gün içinde bir kez', () {
      final k = kocMesajKarari(girdi(g(13), deneme: 'Özdebir TYT'));
      expect((k.sablon, k.metin), (MesajSablonu.denemeFoto, denemeFotoMetni('Özdebir TYT')));
      final sonra = kocMesajKarari(girdi(g(13, 0, 1, 12), deneme: 'Özdebir TYT', gecmis: [kayit(g(13), sablon: 'deneme_foto', cevap: true)]));
      expect(sonra.sablon, isNot(MesajSablonu.denemeFoto));
    });
  });
}
