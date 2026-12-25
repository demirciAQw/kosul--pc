import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_bilgi_deposu.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_bilgi.dart';
import 'package:kocum/features/koc/domain/koc_bilgi_aktar.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

/// Bilgi deposu: güven ve çelişki kuralları (saf), koçun araçları, gizlilik, geri alma, dışa aktarma.
/// Buradaki okul, öğretmen ve saatler uydurmadır.
final gun1 = DateTime(2026, 12, 20, 18);

BilgiGozlemi g(String id, String deger, BilgiKaynagi k, {int gun = 0, String konu = 'Fizik öğretmeni', String alan = 'sınav tipi', BilgiDurumu durum = BilgiDurumu.gecerli, DateTime? son}) =>
    BilgiGozlemi(id: id, tur: BilgiTuru.ogretmen, konu: konu, alan: alan, deger: deger, kaynak: k, zaman: gun1.add(Duration(days: gun)), durum: durum, gecerliSon: son);

class _Medya implements MediaStorage {
  _Medya(this.kok);
  final Directory kok;
  @override
  Future<String> importFile(String sourcePath, {required String bucket}) => throw UnimplementedError();
  @override
  File resolve(String relativePath) => File('${kok.path}/$relativePath');
  @override
  Future<void> delete(String relativePath) async {}
  @override
  Future<void> discardTemp(String? absolutePath) async {}
}

