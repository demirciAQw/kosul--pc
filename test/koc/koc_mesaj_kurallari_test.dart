import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/text/turkish_text.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';

// 2026-11-30 Pazartesi.
DateTime g(int saat, [int dk = 0, int gun = 30, int ay = 11]) => DateTime(2026, ay, gun, saat, dk);

KocBildirimKaydi kayit(DateTime z, {String sablon = 'takip', String durum = 'gonderildi', bool cevap = false, String neden = ''}) =>
    KocBildirimKaydi(zaman: z, sablon: sablon, durum: durum, cevaplandi: cevap ? z.add(const Duration(minutes: 5)) : null, neden: neden.isEmpty ? 'x:${z.millisecondsSinceEpoch}' : neden);

KocOlay olay(DateTime z, [String anahtar = 'oturum:1', MesajSablonu s = MesajSablonu.oturumSonrasi]) => KocOlay(z, s, 'Nasıl geçti?', anahtar);

KocMesajGirdisi girdi(DateTime simdi, {KocMesajAyarlari ayar = const KocMesajAyarlari(), List<KocBildirimKaydi> gecmis = const [], List<KocOlay> olaylar = const [], DateTime? sonTemas}) =>
    KocMesajGirdisi(simdi: simdi, ayar: ayar, gecmis: gecmis, olaylar: olaylar, sonTemas: sonTemas);

KocMesajKarari karar(DateTime t, {KocMesajAyarlari ayar = const KocMesajAyarlari(), List<KocBildirimKaydi> gecmis = const [], KocOlay? o}) =>
    kocMesajKarari(girdi(t, ayar: ayar, gecmis: gecmis), o ?? olay(t));

KocOlay yatmaOlayi(DateTime t) => KocOlay(t, MesajSablonu.yatma, yatmaMetni, 'yatma');

