import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/media/media_storage.dart';
import '../data/koc_dosya_deposu.dart' show KocDosyaDeposu, kocGorselEnBuyukBayt;
import '../domain/coach_model.dart' show sohbetEkTuru;
import '../domain/exif_yonu.dart';
import '../domain/koc_belge_metni.dart' show metneBenziyor;
import '../domain/koc_dosya.dart';
import '../koc_providers.dart';

/// Claude fotoğrafı uzun kenarı 1568 pikseli aşınca zaten küçültür; daha büyüğü yalnız
/// yüklemeyi yavaşlatır. Ders programındaki küçük yazı bu boyutta okunur.
const double kocFotoKenar = 1568;

/// Bir mesajdaki en çok ek.
const kocEnCokEk = 10;

enum KocEkKaynagi { kamera, galeri, dosya }

/// "+" menüsü. [kamera] false: yalnız galeri ve dosya (proje dosyaları).
Future<KocEkKaynagi?> kocEkKaynagiSec(BuildContext context) => showModalBottomSheet<KocEkKaynagi>(
      context: context,
      showDragHandle: true,
      builder: (c) {
        Widget dugme(String anahtar, IconData simge, String ad, KocEkKaynagi k) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  color: Theme.of(c).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: Key(anahtar),
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(c, k),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(children: [Icon(simge, size: 26), const SizedBox(height: 6), Text(ad)]),
                    ),
                  ),
                ),
              ),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                dugme('koc-ek-kamera', Icons.photo_camera_outlined, 'Kamera', KocEkKaynagi.kamera),
                dugme('koc-ek-galeri', Icons.photo_library_outlined, 'Fotoğraflar', KocEkKaynagi.galeri),
                dugme('koc-ek-dosya', Icons.attach_file_rounded, 'Dosyalar', KocEkKaynagi.dosya),
              ]),
              const SizedBox(height: 12),
              Text(
                'Koç fotoğraf, PDF, Word, Excel, PowerPoint, metin ve zip dosyalarını okur. Ses, video ve öbürleri saklanır.',
                textAlign: TextAlign.center,
                style: Theme.of(c).textTheme.bodySmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant),
              ),
            ]),
          ),
        );
      },
    );

/// Seçilen fotoğraf ve dosyaları kalıcı depoya (`koc/`) alır; göreli yollarını döner. Eklenemeyenler
/// [uyari] ile söylenir.
Future<List<String>> kocEkAl(WidgetRef ref, KocEkKaynagi kaynak, {required void Function(String) uyari, int enCok = kocEnCokEk}) async {
  final medya = ref.read(mediaStorageProvider);
  final depo = ref.read(kocDosyaDeposuProvider);
  final yollar = <String>[];
  if (kaynak != KocEkKaynagi.dosya) {
    final secici = ImagePicker();
    // Küçültme seçicide yapılır; soru ve defter yazısı okunur kalır.
    final secilen = kaynak == KocEkKaynagi.kamera
        ? [await secici.pickImage(source: ImageSource.camera, maxWidth: kocFotoKenar, maxHeight: kocFotoKenar, imageQuality: 80, requestFullMetadata: false)]
        : await secici.pickMultiImage(maxWidth: kocFotoKenar, maxHeight: kocFotoKenar, imageQuality: 80, requestFullMetadata: false);
    for (final f in secilen.nonNulls.take(enCok)) {
      final yol = await _fotografAl(medya, f.path);
      await medya.discardTemp(f.path);
      yol == null ? uyari('Bir fotoğrafın biçimi desteklenmiyor.') : yollar.add(yol);
    }
    if (secilen.length > enCok) uyari('Bir mesaja en çok $kocEnCokEk ek konur.');
    return yollar;
  }
  final secim = await FilePicker.platform.pickFiles(allowMultiple: true);
  if (secim == null) return yollar;
  final buyuk = <String>[];
  for (final f in secim.files) {
    final yolu = f.path;
    if (yolu == null) continue;
    if (yollar.length >= enCok) {
      uyari('Bir kerede en çok $enCok dosya eklenir.');
      break;
    }
    if (f.size > kocDosyaEnBuyukBayt) {
      buyuk.add(f.name);
      continue;
    }
    yollar.add(await _dosyaAl(medya, depo, yolu, f.name, f.size));
    await medya.discardTemp(yolu);
  }
  if (buyuk.isNotEmpty) uyari('${buyuk.join(', ')}: ${boyutMetni(kocDosyaEnBuyukBayt)} sınırını aşıyor, eklenmedi.');
  return yollar;
}

/// iPhone ve yeni telefonların fotoğraf biçimleri: Claude okumaz, JPEG'e çevrilir.
const _cevrilen = {'heic', 'heif', 'bmp', 'avif', 'tif', 'tiff'};

Future<String?> _jpegYap(String yol) async {
  final hedef = '${Directory.systemTemp.path}/koc_kucuk_${DateTime.now().microsecondsSinceEpoch}.jpg';
  try {
    final k = await FlutterImageCompress.compressAndGetFile(yol, hedef,
        quality: 82, minWidth: kocFotoKenar.round(), minHeight: kocFotoKenar.round(), format: CompressFormat.jpeg);
    return k?.path;
  } catch (_) {
    return null;
  }
}

