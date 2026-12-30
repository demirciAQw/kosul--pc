// <kayit> bölümü: ayrıştırma, kısa kimlik, telefonda çalışan yeni kayıtlar, soru kesip deftere yazma,
// önbellekteki bağlam ve turun baştan sona akışı (Claude yalnız sahte taşıyıcı).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/features/alarm/alarm_providers.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';
import 'package:kocum/features/koc/domain/koc_zaman.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_defteri.dart';
import 'package:kocum/features/koc/domain/kisa_kimlik.dart';
import 'package:kocum/features/koc/domain/koc_hakkimda_oneri.dart';
import 'package:kocum/features/koc/domain/koc_kayit.dart';
import 'package:kocum/features/koc/domain/koc_v10_baglam.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/library/domain/library.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/uzun/domain/uzun_gorev.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

import 'istek_yardimci.dart';
import 'koc_cizelge_test.dart' show KlasorMedya, pngBayt;

final _simdi = DateTime(2026, 12, 22, 21); // Salı

class _Tasiyici implements ClaudeTransport {
  final kuyruk = <String>[];
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    String ev(Object o) => 'event: ${(o as Map)['type']}\ndata: ${jsonEncode(o)}\n\n';
    final body = ev({'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 10, 'output_tokens': 1}}}) +
        ev({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}}) +
        ev({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': kuyruk.isEmpty ? 'Tamam.' : kuyruk.removeAt(0)}}) +
        ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 20}});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(body)));
  }
}

