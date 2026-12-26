import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/export/zip_reader.dart';
import 'package:kocum/core/export/zip_writer.dart';
import 'package:kocum/features/koc/data/koc_belge_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/domain/koc_belge_metni.dart';
import 'package:kocum/features/koc/domain/koc_dosya.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('koc_belge'));
  tearDown(() => dir.deleteSync(recursive: true));

  File zipYaz(String ad, Map<String, String> parcalar) {
    final z = ZipWriter();
    parcalar.forEach(z.addText);
    return File('${dir.path}/$ad')..writeAsBytesSync(z.finish());
  }

  Future<String> oku(String ad, Map<String, String> p) => belgeMetniOku(zipYaz(ad, p).path, ad);

  test('Word: başlık, madde, tablo, sekme, formül; silinen ve kopya metin alınmaz', () async {
    final m = await oku('ödev.docx', {
      'word/document.xml': '<?xml version="1.0"?><w:document xmlns:w="x"><w:body>'
          '<w:p><w:pPr><w:pStyle w:val="Balk1"/></w:pPr><w:r><w:t>Türev &amp; İntegral</w:t></w:r></w:p>'
          '<w:p><w:r><w:t xml:space="preserve">Birinci </w:t></w:r><w:r><w:t>satır</w:t><w:br/><w:t>ikinci</w:t></w:r><w:del><w:r><w:delText>SİLİNEN</w:delText></w:r></w:del></w:p>'
          '<w:p><w:pPr><w:numPr/></w:pPr><w:r><w:t>madde</w:t></w:r></w:p>'
          '<w:p><m:oMath><m:r><m:t>x²</m:t></m:r></m:oMath></w:p>'
          '<mc:AlternateContent><mc:Choice><w:p><w:r><w:t>kutu</w:t></w:r></w:p></mc:Choice><mc:Fallback><w:p><w:r><w:t>KOPYA</w:t></w:r></w:p></mc:Fallback></mc:AlternateContent>'
          '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Ders</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Net</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
          '</w:body></w:document>',
      'word/footnotes.xml': '<w:footnotes><w:footnote><w:p><w:r><w:t>not bir</w:t></w:r></w:p></w:footnote></w:footnotes>',
    });
    expect(m, '# Türev & İntegral\nBirinci satır\nikinci\n- madde\nx²\nkutu\nDers | Net |\n\nDipnotlar:\nnot bir');
  });

  test('Excel: sayfalar, ortak metin, tarih, saat, yüzde, boş hücre ve ön ekli XML', () async {
    final m = await oku('netler.xlsx', {
      'xl/workbook.xml': '<x:workbook xmlns:x="a"><x:sheets><x:sheet name="Denemeler" sheetId="1" r:id="rId1"/><x:sheet name="Gizli" state="hidden" r:id="rId2"/></x:sheets></x:workbook>',
      'xl/_rels/workbook.xml.rels': '<Relationships><Relationship Id="rId1" Type="t/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="t/worksheet" Target="/xl/worksheets/sheet2.xml"/></Relationships>',
      'xl/sharedStrings.xml': '<sst><si><t>Tarih</t></si><si><r><t>Mat</t></r><r><t>ematik</t></r><rPh><t>OKUNUŞ</t></rPh></si></sst>',
      'xl/styles.xml': '<styleSheet><numFmts><numFmt numFmtId="164" formatCode="dd\\.mm\\.yyyy"/><numFmt numFmtId="165" formatCode="[h]:mm"/></numFmts><cellStyleXfs><xf numFmtId="9"/></cellStyleXfs>'
          '<cellXfs><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="20"/><xf numFmtId="9"/><xf numFmtId="165"/></cellXfs></styleSheet>',
      'xl/worksheets/sheet1.xml': '<x:worksheet><x:sheetData>'
          '<x:row r="1"><x:c r="A1" t="s"><x:v>0</x:v></x:c><x:c r="C1" t="s"><x:v>1</x:v></x:c></x:row>'
          '<x:row r="2"><x:c r="A2" s="1"><x:v>46382</x:v></x:c><x:c r="B2" s="2"><x:v>0.59375</x:v></x:c><x:c r="C2"><x:v>27.75</x:v></x:c><x:c r="D2" s="3"><x:v>0.35</x:v></x:c>'
          '<x:c r="E2" s="4"><x:v>1.25</x:v></x:c><x:c r="F2" t="b"><x:v>1</x:v></x:c><x:c r="G2" t="inlineStr"><x:is><x:t>iç</x:t></x:is></x:c></x:row>'
          '</x:sheetData></x:worksheet>',
      'xl/worksheets/sheet2.xml': '<worksheet><sheetData><row><c><v>0.30000000000000004</v></c></row></sheetData></worksheet>',
    });
    expect(m, '### Sayfa: Denemeler\nTarih |  | Matematik\n2026-12-26 | 14:15 | 27.75 | %35 | 30:00 | DOĞRU | iç\n\n### Sayfa: Gizli (gizli)\n0.3');
  });

  test('Excel biçimleri', () {
    expect(excelBicimi(0, null), ExcelBicimi.duz);
    expect(excelBicimi(14, null), ExcelBicimi.tarih);
    expect(excelBicimi(22, null), ExcelBicimi.tarihSaat);
    expect(excelBicimi(170, r'[$-41F]d mmmm yyyy;@'), ExcelBicimi.tarih);
    expect(excelBicimi(171, r'#,##0.00 "adet"'), ExcelBicimi.duz);
    expect(excelBicimi(172, r'[Red]0.0'), ExcelBicimi.duz);
    expect(excelBicimi(173, 'hh:mm'), ExcelBicimi.saat);
    expect(excelSayisi('46382.5', ExcelBicimi.tarihSaat), '2026-12-26 12:00');
    expect(excelSayisi('1', ExcelBicimi.tarih), '1900-01-01');
    expect(excelSayisi('metin', ExcelBicimi.duz), 'metin');
    expect([excelSutunu('A1'), excelSutunu('Z9'), excelSutunu('AA10')], [0, 25, 26]);
  });

  test('PowerPoint: slayt sırası sunumdan, konuşmacı notu var, slayt numarası yok', () async {
    final m = await oku('sunum.pptx', {
      'ppt/presentation.xml': '<p:presentation><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId1"/></p:sldIdLst></p:presentation>',
      'ppt/_rels/presentation.xml.rels': '<Relationships><Relationship Id="rId1" Type="x/slide" Target="slides/slide1.xml"/><Relationship Id="rId2" Type="x/slide" Target="slides/slide2.xml"/></Relationships>',
      'ppt/slides/slide1.xml': '<p:sld><a:p><a:r><a:t>İkinci sıradaki</a:t></a:r></a:p></p:sld>',
      'ppt/slides/slide2.xml': '<p:sld><a:p><a:r><a:t>Hücre</a:t></a:r></a:p><a:p><a:fld type="slidenum"><a:t>7</a:t></a:fld></a:p></p:sld>',
      'ppt/slides/_rels/slide2.xml.rels': '<Relationships><Relationship Id="a" Type="x/notesSlide" Target="../notesSlides/notesSlide1.xml"/></Relationships>',
      'ppt/notesSlides/notesSlide1.xml': '<p:notes><a:p><a:r><a:t>burada dur</a:t></a:r></a:p></p:notes>',
    });
    expect(m, '### Slayt 1\nHücre\nKonuşmacı notu: burada dur\n\n### Slayt 2\nİkinci sıradaki');
  });

  test('OpenDocument ve EPUB', () async {
    expect(
        await oku('yazi.odt', {
          'content.xml': '<office:document-content><text:tracked-changes><text:p>ESKİ</text:p></text:tracked-changes><text:h text:outline-level="2">Konu</text:h>'
              '<text:p>a<text:s text:c="3"/>b<text:line-break/>c</text:p></office:document-content>',
        }),
        '## Konu\na   b\nc');
    expect(
        await oku('t.ods', {
          'content.xml': '<table:table table:name="S1"><table:table-row><table:table-cell><text:p>x</text:p></table:table-cell><table:table-cell table:number-columns-repeated="2"/>'
              '<table:table-cell><text:p>y</text:p></table:table-cell><table:table-cell table:number-columns-repeated="16000"/></table:table-row></table:table>',
        }),
        '### S1\nx |  |  | y');
    expect(
        await oku('k.epub', {
          'META-INF/container.xml': '<container><rootfiles><rootfile full-path="OEBPS/k.opf"/></rootfiles></container>',
          'OEBPS/k.opf': '<package><manifest><item id="b" href="b%201.xhtml"/><item id="a" href="a.xhtml"/></manifest><spine><itemref idref="a"/><itemref idref="b"/></spine></package>',
          'OEBPS/a.xhtml': '<html><head><style>p{}</style></head><body><h1>Bir</h1><p>ilk &ccedil;</p></body></html>',
          'OEBPS/b 1.xhtml': '<html><body><p>son</p></body></html>',
        }),
        '# Bir\n\nilk ç\n\nson');
  });

  test('bozuk belge ve şişirilmiş arşiv çökmez, neden söyler', () async {
    final f = File('${dir.path}/bozuk.docx')..writeAsBytesSync([1, 2, 3]);
    await expectLater(belgeMetniOku(f.path, 'bozuk.docx'), throwsA(isA<BelgeOkunamadi>()));
    await expectLater(oku('eksik.docx', {'baska.xml': '<a/>'}), throwsA(isA<BelgeOkunamadi>()));
    final eksik = <String>[];
    expect(await kocEkYukle(f, yol: 'koc/f.docx', ad: 'bozuk.docx', eksik: eksik), isNull);
    expect(eksik.single, allOf(contains('bozuk.docx'), contains('yalnız saklandı')));

    // 5 MB sıfır: birkaç KB'a sıkışır; sınır 1 MB iken açılmaz, başlıktaki boyut yalan olsa da durur.
    final ham = ZLibEncoder(raw: true).convert(List.filled(5 * 1024 * 1024, 0));
    final z = await ZipFileReader.open(zipYaz('b.zip', {'a': 'x'}));
    addTearDown(z.close);
    expect(() async => z.read(z.entries.single, enCok: 0), throwsA(isA<ZipFormatException>()));
    expect(ham.length, lessThan(20000));
  });

  test('zip: liste güvenli yolları gösterir; içindeki dosya açılır; arşiv dışına çıkılmaz', () async {
    final f = zipYaz('ödevler.zip', {'fizik/not.txt': 'kuvvet = kütle · ivme', '__MACOSX/x': 'y', '../kac.txt': 'kötü', 'bilinmeyen.abc': 'düz yazı'});
    final eksik = <String>[];
    final l = await kocEkYukle(f, yol: 'koc/a.zip', ad: 'ödevler.zip', eksik: eksik);
    expect(l!.metin, allOf(contains('fizik/not.txt'), isNot(contains('__MACOSX')), isNot(contains('kac.txt')), contains('ic_yol')));
    final ic = await kocEkYukle(f, yol: 'koc/a.zip', ad: 'ödevler.zip', icYol: 'fizik/not.txt', eksik: eksik);
    expect(ic!.metin, 'kuvvet = kütle · ivme');
    expect(ic.baslik, 'not.txt');
    expect((await kocEkYukle(f, yol: 'koc/a.zip', ad: 'ödevler.zip', icYol: 'bilinmeyen.abc', eksik: eksik))!.metin, 'düz yazı');
    expect(eksik, isEmpty);
    for (final kotu in ['../kac.txt', '/etc/passwd', 'yok.txt']) {
      expect(await kocEkYukle(f, yol: 'koc/a.zip', ad: 'ödevler.zip', icYol: kotu, eksik: eksik), isNull, reason: kotu);
    }
    expect(eksik, hasLength(3));
  });

  test('karakter kodlaması: UTF-8, UTF-16 ve eski Türkçe Windows', () {
    expect(metinCoz(utf8.encode('şğıİ')), 'şğıİ');
    expect(metinCoz([0xEF, 0xBB, 0xBF, ...utf8.encode('ç')]), 'ç');
    expect(metinCoz([0xFF, 0xFE, 0x5F, 0x01]), 'ş');
    expect(metinCoz([0xFE, 0xF0, 0xFD, 0xDD, 0x20, 0x96]), 'şğıİ –');
    expect(metneBenziyor(utf8.encode('düz yazı\n')), isTrue);
    expect(metneBenziyor(utf8.encode('çççç').sublist(0, 7)), isTrue); // kesik son karakter
    expect(metneBenziyor([0x50, 0x4B, 3, 4, 0, 0]), isFalse);
    expect(metneBenziyor(const []), isFalse);
  });

  test('web sayfası ve RTF düz yazıya iner', () {
    expect(htmlMetni('<html><head><title>Konu</title><script>var a="<p>x</p>";</script></head><body><h2>Başlık</h2><p>bir<br>iki</p><ul><li>a</li><li>b</li></ul>'
        '<table><tr><td>1</td><td>2</td></tr></table></body></html>'), 'Konu\n\n## Başlık\n\nbir\niki\n\n- a\n- b\n\n1 | 2 |');
    expect(rtfMetni(r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}{\*\generator x;}\f0 T\'fcrev \b kal\u305?n\b0\par ikinci\tab x \{a\}}"), 'Türev kalın\nikinci\tx {a}');
  });

  test('kapanmayan betik etiketleri süreyi katlamaz, sonraki yazı okunur', () {
    final sure = Stopwatch()..start();
    final m = htmlMetni('<style>a{}</style><p>önce</p>${'<script' * 40000}><p>sonra</p>');
    expect(m, startsWith('önce'));
    expect(sure.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('büyük metin dosyası: baştan okunur, kesildiği söylenir, Türkçe bozulmaz', () async {
    final f = File('${dir.path}/dev.txt')..writeAsStringSync('çğış\n' * 2200000);
    final m = await metinDosyasiOku(f.path, 'dev.txt');
    expect(m, startsWith('çğış\nçğış'));
    expect(m, endsWith('gerisi okunmadı)'));
    expect(m.length, lessThan(belgeMetinSiniri + 100));
  });

  test('uzun metin parçalanır: hiçbir karakter kaybolmaz, parça sınırı satır sonunda', () {
    final m = [for (var i = 0; i < 5000; i++) 'satır $i'].join('\n');
    final ilk = metinParcasi(m, boy: 10000);
    final hepsi = [for (var i = 1; i <= ilk.toplam; i++) metinParcasi(m, parca: i, boy: 10000).metin];
    expect(ilk.toplam, greaterThan(3));
    expect(hepsi.join(), m);
    expect(hepsi.first, endsWith('\n'));
    expect(metinParcasi(m, parca: 99, boy: 10000).parca, ilk.toplam);
    expect(metinParcasi('kısa').toplam, 1);
  });

  test('uzun metin dosyası bölümünü ve devamını söyler', () async {
    final f = File('${dir.path}/uzun.txt')..writeAsStringSync('satır\n' * 15000);
    final b = await kocEkYukle(f, yol: 'koc/u.txt', eksik: []);
    expect(b!.metin, startsWith('(Bölüm 1/2; devamı için dosya_ac: parca 2)\n'));
    final son = await kocEkYukle(f, yol: 'koc/u.txt', parca: 2, eksik: []);
    expect(son!.metin, startsWith('(Bölüm 2/2)\n'));
  });
}