void main() {
  group('kurallar (saf)', () {
    test('güven: tek söz zayıf, dosya orta, iki tür kaynak ya da üç gün güçlü; tahmin saymaz', () {
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.ogrenciDedi)]), 1);
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.ogrenciDedi), g('b', 'x', BilgiKaynagi.ogrenciDedi)]), 1); // aynı gün
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.ogrenciDedi), g('b', 'x', BilgiKaynagi.ogrenciDedi, gun: 2)]), 2);
      expect(bilgiGuveni([for (var i = 0; i < 3; i++) g('$i', 'x', BilgiKaynagi.ogrenciDedi, gun: i)]), 3);
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.dosya)]), 2);
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.dosya), g('b', 'x', BilgiKaynagi.ogrenciDedi)]), 3);
      expect(bilgiGuveni([for (var i = 0; i < 5; i++) g('$i', 'x', BilgiKaynagi.cikarim, gun: i)]), 1);
      expect(bilgiGuveni([g('a', 'x', BilgiKaynagi.ogrenciDedi), g('b', 'x', BilgiKaynagi.cikarim, gun: 1)]), 1);
    });

    test('aynı değer birleşir, farklı değer ÇELİŞKİ olur ve güvenilir olan önde durur', () {
      final l = bilgiDerle([
        g('a', 'Test', BilgiKaynagi.ogrenciDedi, gun: 1),
        g('b', 'klasik', BilgiKaynagi.dosya),
        g('c', 'KLASİK', BilgiKaynagi.ogrenciDedi, konu: 'FİZİK öğretmeni'),
      ], gun1.add(const Duration(days: 2)));
      expect(l, hasLength(1));
      expect(l.single.celiski, isTrue);
      expect([for (final d in l.single.degerler) (d.guven, d.adet)], [(3, 2), (1, 1)]);
      expect(bilgiSatirlari(l, gun1.add(const Duration(days: 2))), '- Fizik öğretmeni: sınav tipi = KLASİK (güçlü) | Test (zayıf) ÇELİŞKİ');
    });

    test('yanlış, eskiyen ve süresi dolan girmez; uzun süre doğrulanmayan işaretlenir', () {
      final kayit = [
        g('a', 'klasik', BilgiKaynagi.dosya, durum: BilgiDurumu.yanlis),
        g('b', 'test', BilgiKaynagi.dosya, durum: BilgiDurumu.eskidi),
        g('c', 'cuma', BilgiKaynagi.dosya, alan: 'sıradaki sınav', son: DateTime(2026, 12, 25)),
      ];
      expect(bilgiDerle(kayit, DateTime(2026, 12, 25, 22)).single.degerler.single.deger, 'cuma');
      expect(bilgiDerle(kayit, DateTime(2026, 12, 26)), isEmpty);
      final eski = bilgiDerle([g('a', 'klasik', BilgiKaynagi.dosya)], gun1);
      expect(bilgiSatirlari(eski, gun1.add(const Duration(days: 200))), contains('eski: doğrula'));
    });

    test('depo büyüse de istek büyümez: mesajla ilgili olan ve çelişki öne geçer', () {
      final kayit = [
        for (var i = 0; i < 100; i++) g('$i', 'd$i', BilgiKaynagi.dosya, konu: 'Konu $i', alan: 'alan', gun: 1),
        g('f', 'klasik', BilgiKaynagi.dosya),
      ];
      final alanlar = bilgiDerle(kayit, gun1);
      final secilen = bilgiSec(alanlar, 'öğretmenimin sınavı nasıl oluyor', enCok: 10);
      expect(secilen, hasLength(10));
      expect(secilen.map((a) => a.konu), contains('Fizik öğretmeni'));
      expect(bilgiAra(alanlar, 'fizikçi').single.konu, 'Fizik öğretmeni');
      expect(bilgiOzeti(alanlar: alanlar, simdi: gun1, mesaj: '', enCok: 10), contains('(101 alandan 10 tanesi; kalanı bilgi_ara ile)'));
    });

    test('boş depo koça eksikleri söyler; dolan tür listeden düşer', () {
      final bos = bilgiOzeti(alanlar: const [], simdi: gun1, mesaj: '', takvimBos: true);
      expect(bos, contains('Henüz bilmediklerin'));
      expect(bos, contains('haftalık ders programı'));
      expect(bos, contains('öğretmenleri'));
      final dolu = bilgiOzeti(alanlar: bilgiDerle([g('a', 'klasik', BilgiKaynagi.dosya)], gun1), simdi: gun1, mesaj: '');
      expect(dolu, isNot(contains('öğretmenleri')));
      expect(dolu, isNot(contains('haftalık ders programı')));
    });

    test('dışa aktarma: her satır tek başına JSON; ham kayıt ve hesaplanmış bilgi birlikte', () {
      final m = bilgiJsonl(simdi: gun1, gozlemler: [g('a', 'klasik', BilgiKaynagi.dosya), g('b', 'test', BilgiKaynagi.dosya, durum: BilgiDurumu.yanlis)]);
      final l = [for (final s in const LineSplitter().convert(m)) jsonDecode(s) as Map<String, dynamic>];
      expect(l.map((e) => e['tur']), ['baslik', 'bilgi', 'gozlem', 'gozlem']);
      expect((l[1]['deger'], l[1]['guven'], l[1]['celiski']), ('klasik', 2, false));
      expect(l[3]['durum'], 'yanlis');
    });
  });

  group('koçun araçları', () {
    late AppDatabase d;
    late Directory kok;
    late KocSohbetDeposu sohbet;
    late KocBilgiDeposu depo;
    late KocGizliDeposu gizli;
    late KocAracYurutucu y;
    var simdi = gun1;
    const program = 'koc/2026/12/program.txt';

    setUp(() async {
      simdi = gun1;
      d = AppDatabase(NativeDatabase.memory());
      kok = await Directory.systemTemp.createTemp('koc_bilgi');
      await File('${kok.path}/$program').create(recursive: true);
      await File('${kok.path}/$program').writeAsString('HAM DOSYA İÇERİĞİ');
      DateTime saat() => simdi;
      sohbet = KocSohbetDeposu(d, clock: saat);
      depo = KocBilgiDeposu(d, clock: saat);
      gizli = KocGizliDeposu(d, clock: saat);
      await KocDosyaDeposu(d, clock: saat).ekle(yol: program, ad: 'program.txt', boyut: 10);
      y = KocAracYurutucu(
        db: d,
        araclar: KocAraclari(d, kanal: 'uygulama', clock: saat),
        takvim: TakvimDeposu(d, clock: saat),
        yapilacak: YapilacakDeposu(d, clock: saat),
        kutuphane: DriftLibraryRepository(d),
        anlik: DriftAnlikRepository(d),
        gizli: gizli,
        medya: _Medya(kok),
        clock: saat,
      );
    });
    tearDown(() async {
      await d.close();
      await kok.delete(recursive: true);
    });

    Future<KocAracCevabi> calistir(String ad, Map<String, Object?> girdi, {String? mesaj}) => y.calistir(ad, girdi, oturum: 'koc:t1', mesajId: mesaj);
    Map<String, Object?> b(String deger, {String kaynak = 'ogrenci_dedi', bool eskiGecersiz = false}) => {
          'tur': 'ogretmen',
          'konu': 'Fizik öğretmeni',
          'alan': 'sınav tipi',
          'deger': deger,
          'kaynak': kaynak,
          if (eskiGecersiz) 'eskisini_gecersiz_say': true,
        };
    Future<List<BilgiAlani>> derli() async => bilgiDerle(await depo.hepsi(), simdi);

    test('dosya bir kez okunur: işlenince dosya_ac içeriği değil depodakini döner', () async {
      final m = await sohbet.ekle(rol: 'ogrenci', metin: 'programım', ekler: [program]);
      expect((await calistir('dosya_ac', {'yol': program})).metin, contains('HAM DOSYA'));

      final c = await calistir('bilgi_yaz', {
        'bilgiler': [b('klasik', kaynak: 'dosya')],
        'dosya': program,
        'dosya_ozeti': 'Haftalık ders programı',
      }, mesaj: m.id);
      expect(c.hata, isFalse);
      expect(c.metin, contains('1 yeni'));
      expect(c.ozet, contains('Dosyayı okuyup'));

      final a = await calistir('dosya_ac', {'yol': program});
      expect(a.metin, isNot(contains('HAM DOSYA')));
      expect(a.metin, contains('Haftalık ders programı'));
      expect(a.metin, contains('sınav tipi = klasik (orta)'));
      expect((await calistir('dosya_ac', {'yol': program, 'yeniden_oku': true})).metin, contains('HAM DOSYA'));

      // Aynı dosya yeniden işlense de kopya oluşmaz.
      final tekrar = await calistir('bilgi_yaz', {
        'bilgiler': [b('Klasik', kaynak: 'dosya')],
        'dosya': program,
        'dosya_ozeti': 'Haftalık ders programı',
      });
      expect(tekrar.metin, contains('0 yeni, 1 zaten vardı'));
    });

    test('çelişki silinmez, koça söylenir; açık düzeltme eskiyi düşürür; işaretlenen çıkar', () async {
      await calistir('bilgi_yaz', {'bilgiler': [b('klasik')]}, mesaj: 'm1');
      simdi = gun1.add(const Duration(days: 1));
      final c = await calistir('bilgi_yaz', {'bilgiler': [b('test')]}, mesaj: 'm2');
      expect(c.metin, contains('ÇELİŞKİ'));
      expect(c.ozet, isNull); // sohbetten toplanan sessiz kalır
      expect((await derli()).single.degerler, hasLength(2));

      await calistir('bilgi_isaretle', {'konu': 'fizik öğretmeni', 'alan': 'Sınav tipi', 'deger': 'KLASİK', 'durum': 'yanlis'});
      expect((await derli()).single.degerler.single.deger, 'test');
      expect(await depo.hepsi(), hasLength(2)); // satır duruyor

      await calistir('bilgi_yaz', {'bilgiler': [b('karışık', eskiGecersiz: true)]}, mesaj: 'm3');
      expect((await derli()).single.degerler.single.deger, 'karışık');
      final gecmis = await calistir('bilgi_ara', {'sorgu': 'fizik', 'gecmis': true});
      expect(gecmis.metin, contains('klasik (yanlış, öğrenci söyledi)'));
      expect(gecmis.metin, contains('test (eskidi, öğrenci söyledi)'));
    });

    test('tahmin: var olanı düşüremez, yanlış işaretlenen değer tahminle geri gelemez', () async {
      await calistir('bilgi_yaz', {'bilgiler': [b('klasik')]}, mesaj: 'm1');
      final c = await calistir('bilgi_yaz', {'bilgiler': [b('test', kaynak: 'cikarim', eskiGecersiz: true)]}, mesaj: 'm1');
      expect(c.hata, isTrue);
      expect((await derli()).single.degerler.single.deger, 'klasik');
      await calistir('bilgi_yaz', {'bilgiler': [b('test', kaynak: 'cikarim')]}, mesaj: 'm1');
      await calistir('bilgi_isaretle', {'konu': 'Fizik öğretmeni', 'alan': 'sınav tipi', 'deger': 'test', 'durum': 'yanlis'});
      expect((await calistir('bilgi_yaz', {'bilgiler': [b('test', kaynak: 'cikarim')]}, mesaj: 'm9')).metin, contains('YANLIŞ işaretlendi'));
      expect((await derli()).single.celiski, isFalse);
    });

    test('biri bozuksa hiçbiri yazılmaz; sohbette olmayan dosya kabul edilmez', () async {
      final c = await calistir('bilgi_yaz', {
        'bilgiler': [b('klasik'), {...b('x'), 'kaynak': 'uydurma'}],
      });
      expect(c.hata, isTrue);
      expect(c.metin, contains('2. bilgi'));
      expect(await depo.hepsi(), isEmpty);
      final dosya = await calistir('bilgi_yaz', {'bilgiler': const <Object>[], 'dosya': program, 'dosya_ozeti': 'x'});
      expect(dosya.hata, isTrue); // hiçbir mesaja bağlı değil
      expect((await calistir('bilgi_yaz', {'bilgiler': [b('x' * 301)]})).hata, isTrue);
    });

    test('koçtan gizle: gizlenen mesajdan ve dosyasından çıkan bilgi koça hiç dönmez', () async {
      final m = await sohbet.ekle(rol: 'ogrenci', metin: 'programım', ekler: [program]);
      await calistir('bilgi_yaz', {'bilgiler': [b('klasik', kaynak: 'dosya')], 'dosya': program, 'dosya_ozeti': 'özet'}, mesaj: 'baska-tur');
      await calistir('bilgi_yaz', {'bilgiler': [b('sözlü')]}, mesaj: m.id);
      await gizli.ekle('koc_sohbet', m.id);
      expect((await calistir('bilgi_ara', {'gecmis': true})).metin, 'Depoda buna uyan bilgi yok.');
      expect(await depo.gorunur(await gizli.hepsi()), isEmpty);
      final c = await calistir('bilgi_yaz', {'bilgiler': [b('test')]}, mesaj: 'm2');
      expect(c.metin, isNot(contains('klasik')));
      expect(await depo.hepsi(), hasLength(4)); // öğrencinin verisi duruyor
    });

    test('geri al: turun yazdığı bilgiler ve "işlendi" işareti birlikte kalkar', () async {
      final m = await sohbet.ekle(rol: 'ogrenci', metin: 'programım', ekler: [program]);
      await calistir('bilgi_yaz', {'bilgiler': [b('klasik', kaynak: 'dosya')], 'dosya': program, 'dosya_ozeti': 'özet'}, mesaj: m.id);
      await LedgerService(d).undoSession('koc:t1');
      expect(await depo.hepsi(), isEmpty);
      expect((await calistir('dosya_ac', {'yol': program})).metin, contains('HAM DOSYA'));
    });
  });
}