Future<void> _sil(String? yol) async {
  if (yol == null) return;
  try {
    await File(yol).delete();
  } catch (_) {}
}

/// JPEG'in EXIF yönü 1'den farklı mı (yan çekilmiş): piksel düzeni ile görünen düzen ayrıdır.
Future<bool> _yanCekilmis(String yol) async {
  final f = await File(yol).open();
  try {
    return exifYonu(await f.read(64 * 1024)) > 1;
  } finally {
    await f.close();
  }
}

Future<String?> _fotografAl(MediaStorage medya, String yol) async {
  // Yan çekilen fotoğraf düzeltilip saklanır: koçun verdiği kutu ile telefonun kestiği yer tutsun.
  if (sohbetEkTuru(yol) != null && !await _yanCekilmis(yol)) return medya.importFile(yol, bucket: 'koc');
  final j = await _jpegYap(yol);
  if (j == null) return null;
  final sonuc = await medya.importFile(j, bucket: 'koc');
  await _sil(j);
  return sonuc;
}

/// Her türden dosya: kalıcı depoya kopyalanır, adı ve türü `koc_dosyalar`a yazılır. Büyük ya da
/// okunmayan biçimdeki fotoğraf JPEG olur; öbürleri olduğu gibi saklanır.
Future<String> _dosyaAl(MediaStorage medya, KocDosyaDeposu depo, String yol, String ad, int boyut) async {
  final u = uzantisi(ad);
  String? gecici;
  if (_cevrilen.contains(u) || ((u == 'jpg' || u == 'jpeg') && await _yanCekilmis(yol)) || (dosyaTuru(ad) == KocDosyaTuru.gorsel && u != 'gif' && boyut > kocGorselEnBuyukBayt)) gecici = await _jpegYap(yol);
  final saklanan = await medya.importFile(gecici ?? yol, bucket: 'koc');
  await _sil(gecici);
  final dosya = medya.resolve(saklanan);
  var metin = false;
  if (dosyaTuru(ad) == KocDosyaTuru.diger && gecici == null) {
    final raf = await dosya.open();
    metin = metneBenziyor(await raf.read(4096));
    await raf.close();
  }
  await depo.ekle(
    yol: saklanan,
    ad: gecici == null ? ad : '${ad.replaceAll(RegExp(r'\.[^.]*$'), '')}.jpg',
    boyut: await dosya.length(),
    metinMi: metin,
  );
  return saklanan;
}

/// Medya deposundaki bir ek: fotoğrafın küçük resmi ya da dosya kartı.
class KocEkResmi extends ConsumerWidget {
  const KocEkResmi({super.key, required this.yol, this.boyut = 68, this.dokunulur = true});
  final String yol;
  final double boyut;
  final bool dokunulur;

  static IconData simge(KocDosyaTuru t, String ad) => switch (t) {
        KocDosyaTuru.gorsel => Icons.image_outlined,
        KocDosyaTuru.pdf => Icons.picture_as_pdf_outlined,
        KocDosyaTuru.metin => Icons.description_outlined,
        KocDosyaTuru.belge => switch (uzantisi(ad)) {
            'xlsx' || 'xlsm' || 'xltx' || 'ods' => Icons.table_chart_outlined,
            'pptx' || 'pptm' || 'ppsx' || 'odp' => Icons.slideshow_outlined,
            'epub' => Icons.menu_book_outlined,
            _ => Icons.article_outlined,
          },
        KocDosyaTuru.arsiv => Icons.folder_zip_outlined,
        KocDosyaTuru.diger => Icons.insert_drive_file_outlined,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (sohbetEkTuru(yol) == null) {
      final bilgi = ref.watch(kocDosyalarProvider).value?[yol];
      final ad = bilgi?.ad ?? yol.split('/').last;
      final tur = bilgi?.tur ?? dosyaTuru(yol);
      return Container(
        key: Key('koc-dosya-$yol'),
        width: 200,
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: cs.outlineVariant)),
        child: Row(children: [
          Icon(simge(tur, ad), color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge?.copyWith(color: cs.onSurface)),
              Text(
                [
                  uzantisi(ad).isEmpty ? tur.ad : uzantisi(ad).toUpperCase(),
                  if (bilgi != null) boyutMetni(bilgi.boyut),
                  if (!tur.okunur) 'yalnız saklanır',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ]),
          ),
        ]),
      );
    }
    final dosya = ref.watch(mediaStorageProvider).resolve(yol);
    final resim = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.file(
        dosya,
        width: boyut,
        height: boyut,
        fit: BoxFit.cover,
        cacheWidth: (boyut * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => Container(width: boyut, height: boyut, color: cs.surfaceContainerHighest, child: const Icon(Icons.broken_image_outlined)),
      ),
    );
    if (!dokunulur) return resim;
    return GestureDetector(
      key: Key('koc-foto-$yol'),
      onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _TamEkranFoto(dosya))),
      child: resim,
    );
  }
}

class _TamEkranFoto extends StatelessWidget {
  const _TamEkranFoto(this.dosya);
  final File dosya;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(
          child: InteractiveViewer(
            maxScale: 6,
            child: Image.file(dosya, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)),
          ),
        ),
      );
}
