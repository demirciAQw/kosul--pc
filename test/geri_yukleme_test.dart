import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/database/database_snapshot.dart';
import 'package:kocum/core/export/geri_yukleme.dart';
import 'package:kocum/core/export/zip_writer.dart';

Uint8List sqliteBasligi(int surum) {
  final b = Uint8List(100);
  const magic = 'SQLite format 3\u0000';
  for (var i = 0; i < magic.length; i++) {
    b[i] = magic.codeUnitAt(i);
  }
  b[60] = (surum >> 24) & 0xff;
  b[61] = (surum >> 16) & 0xff;
  b[62] = (surum >> 8) & 0xff;
  b[63] = surum & 0xff;
  return b;
}

void main() {
  late Directory kok, belgeler, medya;
  setUp(() async {
    kok = await Directory.systemTemp.createTemp('geri_yukle');
    belgeler = await Directory('${kok.path}/belgeler').create();
    medya = await Directory('${kok.path}/belgeler/media').create();
  });
  tearDown(() => kok.delete(recursive: true));

  Future<File> zip(Map<String, List<int>> dosyalar) async {
    final z = ZipWriter();
    for (final e in dosyalar.entries) {
      z.add(e.key, e.value);
    }
    return File('${kok.path}/yedek.zip')..writeAsBytesSync(z.finish());
  }

  test('hazırla + uygula: eski veritabanı silinmez, taşınır; fotoğraf eklenir, var olan ezilmez', () async {
    File('${belgeler.path}/kocum.sqlite').writeAsStringSync('ESKI');
    File('${belgeler.path}/kocum.sqlite-wal').writeAsStringSync('ESKIWAL');
    File('${medya.path}/q/var.webp')
      ..createSync(recursive: true)
      ..writeAsStringSync('YERELDE');
    final z = await zip({
      databaseSnapshotName: sqliteBasligi(AppDatabase.kSchemaVersion),
      'media/q/var.webp': [1, 2, 3],
      'media/q/yeni.webp': [4, 5],
      'media/../kacak.webp': [6],
    });
    final ozet = await geriYuklemeHazirla(zip: z, belgeler: belgeler, medya: medya);
    expect(ozet.fotograf, 1);
    expect(File('${medya.path}/q/var.webp').readAsStringSync(), 'YERELDE');
    expect(File('${medya.path}/q/yeni.webp').existsSync(), isTrue);
    expect(File('${belgeler.path}/kacak.webp').existsSync(), isFalse);
    expect(File('${belgeler.path}/kocum.sqlite').readAsStringSync(), 'ESKI'); // henüz uygulanmadı

    final oldu = await bekleyenGeriYuklemeyiUygula(belgeler, saat: () => DateTime(2026, 12, 22, 13, 5, 9));
    expect(oldu, isTrue);
    expect(File('${belgeler.path}/kocum.sqlite').readAsBytesSync().sublist(0, 6), 'SQLite'.codeUnits);
    expect(File('${belgeler.path}/kocum.sqlite-wal').existsSync(), isFalse);
    expect(File('${belgeler.path}/geri_yukleme_oncesi/20261222_130509/kocum.sqlite').readAsStringSync(), 'ESKI');
    expect(File('${belgeler.path}/geri_yukleme_oncesi/20261222_130509/kocum.sqlite-wal').readAsStringSync(), 'ESKIWAL');
    expect(Directory('${belgeler.path}/geri_yukle').existsSync(), isFalse);
    expect(await bekleyenGeriYuklemeyiUygula(belgeler), isFalse);
  });

  test('veritabanısız ya da daha yeni sürümlü yedek reddedilir, hiçbir şey değişmez', () async {
    File('${belgeler.path}/kocum.sqlite').writeAsStringSync('ESKI');
    await expectLater(
      geriYuklemeHazirla(zip: await zip({'kocum_yedek.json': [123]}), belgeler: belgeler, medya: medya),
      throwsA(isA<GeriYuklemeHatasi>()),
    );
    await expectLater(
      geriYuklemeHazirla(zip: await zip({databaseSnapshotName: sqliteBasligi(AppDatabase.kSchemaVersion + 1)}), belgeler: belgeler, medya: medya),
      throwsA(isA<GeriYuklemeHatasi>()),
    );
    expect(await bekleyenGeriYuklemeyiUygula(belgeler), isFalse);
    expect(File('${belgeler.path}/kocum.sqlite').readAsStringSync(), 'ESKI');
  });
}