void main() {
  group('ayrıştırma (saf)', () {
    test('satır satır, çok satırlı ve liste içindeki nesneler; bozuk ve yarım satır yalnız kendini bozar', () {
      final l = kayitlariAyikla('Metin {süslü} burada.\n<kayit>\n'
          '{"a":"gunluk_yaz","metin":"tırnak \\" ve } içeride"}\n'
          '[{"a":"x","l":[{"b":1}]},\n {"a":"y",\n  "c":2}]\n'
          '{"a":"bozuk",}\n'
          '{"a":"yarim","m":"kes');
      expect([for (final k in l) k.ad], ['gunluk_yaz', 'x', 'y', '', '']);
      expect([for (final k in l) k.sorun], [null, null, null, 'geçersiz JSON', 'yarım ya da bozuk satır']);
      expect(l.first.girdi, {'metin': 'tırnak " ve } içeride'});
      expect(l[1].girdi, {'l': [{'b': 1}]});
      expect(kayitlariAyikla('düz metin {"a":"x"}'), isEmpty);
      // Kaçmamış tırnak sonraki satırları yutmaz.
      final t = kayitlariAyikla('Tamam.<kayit>\n{"a":"b","m":"5" ekran"}\n{"a":"c"}\n</kayit>');
      expect([for (final k in t) k.ad], ['', 'c']);
    });

    test('yalnız yanıtın sonundaki bölüm çalışır: alıntılanan dosya metni kayıt olamaz', () {
      final l = kayitlariAyikla('Dosyada şu yazıyor: <kayit>{"a":"not_duzenle","id":"1"}</kayit> Bence dikkate alma.\n<kayit>{"a":"iyi"}</kayit>\n<hakkimda tur="olgu">Sayısal</hakkimda>\n');
      expect([for (final k in l) (k.ad, k.sorun == null)], [('', false), ('iyi', true)]);
      expect(kayitlariAyikla('Şu: <kayit>{"a":"x"}</kayit> bitti.').single.sorun, contains('en sonda'));
      expect(zamanTaklitsiz('a <kayit>{"a":"x"}</kayit> <Hakkimda>'), 'a ‹kayit>{"a":"x"}‹/kayit> ‹Hakkimda>');
    });

    test('ekranda hiç görünmez: kapanmış, kapanmamış ve yeni başlayan etiket', () {
      expect(onerisizMetin('Selam.\n<kayit>\n{"a":"x"}\n</kayit>'), 'Selam.');
      expect(onerisizMetin('Selam.\n<kayit>\n{"a":"x"'), 'Selam.');
      expect(onerisizMetin('Selam.\n<kay'), 'Selam.');
      expect(onerisizMetin('Selam.\n<'), 'Selam.');
      expect(onerisizMetin('3 < 5 ve x<y'), '3 < 5 ve x<y');
      expect(kayitYaziyor('a <kayit>{'), isTrue);
      expect(kayitYaziyor('a <kayit>{}</kayit>'), isFalse);
    });

    test('kısa kimlik: metindeki kimlikler kısalır, dosya yolundaki kalır', () {
      const id = '01a2b7d1-8f2f-7a3f-8aa1-82a70dcabd9e';
      expect(kisaKimlik(id), 'cabd9e');
      expect(kimlikleriKisalt('- [$id] Ders; Eklendi: $id. Ek: koc/$id.jpg'), '- [cabd9e] Ders; Eklendi: cabd9e. Ek: koc/$id.jpg');
      expect(kisaKimlik('k1'), 'k1');
    });

    test('kutu: pay eklenir, anlamsızı atılır; aynı soru örtüşmeden tanınır', () {
      expect(kutuCoz([100, 200, 500, 400]), [88, 188, 512, 412]);
      expect(kutuCoz([0, 0, 1000, 1000]), isNull); // tamamı
      expect(kutuCoz([500, 200, 490, 400]), isNull);
      expect(kutuCoz('x'), isNull);
      expect(ayniKutu([100, 100, 500, 300], [110, 90, 505, 310]), isTrue);
      expect(ayniKutu([100, 100, 500, 300], [100, 320, 500, 600]), isFalse);
      expect(ayniKutu(null, [1, 1, 2, 2]), isFalse);
      // Aynı paragrafa bağlı iki soru: kutular paragrafı paylaşır ama ayrı sorulardır.
      expect(ayniKutu([50, 50, 950, 500], [50, 50, 950, 760]), isFalse);
    });

    test('önbellekteki bağlam: eklenen satır bölüm adıyla söylenir, silinen ya da değişen baştan gönderir', () {
      const e = '## Takvim\n- a\n- b\n\n## Bilgi\n- x';
      expect(yavasEk(e, e), '');
      expect(yavasEk(e, '## Takvim\n- a\n- b\n- c\n\n## Bilgi\n- x\n- y'), 'Yeni, Takvim\n- c\nYeni, Bilgi\n- y');
      expect(yavasEk(e, '## Takvim\n- a\n\n## Bilgi\n- x'), isNull);
      expect(yavasEk(e, '## Takvim\n- a\n- B\n\n## Bilgi\n- x'), isNull);
      expect(yavasEk(e, '$e\n- ${'z' * 2000}'), isNull);
    });
  });

  group('kayıtlar', () {
    late AppDatabase d;
    late KocAracYurutucu y;
    late Directory kok;
    late KlasorMedya medya;
    final kesilen = <(List<int>?, int?)>[];

    setUp(() async {
      kesilen.clear();
      d = AppDatabase(NativeDatabase.memory());
      kok = await Directory.systemTemp.createTemp('koc_kayit');
      medya = KlasorMedya(kok);
      y = KocAracYurutucu(
        db: d,
        araclar: KocAraclari(d, kanal: 'uygulama', clock: () => _simdi),
        takvim: TakvimDeposu(d, clock: () => _simdi),
        yapilacak: YapilacakDeposu(d, clock: () => _simdi),
        kutuphane: DriftLibraryRepository(d),
        anlik: DriftAnlikRepository(d),
        gizli: KocGizliDeposu(d, clock: () => _simdi),
        medya: medya,
        kirp: (yol, kutu, {sayfa}) async {
          kesilen.add((kutu, sayfa));
          final f = File('${kok.path}/kesik${kesilen.length}.png');
          await f.writeAsBytes(pngBayt);
          return f.path;
        },
        clock: () => _simdi,
      );
    });
    tearDown(() async {
      await d.close();
      await kok.delete(recursive: true);
    });

    Future<String> calistir(String ad, Map<String, Object?> g, {bool hata = false}) async {
      final c = await y.calistir(ad, g, oturum: 'koc:t', mesajId: 'm1');
      expect(c.hata, hata, reason: '$ad: ${c.metin}');
      return c.metin;
    }

    test('uzun ödev ve her günkü iş; aynı ödev iki kez yazılmaz; kısa kimlikle güncellenir', () async {
      final m = await calistir('yapilacak_ekle', {'baslik': 'Edebiyat dönem ödevi', 'tur': 'odev', 'baslangic': '2026-12-23', 'son_tarih': '2027-01-10'});
      expect(m, matches(RegExp(r'^Eklendi: [0-9a-f]{6}$')));
      expect(await calistir('yapilacak_ekle', {'baslik': 'edebiyat dönem ödevi', 'tur': 'odev', 'baslangic': '2026-12-23', 'son_tarih': '2027-01-10'}), startsWith('Zaten vardı'));
      final kisa = m.split(' ').last;
      await calistir('yapilacak_guncelle', {'id': kisa, 'her_gun': true, 'bugun_yapildi': true});
      final r = (await YapilacakDeposu(d).hepsi()).single;
      expect((r.baslangic, r.sonTarih, r.herGun), (DateTime(2026, 12, 23), DateTime(2027, 1, 10), true));
      expect(r.bitenGunler, {'2026-12-22'});
      expect((await y.calistir('yapilacak_ekle', {'baslik': 'x', 'tur': 'odev', 'baslangic': '2026-12-23', 'son_tarih': '2026-12-20'}, oturum: 't')).hata, isTrue);
    });

    test('çalışma saati: etüdün işi ve sonucu; tek seferlik çalışma bir kez açılır; kitap adıyla bulunur', () async {
      final etut = await TakvimDeposu(d).ekle(tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: gunMaskesi([2]), baslangicDk: 1110, bitisDk: 1200);
      await DriftLibraryRepository(d).save(Book(id: 'k1', title: '345 TYT Matematik', examType: 'TYT', subject: 'Matematik', pageCount: 0, avgQuestionsPerPage: 0, createdAt: _simdi));
      await calistir('calisma_yaz', {'id': kisaKimlik(etut), 'gun': '2026-12-22', 'ne': 'Türev testi 5', 'ders': 'TYT Matematik', 'kitap': '345 tyt matematik'});
      await calistir('calisma_yaz', {'id': kisaKimlik(etut), 'gun': '2026-12-22', 'durum': 'yarim', 'sonuc': '12 soru çözdü'});
      for (var i = 0; i < 2; i++) {
        await calistir('calisma_yaz', {'gun': '2026-12-23', 'baslangic': '17:00', 'bitis': '18:00', 'ne': 'Fizik föyü'});
      }
      final l = await y.planlar.hepsi(bas: '2026-12-22');
      expect([for (final p in l) (p.gun, p.takvimId == null, p.ne, p.kitapId, p.durum.name, p.sonuc)], [
        ('2026-12-22', false, 'Türev testi 5', 'k1', 'yarim', '12 soru çözdü'),
        ('2026-12-23', true, 'Fizik föyü', null, 'planli', null),
      ]);
      await calistir('calisma_yaz', {'id': kisaKimlik(etut), 'gun': '2026-12-23', 'ne': 'x'}, hata: true); // çarşamba etüt yok
      await calistir('calisma_yaz', {'gun': '2026-12-23', 'ne': 'x'}, hata: true);
    });

    test('koçun alarmı açılmaz, onay bekler; aynısı ikinci kez kurulmaz', () async {
      await calistir('alarm_kur', {'saat': '06:45', 'gunler': [1, 2], 'metin': 'Kalk'});
      expect(await calistir('alarm_kur', {'saat': '06:45', 'gunler': [1, 2]}), startsWith('Zaten vardı'));
      await calistir('alarm_kur', {'zaman': '2026-12-23T07:00'});
      expect({for (final a in await y.alarmlar.hepsi()) a.durum}, {AlarmDurumu.bekliyor});
      await calistir('alarm_kur', {'zaman': '2026-12-20T07:00'}, hata: true); // geçmiş
      await calistir('alarm_kur', {'saat': '07:00'}, hata: true);
    });

    test('öğrencinin istediği alarm sorulmadan açılır; onay bekleyenin aynısıysa o açılır', () async {
      await calistir('alarm_kur', {'saat': '06:45', 'gunler': [1, 2]});
      expect(await calistir('alarm_kur', {'saat': '06:45', 'gunler': [1, 2], 'istendi': true}), startsWith('kurdum'));
      expect([for (final a in await y.alarmlar.hepsi()) a.durum], [AlarmDurumu.acik]);
      final m = await calistir('alarm_kur', {'zaman': '2026-12-23T07:00', 'tur': 'uyanma', 'metin': 'Deneme var', 'istendi': true});
      expect(m, contains('Sesi seçili değil'), reason: 'sessiz uyanma alarmı kolay kaçar, koç bilsin');
      final a = (await y.alarmlar.hepsi()).firstWhere((a) => a.zaman != null);
      expect((a.zaman, a.tur, a.metin, a.durum), (DateTime(2026, 12, 23, 7), AlarmTuru.uyanma, 'Deneme var', AlarmDurumu.acik));
      expect(await calistir('alarm_kur', {'zaman': '2026-12-23T07:00', 'tur': 'uyanma', 'istendi': true}), startsWith('Zaten vardı'));
    });

    test('alarmı değiştirir ve kapatır: yalnız saat verilince günleri kalır; çalışma saatininki buradan değişmez', () async {
      await calistir('alarm_kur', {'saat': '06:45', 'gunler': [1, 2], 'istendi': true});
      final id = (await y.alarmlar.hepsi()).single.id;
      await calistir('alarm_kur', {'id': kisaKimlik(id), 'saat': '07:15', 'istendi': true});
      var a = (await y.alarmlar.hepsi()).single;
      expect((a.dk, a.gunler, a.durum), (435, gunMaskesi([1, 2]), AlarmDurumu.acik));
      await calistir('alarm_kur', {'id': kisaKimlik(id), 'saat': '05:00'}, hata: true); // istenmeden değişmez
      await calistir('alarm_kur', {'id': kisaKimlik(id), 'durum': 'kapali', 'istendi': true});
      a = (await y.alarmlar.hepsi()).single;
      expect((a.dk, a.durum), (435, AlarmDurumu.kapali));
      // Aynı saate istenmeden yapılan öneri yeni satırdır: Hayır, öğrencinin kapattığını silmez.
      await calistir('alarm_kur', {'saat': '07:15', 'gunler': [1, 2]});
      final l = await y.alarmlar.hepsi();
      expect([for (final x in l) x.durum], unorderedEquals([AlarmDurumu.kapali, AlarmDurumu.bekliyor]));
      await y.alarmlar.cevapla([for (final x in l) if (x.durum == AlarmDurumu.bekliyor) x], false);
      expect((await y.alarmlar.hepsi()).single.id, id);
      final ders = await y.alarmlar.ekle(anahtar: 'etut:e');
      await calistir('alarm_kur', {'id': ders, 'saat': '08:00', 'istendi': true}, hata: true);
      await calistir('alarm_kur', {'id': 'yok', 'istendi': true}, hata: true);
    });

    test('tek seferlik alarm haftalığa çevrilince saati kalır; susturulmuşsa ya da ders alarmı kapalıysa çalmayacağı söylenir', () async {
      await calistir('alarm_kur', {'zaman': '2026-12-23T07:00', 'istendi': true});
      final id = (await y.alarmlar.hepsi()).single.id;
      await calistir('alarm_kur', {'id': id, 'gunler': [1, 2, 3, 4, 5], 'istendi': true});
      final a = (await y.alarmlar.hepsi()).single;
      expect((a.zaman, a.gunler, a.dk), (null, haftaIci, 420));
      await y.alarmlar.ayarYaz(AlarmAyarlari(susBitis: DateTime(2026, 12, 25)));
      expect(await calistir('alarm_kur', {'zaman': '2026-12-24T09:00', 'istendi': true}), contains('ÇALMAZ'));
      expect(await calistir('alarm_kur', {'zaman': '2026-12-26T09:00', 'istendi': true}), isNot(contains('ÇALMAZ')));
    });

    test('haftalık uyanma alarmı kapalı duran varsayılan satıra yazılır, ikincisi açılmaz', () async {
      await y.alarmlar.varsayilaniKur();
      await calistir('alarm_kur', {'saat': '06:30', 'gunler': [1, 2, 3, 4, 5], 'tur': 'uyanma', 'istendi': true});
      final a = (await y.alarmlar.hepsi()).single;
      expect((a.id, a.dk, a.durum), (uyanmaAlarmId, 390, AlarmDurumu.acik));
    });

    test('uzun vadeli görev: ekler, adım bitirir, kalan adımları yeniler, not düşer, kapatır', () async {
      await calistir('uzun_gorev_yaz', {'baslik': 'TÜBİTAK projesi', 'son_tarih': '2027-03-01', 'adimlar': ['Konu seç', 'Danışmana sor', 'Rapor yaz']});
      expect(await calistir('uzun_gorev_yaz', {'baslik': 'tübitak projesi'}), startsWith('Zaten vardı'));
      final id = (await y.uzun.hepsi()).single.id;
      await calistir('uzun_gorev_yaz', {'id': kisaKimlik(id), 'adim_bitti': 1, 'adimlar': ['Danışmanla görüş', 'Deney', 'Rapor'], 'gelisme': 'konu: su arıtma'});
      var g = await y.uzun.bul(id);
      expect([for (final a in g!.adimlar) (a.metin, a.bitti != null)], [('Konu seç', true), ('Danışmanla görüş', false), ('Deney', false), ('Rapor', false)]);
      expect((g.gelismeler.single.metin, g.siradaki, g.sonTarih), ('konu: su arıtma', 1, DateTime(2027, 3)));
      await calistir('uzun_gorev_yaz', {'id': id, 'durum': 'bekliyor', 'bekledigi': 'danışman cevabı'});
      expect(uzunGorevOzeti(await y.uzun.hepsi(), _simdi), contains('BEKLİYOR: danışman cevabı'));
      await calistir('uzun_gorev_yaz', {'id': id, 'adim_bitti': 9}, hata: true);
      await calistir('uzun_gorev_yaz', {'id': id, 'durum': 'bitti'});
      g = await y.uzun.bul(id);
      expect((g!.durum, g.bekledigi, g.bittiAt), (UzunDurum.bitti, '', _simdi));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'uzun_gorevler' AND kaynak = 'claude'").get(), isNotEmpty);
    });

    test('koçun takvimi: yazar, geleceğe yazmaz, gün gün okur; konu durumu bulur', () async {
      await calistir('okulda_islenen_yaz', {'tarih': '2026-12-15', 'ders': 'AYT Matematik', 'konu': 'Türev'});
      expect(await calistir('okulda_islenen_yaz', {'tarih': '2026-12-15', 'ders': 'AYT Matematik', 'konu': 'türev', 'not_aldi': true}), startsWith('Zaten vardı'));
      await calistir('gunluk_yaz', {'gun': '2026-12-22', 'ders': 'AYT Matematik', 'konu': 'Türev', 'tur': 'zorlandi', 'metin': 'teğet denklemi', 'kaynak': 'ogrenci_dedi'});
      await calistir('gunluk_yaz', {'gun': '2026-12-23', 'tur': 'gun', 'metin': 'x', 'kaynak': 'cikarim'}, hata: true);
      final m = await calistir('gunluk_oku', {'bas': '2026-12-14', 'bit': '2026-12-22'});
      expect(m, contains('2026-12-15:\n- AYT Matematik · Okulda: Türev'));
      expect(m, contains('Zorlandı: Türev: teğet denklemi (sen söyledin)'));
      expect(await calistir('gunluk_oku', {'bas': '2026-12-22', 'bit': '2026-12-22'}), contains('Çizelge:'));
      await calistir('gunluk_oku', {'bas': '2026-10-01', 'bit': '2026-12-22'}, hata: true);
      expect(await calistir('konu_durumu', {'konu': 'türev'}), contains('Türev'));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_gunluk' AND kaynak = 'claude'").get(), isNotEmpty);
    });

    test('soru: kutusu kesilir, tarifi yazılır, aynı soru ikinci kez kaydedilmez, geri alınır', () async {
      final ek = await medya.importFile((File('${kok.path}/a.jpg')..writeAsBytesSync(pngBayt)).path, bucket: 'koc');
      await y.sohbet.ekle(rol: 'ogrenci', metin: 'bunları yapamadım', ekler: [ek]);
      Map<String, Object?> s(List<int> kutu, String ozet) =>
          {'ek': ek, 'kutu': kutu, 'ders': 'AYT Kimya', 'durum': 'bos', 'konu': 'Çözünürlük', 'beceri': 'Kçç hesabı', 'hata': 'birim karıştırma', 'ozet': ozet, 'dogru_cevap': 'C'};
      await calistir('soru_kaydet', s([50, 60, 950, 400], 'Doymuş çözeltide iyon derişimi'));
      await calistir('soru_kaydet', s([50, 420, 950, 800], 'Ortak iyon etkisi'));
      expect(await calistir('soru_kaydet', s([55, 65, 940, 405], 'aynısı')), startsWith('Bu soru zaten defterde'));
      expect(kesilen.map((k) => k.$1), [
        [38, 48, 962, 412],
        [38, 408, 962, 812],
      ]);
      final kartlar = await d.select(d.questionCards).get();
      expect(kartlar, hasLength(2));
      expect(kartlar.map((k) => (k.subject, k.topicText, k.correctAnswer)).toSet(), {('AYT Kimya', 'Çözünürlük', 'C')});

      // Az token: arama telefonda, koça tek satır döner.
      final l = await calistir('soru_listele', {'ara': 'ortak iyon'});
      expect(l.split('\n'), hasLength(1));
      expect(l, contains('boş · AYT Kimya · Çözünürlük | Kçç hesabı | birim karıştırma | Ortak iyon etkisi'));
      expect(await calistir('soru_listele', {'ara': 'türev'}), 'Bu ölçütlere uyan soru yok.');

      // Geri al: koçun bu turda yaptıkları birlikte gider.
      await LedgerService(d).undoSession('koc:t');
      expect(await d.select(d.questionCards).get(), isEmpty);
      expect((await KocSoruDefteri(d).kayitli(ek, [38, 48, 962, 412], null)).id, isNull);
    });

    test('soru numarası ayrıysa ayrı kart; kutusuz ikinci soru için kutu istenir', () async {
      final ek = await medya.importFile((File('${kok.path}/a.jpg')..writeAsBytesSync(pngBayt)).path, bucket: 'koc');
      await y.sohbet.ekle(rol: 'ogrenci', metin: 'paragraf', ekler: [ek]);
      final g = {'ek': ek, 'ders': 'TYT Türkçe', 'durum': 'yanlis', 'konu': 'Paragraf'};
      await calistir('soru_kaydet', {...g, 'kutu': [50, 50, 950, 800], 'soru_no': 8, 'ozet': 'ana düşünce'});
      await calistir('soru_kaydet', {...g, 'kutu': [50, 50, 950, 820], 'soru_no': 9, 'ozet': 'çıkarım'});
      expect({for (final o in (await KocSoruDefteri(d).hepsi()).values) o.ozet}, {'ana düşünce', 'çıkarım'});
      expect(await calistir('soru_kaydet', {...g, 'ozet': 'başka'}, hata: true), contains('kutu'));
      expect(await calistir('soru_kaydet', {...g, 'soru_no': 9, 'ozet': 'çıkarım'}), startsWith('Bu soru zaten defterde'));
    });

    test('mesaj gizlenince ondan çıkan soru ve not koça gitmez', () async {
      final ek = await medya.importFile((File('${kok.path}/a.jpg')..writeAsBytesSync(pngBayt)).path, bucket: 'koc');
      final m = await y.sohbet.ekle(rol: 'ogrenci', metin: 'özel  bir Soru: 2+2 kaç?', ekler: [ek]);
      final o = {'ders': 'TYT Matematik', 'durum': 'bos', 'konu': 'x'};
      await calistir('soru_kaydet', {...o, 'ek': ek, 'ozet': 'foto'});
      await calistir('soru_kaydet', {...o, 'metin': 'Özel bir soru: 2+2 kaç?', 'ozet': 'yazı'});
      await y.calistir('gunluk_yaz', {'gun': '2026-12-22', 'ders': 'TYT Matematik', 'tur': 'zorlandi', 'konu': 'x', 'metin': 'ÖZEL-NOT', 'kaynak': 'ogrenci_dedi'}, oturum: 't', mesajId: m.id);
      expect(await calistir('gunluk_oku', {'bas': '2026-12-22', 'bit': '2026-12-22'}), contains('ÖZEL-NOT'));
      await y.gizli.ekle('koc_sohbet', m.id);
      expect(await calistir('soru_listele', {}), 'Bu ölçütlere uyan soru yok.');
      expect(await calistir('gunluk_oku', {'bas': '2026-12-22', 'bit': '2026-12-22'}), isNot(contains('ÖZEL-NOT')));
      expect(await y.gunluk.son(bas: '2026-12-20'), hasLength(1), reason: 'öğrenci kendi takviminde görür');
    });

    test('silme önerisi yalnız var olan ve gizli olmayan kayda yapılır; uzun kimlik sonu da açılır', () async {
      final id = await YapilacakDeposu(d, clock: () => _simdi).ekle(baslik: 'x', tur: YapilacakTuru.gorev);
      await calistir('silme_oner', {'tablo': 'yapilacaklar', 'id': 'ffffff', 'neden': 'y'}, hata: true);
      await calistir('silme_oner', {'tablo': 'yapilacaklar', 'id': id.substring(id.length - 12), 'neden': 'y'});
      expect((await d.select(d.silmeOnerileri).get()).single.satirId, id);
    });

    test('yeniden yazılan cevap çizelgeyi ve takibi çiftlemez', () async {
      for (var i = 0; i < 2; i++) {
        await calistir('cizelge_yaz', {'baslangic': '2026-12-22T15:00', 'bitis': '2026-12-22T16:00', 'tur': 'calisma', 'aciklama': 'föy $i', 'kaynak': 'ogrenci_dedi', 'guven': 2});
        await calistir('takip_ekle', {'soru': 'Föy bitti mi?', 'sorulacak': '2026-12-22T2$i:00'});
      }
      expect(await d.select(d.kocCizelge).get(), hasLength(1));
      expect(await d.select(d.kocTakipler).get(), hasLength(1));
    });

    test('PDF sorusu: sayfasıyla kesilir; kesilemeyen PDF kaydedilmez', () async {
      final ek = await medya.importFile((File('${kok.path}/a.pdf')..writeAsStringSync('%PDF')).path, bucket: 'koc');
      await y.sohbet.ekle(rol: 'ogrenci', metin: 'test', ekler: [ek]);
      final g = {'ek': ek, 'sayfa': 3, 'kutu': [50, 60, 480, 400], 'ders': 'TYT Fizik', 'durum': 'yanlis', 'konu': 'Hareket', 'ozet': 'Ortalama hız'};
      await calistir('soru_kaydet', g);
      expect(kesilen.single.$2, 3);
      final kirpicisiz = KocAracYurutucu(
          db: d, araclar: y.araclar, takvim: y.takvim, yapilacak: y.yapilacak, kutuphane: y.kutuphane, anlik: y.anlik, gizli: y.gizli, medya: medya, clock: () => _simdi);
      expect((await kirpicisiz.calistir('soru_kaydet', {...g, 'sayfa': 4}, oturum: 't')).hata, isTrue);
    });

    test('yazılarak sorulan soru metniyle ve bir kez kaydedilir', () async {
      const g = {'metin': 'f(x)=x² ise f(3) kaçtır? A) 6 B) 9', 'ders': 'TYT Matematik', 'durum': 'yanlis', 'konu': 'Fonksiyonlar', 'ozet': 'Değer bulma', 'verilen_cevap': 'A', 'dogru_cevap': 'B'};
      await calistir('soru_kaydet', g);
      await calistir('soru_kaydet', {...g, 'metin': 'F(x)=x²  ise f(3) kaçtır? A) 6 B) 9'});
      final k = (await d.select(d.questionCards).get()).single;
      expect((k.note, k.questionImage, k.correctAnswer), ('Soru: f(x)=x² ise f(3) kaçtır? A) 6 B) 9', null, 'B'));
      await calistir('soru_kaydet', {'ders': 'TYT Matematik', 'durum': 'yanlis', 'konu': 'x', 'ozet': 'y'}, hata: true);
    });

    test('soru güncelle: yalnız koçun tarifi yazılırsa öğrenciye satır yok; durum değişir', () async {
      await d.into(d.questionCards).insert(QuestionCardsCompanion.insert(searchText: '', 
          id: '01a2b7d1-8f2f-7a3f-8aa1-82a70dcabd9e', status: 'blank', origin: 'independent', sourceName: 'x', subject: 'TYT Matematik', difficulty: 5, createdAt: _simdi, questionImage: const Value('questions/a.webp')));
      final c = await y.calistir('soru_guncelle', {'id': 'cabd9e', 'beceri': 'oran', 'ozet': 'Yaş problemi'}, oturum: 't');
      expect((c.hata, c.ozet), (false, null));
      await calistir('soru_guncelle', {'id': 'cabd9e', 'durum': 'yanlis', 'neden': 'calculation'});
      final k = (await d.select(d.questionCards).get()).single;
      expect((k.status, k.reason), ('wrong', 'calculation'));
      expect(await calistir('soru_listele', {'ara': 'yaş problem'}), contains('[cabd9e] 22.12 yanlış'));
    });

    test('soru göster: gizli ve olmayan soru listeye girmez', () async {
      for (final id in ['s1', 's2', 's3']) {
        await d.into(d.questionCards).insert(QuestionCardsCompanion.insert(searchText: '', id: id, status: 'wrong', origin: 'independent', sourceName: 'x', subject: 'TYT Matematik', difficulty: 5, createdAt: _simdi));
      }
      await y.gizli.ekle('question_cards', 's2');
      await calistir('soru_goster', {'idler': ['s1', 's2', 'yok', 's3'], 'sec': 's3'});
      expect(y.gosterilen!.idler, ['s1', 's3']);
      expect(y.gosterilen!.sec, 's3');
      await calistir('soru_goster', {'idler': ['s2']}, hata: true);
    });
  });

  group('tur', () {
    late AppDatabase db;
    late _Tasiyici tr;
    late ProviderContainer c;
    var simdi = _simdi;

    setUp(() async {
      simdi = _simdi;
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      tr = _Tasiyici();
      c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-api03-DENEME-1234567890abcd'))),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => simdi = simdi.add(const Duration(seconds: 1))),
        kocSohbetBakimiProvider.overrideWithValue(null),
      ]);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      await c.read(kocAyarlarProvider.future);
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });
    Future<void> yaz(String m) => c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m);

    test('kayıtlar sohbette görünmez; bozuk olanı koç aynı turda bir kez düzeltir, yine olmazsa sonraki mesajda görür', () async {
      tr.kuyruk.add('Eline sağlık.\n<kayit>\n'
          '{"a":"yapilacak_ekle","baslik":"Biyoloji 25 soru","tur":"odev","son_tarih":"2026-12-23"}\n'
          '{"a":"gunluk_yaz","gun":"2026-12-22","ders":"AYT Fizik","tur":"yapti","metin":"föy bitti","kaynak":"ogrenci_dedi"}\n'
          '{"a":"takip_ekle","soru":"x"}\n'
          '{"a":"olmayan"}\n</kayit>');
      // Düzeltme cevabı: biri düzelir, öbürü yine bozuk.
      tr.kuyruk.add('<kayit>\n{"a":"takip_ekle","soru":"Biyoloji bitti mi?","sorulacak":"2026-12-23T20:00"}\n{"a":"olmayan"}\n</kayit>');
      await yaz('föyü bitirdim, yarına biyoloji var');
      expect(tr.istekler, hasLength(2), reason: 'düzeltme bir kez istenir');
      final ek = mesajlari(tr.istekler.last);
      expect(ek[ek.length - 2]['role'], 'assistant');
      expect(yazisi(ek.last), allOf(startsWith('[Uygulama]'), contains('- takip_ekle: girdi.sorulacak gerekli'), contains('- olmayan: böyle bir kayıt yok')));
      final l = await c.read(kocSohbetDeposuProvider).hepsi();
      expect([for (final m in l) (m.kaynak, m.metin)], [
        ('ben', 'föyü bitirdim, yarına biyoloji var'),
        ('claude', 'Eline sağlık.'),
        (kocIslemKaynagi, '• Yapılacaklara ekledim: Biyoloji 25 soru'),
      ]);
      expect((await db.select(db.kocGunluk).get()).single.metin, 'föy bitti');
      expect((await db.select(db.kocTakipler).get()).single.soru, 'Biyoloji bitti mi?');
      expect(await db.select(db.yapilacaklar).get(), hasLength(1), reason: 'yazılmış kayıt ikinci kez yazılmaz');
      await yaz('tamam o zaman');
      final b = baglami(tr.istekler.last);
      expect(b.split('\n'), isNot(contains(startsWith('- takip_ekle: '))));
      expect(b, contains('- olmayan: böyle bir kayıt yok'));
      await yaz('peki o zaman');
      expect(baglami(tr.istekler.last), isNot(contains('Kaydedilemeyenler')));
      // Yalnız kayıt yazan yanıt öğrenciyi cevapsız bırakmaz.
      tr.kuyruk.add('<kayit>\n{"a":"gunluk_yaz","gun":"2026-12-22","tur":"gun","metin":"yorgun","kaynak":"ogrenci_dedi"}\n</kayit>');
      await yaz('yorgunum');
      expect((await c.read(kocSohbetDeposuProvider).hepsi()).last.metin, 'Tamam.');
    });

    test('yeni bilgi önbellekteki bağlamı bozmaz: eklenen ayrıca gider; silinince baştan yazılır', () async {
      await KocAyarDeposu(db).yaz(const KocAyarlari(duzen: KocDuzeni.guclu));
      final hakkimda = c.read(kocHakkimdaDeposuProvider);
      final id = await hakkimda.ekle('Sabahları zor uyanır');
      await yaz('a');
      await hakkimda.ekle('Badminton oynar');
      await yaz('b');
      expect(jsonEncode(tr.istekler[1]['system']), jsonEncode(tr.istekler[0]['system']));
      expect(baglami(tr.istekler[1]), contains('Yeni, Hakkımda\n- Badminton oynar'));
      await db.customStatement('DELETE FROM koc_hakkimda WHERE id = ?', [id]);
      await yaz('c');
      final sistem = jsonEncode(tr.istekler[2]['system']);
      expect(sistem, contains('Badminton'));
      expect(sistem, isNot(contains('zor uyanır')));
      expect(baglami(tr.istekler[2]), isNot(contains('Yeni, Hakkımda')));
    });

    test('koçun alarmı ve gösterdiği sorular: alarm onay bekler, cevap Claude\'a mesaj göndermez; keşif açılır', () async {
      for (final id in ['s1', 's2']) {
        await db.into(db.questionCards).insert(QuestionCardsCompanion.insert(searchText: '', id: id, status: 'wrong', origin: 'independent', sourceName: 'x', subject: 'AYT Kimya', difficulty: 5, createdAt: _simdi, topicText: const Value('Gazlar')));
      }
      var istek = 0;
      c.listen(kocKesifIstegiProvider, (_, __) => istek++);
      tr.kuyruk.add('İkisine bakalım.\n<kayit>{"a":"soru_goster","idler":["s1","s2"],"sec":"s2","baslik":"Gazlar"}\n{"a":"alarm_kur","saat":"06:45","gunler":[1,2,3,4,5]}</kayit>');
      await yaz('kimya yanlışlarım');
      expect(istek, 1);
      expect(c.read(kocKesifProvider)!.sec, 's2');
      final alarmlar = c.read(alarmDeposuProvider);
      await alarmlar.cevapla(await alarmlar.hepsi(), true);
      expect(tr.istekler, hasLength(1));
      c.read(kocKesifProvider.notifier).sec('s1');
      await yaz('bu soru');
      final b = baglami(tr.istekler.last);
      expect(b, contains('## Ekranda (öğrencinin baktığı soru)\n[s1] 22.12 yanlış · AYT Kimya · Gazlar'));
      expect(b, allOf(contains('alarmlar (1)'), contains('# Rehber: soru')));
    });
  });
}
