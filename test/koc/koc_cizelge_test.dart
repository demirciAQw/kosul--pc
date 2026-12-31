import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_arama_deposu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ara.dart';
import 'package:kocum/features/koc/domain/gun_cizelgesi.dart';
import 'package:kocum/features/koc/domain/koc_cizelge.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/notes/domain/notes.dart';
import 'package:kocum/features/notes/data/note_repository_impl.dart';
import 'package:kocum/features/question_bank/data/question_card_repository_impl.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

final simdi = DateTime(2026, 12, 22, 21, 0);

/// Geçici klasörde basit medya deposu (path_provider olmadan).
class KlasorMedya implements MediaStorage {
  KlasorMedya(this.kok);
  final Directory kok;
  var _n = 0;

  @override
  Future<String> importFile(String sourcePath, {required String bucket}) async {
    final rel = '$bucket/f${_n++}${sourcePath.substring(sourcePath.lastIndexOf('.'))}';
    final hedef = File('${kok.path}/$rel');
    await hedef.parent.create(recursive: true);
    await File(sourcePath).copy(hedef.path);
    return rel;
  }

  @override
  File resolve(String relativePath) => File('${kok.path}/$relativePath');

  @override
  Future<void> delete(String relativePath) async {
    final f = resolve(relativePath);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> discardTemp(String? absolutePath) async {}
}

/// 1x1 PNG.
final pngBayt = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');

void main() {
  group('özetler (saf)', () {
    test('çizelge: bloklar, çelişki ve bilinmeyen aralıklar', () {
      final k = [
        CizelgeKaydi(id: 'u', baslangic: DateTime(2026, 12, 21, 23, 30), bitis: DateTime(2026, 12, 22, 7), tur: CizelgeTuru.uyku, kaynak: CizelgeKaynagi.ogrenciDedi),
        CizelgeKaydi(id: 'd', baslangic: DateTime(2026, 12, 22, 8), bitis: DateTime(2026, 12, 22, 15), tur: CizelgeTuru.ders, kaynak: CizelgeKaynagi.takvim, guven: 3),
        CizelgeKaydi(id: 'c', baslangic: DateTime(2026, 12, 22, 14), bitis: DateTime(2026, 12, 22, 16), tur: CizelgeTuru.calisma, kaynak: CizelgeKaynagi.ogrenciDedi, ders: 'TYT Matematik', guven: 1),
        CizelgeKaydi(id: 't', baslangic: DateTime(2026, 12, 22, 14, 30), bitis: DateTime(2026, 12, 22, 15), tur: CizelgeTuru.telefon, kaynak: CizelgeKaynagi.ekran),
      ];
      final bas = simdi.subtract(const Duration(hours: 24));
      final s = cizelgeMetni(gunCizelgesi(gun: simdi, simdi: simdi, bloklar: k), bas: bas, son: simdi);
      expect(s, contains('- 08:00–15:00 Okul dersi: [d] (takvim planı, güçlü) · ÇELİŞKİ: 14:00 Çalışma: TYT Matematik'));
      expect(s, contains('- 14:00–16:00 Çalışma: TYT Matematik: [c] (öğrenci söyledi, zayıf) · ÇELİŞKİ: 08:00 Okul dersi'));
      // Telefon başka blokla çelişki sayılmaz.
      expect(s, contains('- 14:30–15:00 Telefon: [t] (ekran süresi, orta)\n'));
      expect(s, contains('Bilinmeyen aralıklar (uydurma, uygun anda sor): Pzt 21:00–Pzt 23:30, 07:00–08:00, 16:00–21:00'));
      expect(cizelgeMetni(const [], bas: bas, son: simdi), 'Bilinmeyen aralıklar (uydurma, uygun anda sor): Pzt 21:00–21:00');
    });

    test('takip özeti', () {
      final t = takipOzeti([
        KocTakip(id: 't2', soru: 'Sonra', sorulacak: DateTime(2026, 12, 23, 18)),
        KocTakip(id: 't1', soru: 'Matematik neden düştü?', sorulacak: DateTime(2026, 12, 22, 20), sayac: 1),
      ], simdi);
      expect(t.split('\n').first, '- [t1] ŞİMDİ SOR: Matematik neden düştü? · 1 kez soruldu');
      expect(t, contains('[t2] Çar 18:00 sonra: Sonra'));
    });
  });

  group('araçlar', () {
    late AppDatabase d;
    late KocAracYurutucu y;
    late KlasorMedya medya;
    late Directory kok;

    setUp(() async {
      d = AppDatabase(NativeDatabase.memory());
      kok = await Directory.systemTemp.createTemp('koc_cizelge');
      medya = KlasorMedya(kok);
      y = KocAracYurutucu(
        db: d,
        araclar: KocAraclari(d, kanal: 'uygulama', clock: () => simdi),
        takvim: TakvimDeposu(d, clock: () => simdi),
        yapilacak: YapilacakDeposu(d, clock: () => simdi),
        kutuphane: DriftLibraryRepository(d),
        anlik: DriftAnlikRepository(d),
        gizli: KocGizliDeposu(d, clock: () => simdi),
        medya: medya,
        clock: () => simdi,
      );
    });
    tearDown(() async {
      await d.close();
      await kok.delete(recursive: true);
    });

    Future<KocAracCevabi> calistir(String ad, Map<String, Object?> g) => y.calistir(ad, g, oturum: 'koc:test');

    test('çizelge: yazılır, öğrenciye işlem satırı yok, geleceğe yazılmaz, defter dışı', () async {
      final c = await calistir('cizelge_yaz', {'baslangic': '2026-12-21T23:40', 'bitis': '2026-12-22T07:00', 'tur': 'uyku', 'kaynak': 'ogrenci_dedi', 'guven': 2});
      expect(c.hata, isFalse);
      expect(c.ozet, isNull);
      final gelecek = await calistir('cizelge_yaz', {'baslangic': '2026-12-23T08:00', 'tur': 'ders', 'kaynak': 'takvim', 'guven': 3});
      expect(gelecek.hata, isTrue);
      final kayitlar = await y.cizelge.cizelge(simdi.subtract(const Duration(hours: 24)), simdi);
      expect(kayitlar.single.tur, CizelgeTuru.uyku);
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_cizelge'").get(), isEmpty);
      final id = kayitlar.single.id;
      expect((await calistir('cizelge_duzelt', {'id': id, 'guven': 3})).hata, isFalse);
      expect((await y.cizelge.cizelge(simdi.subtract(const Duration(hours: 24)), simdi)).single.guven, 3);
      final gun = await calistir('cizelge_oku', {'gun': '2026-12-21'});
      expect(gun.metin, contains('Uyku'));
    });

    test('okulda işlenen: deftere claude kaynağıyla geçer', () async {
      final c = await calistir('okulda_islenen_yaz', {'tarih': '2026-12-22', 'ders': 'TYT Matematik', 'konu': 'Türev', 'not_aldi': true});
      expect(c.ozet, 'Okulda işleneni kaydettim: TYT Matematik · Türev');
      final kayit = (await y.cizelge.okul(bas: DateTime(2026, 12, 1))).single;
      expect((kayit.konu, kayit.notAldi), ('Türev', true));
      final defter = await d.customSelect("SELECT kaynak, oturum_id FROM degisiklikler WHERE tablo = 'okulda_islenen'").get();
      expect(defter.single.read<String>('kaynak'), 'claude');
      expect(defter.single.read<String>('oturum_id'), 'koc:test');
    });

    test('takip: konur, geçiştirilince ertelenir, cevapla kapanır', () async {
      await calistir('takip_ekle', {'soru': 'Matematik denemesinde ne oldu?', 'sorulacak': '2026-12-23T18:00'});
      final id = (await y.cizelge.acikTakipler()).single.id;
      expect((await calistir('takip_guncelle', {'id': id, 'sonuc': 'gecistirdi', 'yeniden_sor': '2026-12-24T18:00'})).hata, isFalse);
      final t = (await y.cizelge.acikTakipler()).single;
      expect((t.sayac, t.sorulacak), (1, DateTime(2026, 12, 24, 18)));
      expect((await calistir('takip_guncelle', {'id': id, 'sonuc': 'gecistirdi'})).hata, isTrue);
      await calistir('takip_guncelle', {'id': id, 'sonuc': 'cevaplandi', 'not': 'süre yetmemiş'});
      expect(await y.cizelge.acikTakipler(), isEmpty);
    });

    var kartNo = 0;
    Future<String> kart({String? foto, String ders = 'TYT Matematik'}) async {
      final id = 'k${kartNo++}';
      await DriftQuestionCardRepository(d).insert(QuestionCard(
        id: id,
        status: QuestionStatus.wrong,
        origin: QuestionOrigin.independent,
        sourceName: 'Föy',
        subject: ders,
        difficulty: 5,
        createdAt: DateTime(2026, 12, 22, 16),
        questionImage: foto,
      ));
      return id;
    }

    test('soru listele/aç: gizli kart hiç dönmez; fotoğraf görsel blok olarak gelir', () async {
      const foto = 'questions/s.png';
      await medya.resolve(foto).parent.create(recursive: true);
      await medya.resolve(foto).writeAsBytes(pngBayt);
      final acik = await kart(foto: foto);
      final gizli = await kart(ders: 'AYT Fizik');
      await KocGizliDeposu(d).ekle('question_cards', gizli);

      final liste = (await calistir('soru_listele', {'bas_tarih': '2026-12-22', 'bit_tarih': '2026-12-22', 'durum': 'yanlis'})).metin.split('\n');
      expect(liste.single, allOf(contains(acik), contains('yanlış'), isNot(contains('fotoğrafsız'))));

      final ac = await calistir('soru_ac', {'idler': [acik, gizli]});
      expect(ac.metin, contains('Bu kayıt koçtan gizli.'));
      expect(ac.gorseller, hasLength(1));
      expect(ac.gorseller.single.mediaType, 'image/png');
      expect(ac.gorseller.single.blok()['type'], 'image');
      expect((await calistir('soru_guncelle', {'id': gizli, 'neden': 'calculation'})).hata, isTrue);
    });

    test('soru güncelle: neden ve "ne ters gitti" yazılır, deftere geçer', () async {
      final id = await kart();
      final c = await calistir('soru_guncelle', {'id': id, 'neden': 'misreading', 'ne_ters_gitti': 'Değildir kelimesini kaçırmış', 'konu': 'Türev'});
      expect(c.hata, isFalse);
      final k = (await DriftQuestionCardRepository(d).findById(id))!;
      expect((k.reason, k.topicText, k.note, k.reasonNote), (MistakeReason.misreading, 'Türev', 'Ne ters gitti: Değildir kelimesini kaçırmış', null));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'question_cards' AND kaynak = 'claude'").get(), isNotEmpty);
    });

    test('soru etiketi ve test adı: koç açar, listede ve aramada görünür', () async {
      final a = await kart(), b = await kart(ders: 'AYT Fizik');
      for (final id in [a, b]) {
        final c = await calistir('soru_guncelle', {'id': id, 'etiketler': ['işaret tuzağı'], 'test': 'Deneme 4', 'cozum': 'ikinci yol'});
        expect(c.hata, isFalse);
      }
      final liste = (await calistir('soru_listele', {'ara': 'tuzağı'})).metin;
      expect(liste, allOf(contains('etiket: işaret tuzağı'), contains('test: Deneme 4'), contains('Kullanılan etiketler: işaret tuzağı')));
      expect(await y.soruEkleri.testNames(), {a: 'Deneme 4', b: 'Deneme 4'});
      expect((await calistir('soru_ac', {'idler': [a], 'foto': false})).metin, contains('ikinci yol'));
      expect((await d.customSelect('SELECT COUNT(*) AS n FROM tags').getSingle()).read<int>('n'), 1);
    });

    test('ek: yalnız sohbette geçen ve gizli olmayan fotoğraf kaydedilir', () async {
      final kaynak = File('${kok.path}/kamera.jpg')..writeAsBytesSync(pngBayt);
      final ek = await medya.importFile(kaynak.path, bucket: 'koc');
      final sohbet = KocSohbetDeposu(d, clock: () => simdi);

      // Sohbette olmayan ek reddedilir.
      expect((await calistir('ek_soru_kaydet', {'ek': ek, 'ders': 'TYT Matematik', 'durum': 'yanlis'})).hata, isTrue);
      expect((await calistir('ek_soru_kaydet', {'ek': '../kocum.sqlite', 'ders': 'TYT Matematik', 'durum': 'yanlis'})).hata, isTrue);

      final m = await sohbet.ekle(rol: 'ogrenci', metin: 'şu soruyu yapamadım', ekler: [ek]);
      expect((await sohbet.hepsi()).single.ekler, [ek]);
      final c = await calistir('ek_soru_kaydet', {'ek': ek, 'ders': 'TYT Matematik', 'durum': 'yanlis', 'neden': 'wrongMethod', 'ne_ters_gitti': 'Türev yerine limit'});
      expect(c.hata, isFalse, reason: c.metin);
      final kartlar = await d.select(d.questionCards).get();
      expect(kartlar.single.questionImage, startsWith('questions/'));
      expect(kartlar.single.note, 'Ne ters gitti: Türev yerine limit');
      // Ek yerinde kalır (sohbet fotoğrafı silinmez).
      expect(await medya.resolve(ek).exists(), isTrue);

      await KocGizliDeposu(d).ekle('koc_sohbet', m.id);
      expect((await calistir('ek_soru_kaydet', {'ek': ek, 'ders': 'TYT Matematik', 'durum': 'yanlis'})).hata, isTrue);
    });

    test('oturum ve ekran süresi çizelgeye kendiliğinden girer, tekrar okununca kopya olmaz', () async {
      await d.into(d.studySessions).insert(StudySessionsCompanion.insert(id: 'o1', status: 'completed', startedAt: DateTime(2026, 12, 22, 16), endedAt: Value(DateTime(2026, 12, 22, 17, 30))));
      await d.into(d.sessionItems).insert(SessionItemsCompanion.insert(id: 'i1', sessionId: 'o1', label: '345 TYT Mat', pages: const [], sortOrder: 0, subject: const Value('TYT Matematik')));
      await d.into(d.ekranSuresi).insert(EkranSuresiCompanion.insert(
            id: 'e1',
            baslangic: DateTime(2026, 12, 22, 19).millisecondsSinceEpoch ~/ 1000,
            bitis: DateTime(2026, 12, 22, 20).millisecondsSinceEpoch ~/ 1000,
            toplamDk: 25,
            uygulamalar: const Value('[{"ad":"YouTube","dk":20},{"ad":"WhatsApp","dk":5}]'),
            baglam: const Value('etut'),
          ));
      // Gün toplamı bir zaman bloğu değildir: çizelgeye girmez.
      await d.into(d.ekranSuresi).insert(EkranSuresiCompanion.insert(
            id: 'gun:1',
            baslangic: DateTime(2026, 12, 22).millisecondsSinceEpoch ~/ 1000,
            bitis: simdi.millisecondsSinceEpoch ~/ 1000,
            toplamDk: 180,
            baglam: const Value('gun'),
          ));
      final bas = simdi.subtract(const Duration(hours: 48));
      expect(await y.cizelge.kayitlardanDoldur(bas: bas), 2);
      await y.cizelge.kayitlardanDoldur(bas: bas);
      final k = await y.cizelge.cizelge(simdi.subtract(const Duration(hours: 24)), simdi);
      expect(k.map((x) => x.id), ['oturum:o1', 'ekran:e1']);
      expect((k.first.tur, k.first.kaynak, k.first.guven, k.first.ders), (CizelgeTuru.calisma, CizelgeKaynagi.oturum, 3, 'TYT Matematik'));
      expect(k.last.aciklama, 'etütte 25 dk ön planda (YouTube 20 dk, WhatsApp 5 dk)');
      // Telefon bloğu boşluğu kapatmaz.
      expect(cizelgeMetni(gunCizelgesi(gun: simdi, simdi: simdi, bloklar: k), bas: simdi.subtract(const Duration(hours: 24)), son: simdi), 'Bilinmeyen aralıklar (uydurma, uygun anda sor): Pzt 21:00–21:00');
      // Çizelge oturumu kendi kaydından okur; kopyası ikinci satır olmaz.
      final gun = await y.cizelge.gun(simdi);
      expect([for (final s in gun) (s.baslik, s.girdiler.single.metin, s.oturumId)], [('Oturum: TYT Matematik', '345 TYT Mat', 'o1')]);
    });

    test('gizli ders notu aramada çıkmaz, düzenlenemez', () async {
      final notlar = DriftNoteRepository(d);
      Future<void> not(String id, String metin) => notlar.save(StudyNote(id: id, subject: 'TYT Matematik', body: metin, createdAt: simdi, updatedAt: simdi));
      await not('n1', 'Türev kuralları');
      await not('n2', 'Türev gizli not');
      await KocGizliDeposu(d).ekle('study_notes', 'n2');
      final sonuc = await KocAramaDeposu(d).ara('türev', turler: {AraTur.not});
      expect(sonuc.map((p) => p.id), ['n1']);
      expect((await calistir('not_duzenle', {'tablo': 'study_notes', 'id': 'n2', 'metin': 'x'})).hata, isTrue);
      expect((await calistir('not_duzenle', {'tablo': 'study_notes', 'id': 'n1', 'metin': 'Türev kuralları ve örnekler'})).hata, isFalse);
    });

    test('ders notu: ekli fotoğrafla kaydedilir ve okul kaydına bağlanır', () async {
      final kaynak = File('${kok.path}/defter.jpg')..writeAsBytesSync(pngBayt);
      final ek = await medya.importFile(kaynak.path, bucket: 'koc');
      await KocSohbetDeposu(d, clock: () => simdi).ekle(rol: 'ogrenci', metin: '', ekler: [ek]);
      final okulId = await y.cizelge.okulEkle(tarih: simdi, ders: 'TYT Matematik', konu: 'Türev');
      final c = await calistir('not_ekle', {'defter': 'ders_notu', 'ders': 'TYT Matematik', 'baslik': 'Türev', 'ekler': [ek], 'okul_kaydi_id': okulId});
      expect(c.hata, isFalse, reason: c.metin);
      final notId = (await y.cizelge.okul(bas: DateTime(2026, 12, 1))).single.notId;
      final not = (await DriftNoteRepository(d).findById(notId!))!;
      expect(not.photos.single, startsWith('notes/'));

      expect((await calistir('not_ekle', {'defter': 'gunluk', 'ekler': [ek]})).hata, isTrue);
      expect((await calistir('not_ekle', {'defter': 'gunluk', 'metin': 'Etütte telefona çok baktım'})).ozet, 'Günlüğe yazdım');
    });
  });

  test('istek: ek yolu metne yazılır, yalnız son kullanıcı turu eki taşır', () {
    final istek = kocIstekKur(
      gecmis: [
        KocMesaj(id: '1', rol: 'ogrenci', metin: 'eski soru', zaman: DateTime(2026, 12, 22, 10), ekler: const ['koc/a.jpg']),
        KocMesaj(id: '2', rol: 'koc', metin: 'tamam', zaman: DateTime(2026, 12, 22, 10, 1)),
        KocMesaj(id: '3', rol: 'ogrenci', metin: '', zaman: DateTime(2026, 12, 22, 11), ekler: const ['koc/b.jpg']),
      ],
      ozet: 'Ö',
    );
    expect(istek.mesajlar.first.metin, endsWith('</zaman>\neski soru\n[Ekli fotoğraf: koc/a.jpg]'));
    expect(istek.mesajlar.first.ekler, ['koc/a.jpg']);
    expect(istek.mesajlar.last.metin, endsWith('</zaman>\n[Ekli fotoğraf: koc/b.jpg]'));
    expect(istek.mesajlar.last.ekler, ['koc/b.jpg']);
    expect(istek.mesajlar.last.gorseller, isEmpty);
  });
}