void main() {
  group('ayarlar', () {
    test('varsayılan: telefonda açık, tablette (kısa kenar >= 600 dp) kapalı', () {
      expect(varsayilanAcikMi(411), isTrue);
      expect(varsayilanAcikMi(599.9), isTrue);
      expect(varsayilanAcikMi(600), isFalse);
      expect(KocMesajAyarlari.ayristir(null, varsayilanAcik: false).acik, isFalse);
      expect(KocMesajAyarlari.ayristir(null, varsayilanAcik: true).acik, isTrue);
      expect(KocMesajAyarlari.ayristir('{"acik":true}', varsayilanAcik: false).acik, isTrue);
    });

    test('JSON gidiş geliş; bozuk metin varsayılana düşer; eski sürümün hedef alanı sorun çıkarmaz', () {
      final a = KocMesajAyarlari(acik: false, siklik: MesajSikligi.sik, sessizBasla: 22 * 60, sessizBit: 6 * 60 + 30, yatma: 23 * 60, susBitis: g(9));
      final b = KocMesajAyarlari.ayristir(a.toJson());
      expect((b.acik, b.siklik, b.sessizBasla, b.sessizBit, b.yatma, b.susBitis), (false, MesajSikligi.sik, 22 * 60, 390, 23 * 60, g(9)));
      expect(KocMesajAyarlari.ayristir('{bozuk').sessizBasla, 23 * 60 + 30);
      expect(KocMesajAyarlari.ayristir('{"yatma":99999}').yatma, isNull);
      expect(KocMesajAyarlari.ayristir('{"siklik":"az","gunluk_hedef_dk":90}').siklik, MesajSikligi.az);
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

  group('kurallar', () {
    test('kapalı, sus ve sessiz saat', () {
      expect(karar(g(19), ayar: const KocMesajAyarlari(acik: false)).neden, 'kapali');
      final sus = const KocMesajAyarlari().ucGunSus(g(10));
      expect(karar(g(10).add(const Duration(hours: 71)), ayar: sus).neden, 'sus');
      expect(karar(g(10).add(const Duration(hours: 73)), ayar: sus).varMi, isTrue);
      for (final t in [g(23, 45), g(2), g(6, 59)]) {
        expect(karar(t).neden, 'sessiz', reason: '$t');
      }
      expect(karar(g(7)).varMi, isTrue);
      expect(karar(g(13, 30), ayar: const KocMesajAyarlari(sessizBasla: 13 * 60, sessizBit: 14 * 60)).neden, 'sessiz');
    });

    test('sessizMi: gece yarısını aşan ve aşmayan aralık', () {
      expect(sessizMi(23 * 60 + 30, 23 * 60 + 30, 7 * 60), isTrue);
      expect(sessizMi(2 * 60, 23 * 60 + 30, 7 * 60), isTrue);
      expect(sessizMi(7 * 60, 23 * 60 + 30, 7 * 60), isFalse);
      expect(sessizMi(13 * 60, 13 * 60, 14 * 60), isTrue);
      expect(sessizMi(14 * 60, 13 * 60, 14 * 60), isFalse);
      expect(sessizMi(5, 100, 100), isFalse);
    });

    test('aynı olay ikinci kez bildirilmez; iptal edilmiş kayıt engellemez', () {
      expect(karar(g(16), gecmis: [kayit(g(15), neden: 'oturum:1', cevap: true)]).neden, 'tekrar');
      expect(karar(g(16), gecmis: [kayit(g(15), neden: 'oturum:1', durum: 'iptal')]).varMi, isTrue);
      expect(karar(g(16), gecmis: [kayit(g(15), neden: 'oturum:0', cevap: true)]).varMi, isTrue);
    });

    test('günlük tavan sıklıktan gelir; dünküler, iptaller ve yatma sayılmaz', () {
      List<KocBildirimKaydi> cevapli(int n) => [for (var i = 0; i < n; i++) kayit(g(8 + i), cevap: true)];
      const az = KocMesajAyarlari(siklik: MesajSikligi.az);
      expect(karar(g(20), ayar: az, gecmis: cevapli(1)).varMi, isTrue);
      expect(karar(g(20), ayar: az, gecmis: cevapli(2)).neden, 'tavan');
      expect(karar(g(20), gecmis: cevapli(4)).varMi, isTrue);
      expect(karar(g(20), gecmis: cevapli(5)).neden, 'tavan');
      expect(karar(g(20), gecmis: [for (var i = 0; i < 9; i++) kayit(g(9 + i, 0, 29), cevap: true), kayit(g(9), durum: 'iptal')]).varMi, isTrue);
    });

    test('art arda 3 cevapsızdan sonra günde tek soru, uyku sorusu hiç; cevap zinciri keser', () {
      final uc = [kayit(g(13, 0, 28)), kayit(g(10, 0, 29)), kayit(g(18, 0, 29))];
      expect(karar(g(19, 0, 29), gecmis: uc).neden, 'ardisik_cevapsiz');
      expect(karar(g(8), gecmis: uc).varMi, isTrue);
      expect(karar(g(8), gecmis: uc, o: olay(g(8), 'uyku:x', MesajSablonu.uyku)).neden, 'ardisik_cevapsiz');
      expect(karar(g(17), gecmis: [uc[0], uc[1], kayit(g(18, 0, 29), cevap: true)]).varMi, isTrue);
      expect(karar(g(17), gecmis: uc.sublist(1)).varMi, isTrue);
    });
  });

  group('yatma', () {
    const ayar = KocMesajAyarlari(yatma: 22 * 60 + 30);

    test('soru değildir; tavandan ve cevapsızlardan etkilenmez, sessiz saat kesindir', () {
      expect(yatmaMetni.contains('?'), isFalse);
      final dolu = [for (var i = 0; i < 6; i++) kayit(g(9 + i))];
      expect(karar(g(22, 30), ayar: ayar, gecmis: dolu, o: yatmaOlayi(g(22, 30))).sablon, MesajSablonu.yatma);
      expect(karar(g(23, 45), ayar: ayar, o: yatmaOlayi(g(23, 45))).neden, 'sessiz');
      expect(kayit(g(22, 30), sablon: 'yatma').cevapsiz, isFalse);
    });

    test('ardından sabaha kadar hiçbir şey gitmez', () {
      final y = [kayit(g(21), sablon: 'yatma', neden: 'yatma')];
      const a = KocMesajAyarlari(yatma: 21 * 60);
      expect(karar(g(22), ayar: a, gecmis: y).neden, 'yatma_sonrasi');
      expect(karar(g(7, 0, 1, 12), ayar: a, gecmis: y).varMi, isTrue);
      expect(karar(g(21, 0, 1, 12), ayar: a, gecmis: y, o: yatmaOlayi(g(21, 0, 1, 12))).varMi, isTrue);
      expect(karar(g(22), ayar: a, gecmis: [kayit(g(21), sablon: 'yatma', durum: 'iptal')]).varMi, isTrue);
    });

    test('planda her akşam bir tane', () {
      final p = kocMesajPlani(girdi(g(8), ayar: ayar), saat: 48);
      expect([for (final m in p) (m.zaman, m.sablon)], [(g(22, 30), MesajSablonu.yatma), (g(22, 30, 1, 12), MesajSablonu.yatma)]);
    });
  });

  group('plan', () {
    test('olay yoksa plan boştur: sabit saatte soru yok', () {
      expect(kocMesajPlani(girdi(g(8))), isEmpty);
      expect(kocMesajPlani(girdi(g(8), sonTemas: g(7))).single.sablon, MesajSablonu.suskunluk);
    });

    test('olaylar kendi saatinde, zaman sırasıyla; geçmiş ve 72 saat sonrası girmez', () {
      final p = kocMesajPlani(girdi(g(8), olaylar: [olay(g(20), 'calisma:a'), olay(g(15), 'okul:x', MesajSablonu.okulDonusu), olay(g(7), 'eski'), olay(g(9, 0, 4, 12), 'uzak')]));
      expect([for (final m in p) (m.zaman, m.neden)], [(g(15), 'okul:x'), (g(20), 'calisma:a')]);
    });

    test('planlanan soru da cevapsız sayılır: üçüncüden sonra günde bir', () {
      final p = kocMesajPlani(girdi(g(8), olaylar: [for (var i = 0; i < 6; i++) olay(g(10 + i), 'o:$i'), for (var i = 0; i < 2; i++) olay(g(15 + i, 0, 1, 12), 'y:$i')]));
      expect([for (final m in p) (m.zaman.day, m.zaman.hour)], [(30, 10), (30, 11), (30, 12), (1, 15)]);
    });

    test('48 saat konuşulmayınca bir kez, 16:00–21:00 arasında', () {
      expect(kocMesajPlani(girdi(g(8), sonTemas: g(3, 0, 29))).single.zaman, g(16, 0, 1, 12));
      expect(kocMesajPlani(girdi(g(8), sonTemas: g(18, 0, 29))).single.zaman, g(18, 0, 1, 12));
      expect(kocMesajPlani(girdi(g(8), sonTemas: g(22, 0, 29))).single.zaman, g(16, 0, 2, 12));
      expect(kocMesajPlani(girdi(g(8), sonTemas: g(8, 0, 20))), isEmpty, reason: 'zamanı çoktan geçti; uygulama açılınca zaten sorar');
    });

    test('kapalı ya da susuyorsa boş', () {
      expect(kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari(acik: false), olaylar: [olay(g(15))])), isEmpty);
      expect(kocMesajPlani(girdi(g(8), ayar: const KocMesajAyarlari().ucGunSus(g(8)), olaylar: [olay(g(15))])), isEmpty);
    });
  });

  test('sabit metinlerde yasak sözcük yok, eski sağlık türevi şablon tanınır', () {
    for (final m in [yatmaMetni, suskunlukMetni(2), sabitSablonMetni('uyku_kisa')!]) {
      final n = ' ${normalizeTr(m)} ';
      for (final y in yasakSozcukler) {
        expect(n.contains(' ${normalizeTr(y)} '), isFalse, reason: '"$m" içinde "$y"');
      }
    }
    expect(RegExp(r'\d').hasMatch(sabitSablonMetni('uyku_kisa')!), isFalse);
    expect(saglikTurevSablonlari, contains('uyku_kisa'));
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
}
