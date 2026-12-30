import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/database_snapshot.dart';
import 'zip_reader.dart';

/// Yedekten geri yükleme. İki adım:
///  1. [geriYuklemeHazirla]: ZIP'teki `kocum.db` denetlenip `geri_yukle/` klasörüne
///     çıkarılır; fotoğraflar medya klasörüne EKLENİR (var olanın üstüne yazılmaz).
///  2. Uygulama yeniden açılınca, veritabanı AÇILMADAN [bekleyenGeriYuklemeyiUygula]:
///     şu anki veritabanı `geri_yukleme_oncesi/<zaman>/` altına TAŞINIR (silinmez),
///     yedekteki yerine konur. Böylece hiçbir veri sessizce kaybolmaz.
const geriYukleKlasoru = 'geri_yukle';
const geriYuklemeOncesiKlasoru = 'geri_yukleme_oncesi';
const _hazirIsareti = 'HAZIR';

/// drift_flutter'ın `driftDatabase(name: 'kocum')` dosyası (belgeler klasöründe).
const veritabaniDosyasi = 'kocum.sqlite';

class GeriYuklemeHatasi implements Exception {
  const GeriYuklemeHatasi(this.mesaj);
  final String mesaj;
  @override
  String toString() => mesaj;
}

/// Hazırlık sonucu: eklenen fotoğraf sayısı ve yedeğin şema sürümü.
typedef GeriYuklemeOzeti = ({int fotograf, int surum});

Future<GeriYuklemeOzeti> geriYuklemeHazirla({required File zip, required Directory belgeler, required Directory medya}) async {
  final r = await ZipFileReader.open(zip);
  try {
    final db = r.find(databaseSnapshotName);
    if (db == null) throw const GeriYuklemeHatasi('Bu ZIP\'te veritabanı yok. "Tüm veriyi dışa aktar" ile alınmış bir yedek seç.');
    final hedefKlasor = Directory(p.join(belgeler.path, geriYukleKlasoru));
    if (await hedefKlasor.exists()) await hedefKlasor.delete(recursive: true);
    await hedefKlasor.create(recursive: true);
    final hedef = File(p.join(hedefKlasor.path, veritabaniDosyasi));
    await r.extractTo(db, hedef);
    final baslik = await hedef.openRead(0, 64).fold<List<int>>([], (a, b) => a..addAll(b));
    final surum = sqliteUserVersion(baslik);
    if (surum == null) {
      await hedefKlasor.delete(recursive: true);
      throw const GeriYuklemeHatasi('Yedekteki veritabanı okunamadı.');
    }
    if (surum > AppDatabase.kSchemaVersion) {
      await hedefKlasor.delete(recursive: true);
      throw const GeriYuklemeHatasi('Bu yedek daha yeni bir Koçum sürümünden. Önce uygulamayı güncelle.');
    }
    var fotograf = 0;
    for (final e in r.entries) {
      if (e.isDirectory || !e.name.startsWith('media/') || !isSafeZipPath(e.name)) continue;
      final f = File(p.join(medya.path, e.name.substring('media/'.length)));
      if (await f.exists()) continue;
      await f.parent.create(recursive: true);
      await r.extractTo(e, f);
      fotograf++;
    }
    await File(p.join(hedefKlasor.path, _hazirIsareti)).writeAsString('$surum');
    return (fotograf: fotograf, surum: surum);
  } finally {
    await r.close();
  }
}

/// Uygulanmayı bekleyen geri yükleme var mı.
Future<bool> geriYuklemeBekliyor(Directory belgeler) => File(p.join(belgeler.path, geriYukleKlasoru, _hazirIsareti)).exists();

/// Açılışta, veritabanı açılmadan çağrılır. Bekleyen geri yükleme varsa uygular; uyguladıysa
/// true. Hata olursa eski veritabanı yerinde kalır (yarım iş geri sarılır).
Future<bool> bekleyenGeriYuklemeyiUygula(Directory belgeler, {DateTime Function() saat = DateTime.now}) async {
  final klasor = Directory(p.join(belgeler.path, geriYukleKlasoru));
  final isaret = File(p.join(klasor.path, _hazirIsareti));
  final yeni = File(p.join(klasor.path, veritabaniDosyasi));
  if (!await isaret.exists() || !await yeni.exists()) return false;
  final t = saat();
  final damga = '${t.year}${_iki(t.month)}${_iki(t.day)}_${_iki(t.hour)}${_iki(t.minute)}${_iki(t.second)}';
  final eskiKlasor = Directory(p.join(belgeler.path, geriYuklemeOncesiKlasoru, damga));
  final tasinan = <(File, File)>[];
  try {
    for (final ek in ['', '-wal', '-shm', '-journal']) {
      final f = File(p.join(belgeler.path, '$veritabaniDosyasi$ek'));
      if (await f.exists()) {
        await eskiKlasor.create(recursive: true);
        final hedef = File(p.join(eskiKlasor.path, '$veritabaniDosyasi$ek'));
        await f.rename(hedef.path);
        tasinan.add((f, hedef));
      }
    }
    await yeni.rename(p.join(belgeler.path, veritabaniDosyasi));
  } catch (_) {
    // Geri sar: eski dosyalar yerine döner; geri yükleme beklemede kalmaz.
    for (final (asil, tasindi) in tasinan.reversed) {
      try {
        if (await tasindi.exists()) await tasindi.rename(asil.path);
      } catch (_) {}
    }
    try {
      await klasor.delete(recursive: true);
    } catch (_) {}
    return false;
  }
  try {
    await klasor.delete(recursive: true);
  } catch (_) {}
  return true;
}

/// Geri yüklenen veritabanındaki, ESKİ kuruluma ait izler silinir: bildirim izni bu kurulumda daha
/// sorulmadı, eski kurulumun beklettiği bildirimler de bu telefonda kurulu değil.
Future<void> geriYuklemeSonrasi(AppDatabase db) async {
  await db.customStatement("DELETE FROM app_meta WHERE meta_key = 'bildirim.izin_soruldu'");
  await db.customStatement("UPDATE koc_bildirimler SET durum = 'iptal' WHERE durum = 'planli'");
}

String _iki(int n) => n.toString().padLeft(2, '0');
