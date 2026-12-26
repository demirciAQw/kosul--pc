import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/export/zip_reader.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_dosya.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/tools/data/full_export.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

final simdi = DateTime(2026, 12, 23, 19, 0);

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

void main() {
  group('tür ve ad', () {
    test('uzantıya göre tür; okunur olanlar', () {
      expect(dosyaTuru('Program.JPG'), KocDosyaTuru.gorsel);
      expect(dosyaTuru('deneme karnesi.pdf'), KocDosyaTuru.pdf);
      expect(dosyaTuru('notlar.md'), KocDosyaTuru.metin);
      expect(dosyaTuru('liste.csv'), KocDosyaTuru.metin);
      for (final a in ['ödev.docx', 'tablo.XLSX', 'sunum.pptx', 'yazi.odt', 'kitap.epub']) {
        expect(dosyaTuru(a), KocDosyaTuru.belge, reason: a);
      }
      expect(dosyaTuru('arsiv.zip'), KocDosyaTuru.arsiv);
      expect([KocDosyaTuru.belge.okunur, KocDosyaTuru.arsiv.okunur], [true, true]);
      for (final a in ['eski.doc', 'eski.xls', 'ses.m4a', 'video.mp4', 'uzantisiz']) {
        expect(dosyaTuru(a), KocDosyaTuru.diger, reason: a);
        expect(dosyaTuru(a).okunur, isFalse, reason: a);
      }
    });

    test('ad temizlenir, etiket yalnız saklananı söyler', () {
      expect(temizDosyaAdi('../a/b\\c.txt'), '.._a_b_c.txt');
      expect(temizDosyaAdi('   '), 'dosya');
      final d = KocDosya(yol: 'koc/f1.docx', ad: 'ödev.docx', tur: KocDosyaTuru.diger, boyut: 2048, zaman: simdi);
      expect(d.etiket, '[Ekli dosya: koc/f1.docx · ödev.docx · dosya, 2 KB · içeriği okunamıyor, yalnız saklandı]');
      expect(eklerMetni(['koc/f1.docx', 'koc/eski.jpg'], {'koc/f1.docx': d}), '${d.etiket}\n[Ekli fotoğraf: koc/eski.jpg]');
    });
  });

  group('depo, araçlar ve yedek', () {
    late AppDatabase d;
    late Directory kok;
    late KlasorMedya medya;
    late KocDosyaDeposu depo;
    late KocAracYurutucu y;
    late KocSohbetDeposu sohbet;

    Future<String> dosyaKoy(String ad, List<int> bayt) async {
      final gecici = File('${kok.path}/gecici_$ad');
      await gecici.writeAsBytes(bayt);
      final yol = await medya.importFile(gecici.path, bucket: 'koc');
      await depo.ekle(yol: yol, ad: ad, boyut: bayt.length);
      return yol;
    }

    setUp(() async {
      d = AppDatabase(NativeDatabase.memory());
      kok = await Directory.systemTemp.createTemp('koc_dosya');
      medya = KlasorMedya(kok);
      depo = KocDosyaDeposu(d, clock: () => simdi);
      sohbet = KocSohbetDeposu(d, clock: () => simdi);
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

    test('listele: gizli mesajın dosyası görünmez; okunur ve yalnız saklanan ayrılır', () async {
      final pdf = await dosyaKoy('karne.pdf', utf8.encode('%PDF-1.4 sahte'));
      final docx = await dosyaKoy('ödev.docx', [1, 2, 3]);
      final txt = await dosyaKoy('plan.txt', utf8.encode('Pazartesi: tekrar'));
      final gizliDosya = await dosyaKoy('gizli.pdf', utf8.encode('%PDF gizli'));
      await sohbet.ekle(rol: 'ogrenci', metin: 'dosyalar', ekler: [pdf, docx, txt]);
      final g = await sohbet.ekle(rol: 'ogrenci', metin: 'bunu görme', ekler: [gizliDosya]);
      await KocGizliDeposu(d, clock: () => simdi).ekle('koc_sohbet', g.id);

      final c = await calistir('dosya_listele', {});
      final l = (jsonDecode(c.metin) as List).cast<Map<String, dynamic>>();
      expect(l.map((e) => e['ad']).toSet(), {'karne.pdf', 'ödev.docx', 'plan.txt'});
      expect({for (final e in l) e['ad']: e['okunur']}, {'karne.pdf': true, 'ödev.docx': true, 'plan.txt': true});
      final sadecePdf = (jsonDecode((await calistir('dosya_listele', {'tur': 'pdf'})).metin) as List);
      expect(sadecePdf.single['ad'], 'karne.pdf');
      final arama = (jsonDecode((await calistir('dosya_listele', {'ara': 'ÖDEV'.toLowerCase()})).metin) as List);
      expect(arama.single['ad'], 'ödev.docx');
    });

    test('aç: PDF belge bloğu, metin içerik, bozuk Word yalnız saklı; sohbette olmayan açılmaz', () async {
      final pdf = await dosyaKoy('karne.pdf', utf8.encode('%PDF-1.4 sahte'));
      final docx = await dosyaKoy('ödev.docx', [1, 2, 3]);
      final txt = await dosyaKoy('plan.txt', utf8.encode('Pazartesi: tekrar'));
      final sohbetteYok = await dosyaKoy('baska.pdf', utf8.encode('%PDF'));
      await sohbet.ekle(rol: 'ogrenci', metin: '', ekler: [pdf, docx, txt]);

      final p = await calistir('dosya_ac', {'yol': pdf});
      expect(p.hata, isFalse);
      final blok = p.gorseller.single.blok();
      expect(blok['type'], 'document');
      expect((blok['source'] as Map)['media_type'], 'application/pdf');
      expect(blok['title'], 'karne.pdf');

      final t = await calistir('dosya_ac', {'yol': txt});
      expect(t.metin, contains('Pazartesi: tekrar'));
      expect(t.gorseller, isEmpty);

      final w = await calistir('dosya_ac', {'yol': docx});
      expect(w.metin, contains('yalnız saklandı'));
      expect(w.gorseller, isEmpty);

      final yok = await calistir('dosya_ac', {'yol': sohbetteYok});
      expect(yok.hata, isTrue);
    });

    test('yedek: sohbet dosyaları (kayıtlı ve eski fotoğraflar) ZIP\'e girer', () async {
      final docx = await dosyaKoy('ödev.docx', [9, 9, 9]);
      final eskiFoto = 'koc/2026/12/eski.jpg';
      await medya.resolve(eskiFoto).create(recursive: true);
      await medya.resolve(eskiFoto).writeAsBytes([1, 2]);
      await sohbet.ekle(rol: 'ogrenci', metin: 'foto', ekler: [eskiFoto]);
      final yollar = await depo.tumEkYollari();
      expect(yollar, {docx, eskiFoto});

      final zip = await buildFullExportZip(data: const {}, cards: const [], notes: const [], media: medya, ekYollari: yollar);
      expect(zip.photos, 2);
      final f = File('${kok.path}/yedek.zip');
      await f.writeAsBytes(zip.bytes);
      final r = await ZipFileReader.open(f);
      addTearDown(r.close);
      expect(r.entries.map((e) => e.name), containsAll(['media/$docx', 'media/$eskiFoto']));
    });
  });

  test('istek: son turdaki PDF ve metin belge bloğu olarak gider', () {
    final m = ClaudeCoachModel(client: ClaudeClient(), anahtar: () async => const ApiKey('sk-ant-x'));
    final r = m.istekKur(
      const ApiKey('sk-ant-x'),
      const KocIstek(kurallar: 'K', degisken: 'D', mesajlar: [
        KocTur('user', 'şunlara bak', gorseller: [
          KocGorsel(mediaType: 'application/pdf', base64: 'JVBERg==', etiket: 'Ekli dosya: koc/a.pdf', baslik: 'karne.pdf'),
          KocGorsel(mediaType: 'text/plain', metin: 'liste', etiket: 'Ekli dosya: koc/b.txt', baslik: 'b.txt'),
        ]),
      ]),
    );
    final icerik = ((jsonDecode(r.body) as Map)['messages'] as List).first['content'] as List;
    expect(icerik.map((b) => b['type']), ['text', 'document', 'text', 'document', 'text']);
    expect(icerik[1]['source'], {'type': 'base64', 'media_type': 'application/pdf', 'data': 'JVBERg=='});
    expect(icerik[3]['source'], {'type': 'text', 'media_type': 'text/plain', 'data': 'liste'});
  });
}
