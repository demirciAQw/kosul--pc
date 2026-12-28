import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;

import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_belge_metni.dart';
import '../domain/koc_dosya.dart';
import '../domain/koc_zaman.dart' show zamanTaklitsiz;
import 'koc_belge_okuyucu.dart';

/// Sohbet dosyalarının kaydı (`koc_dosyalar`). Dosyanın kendisi medya klasöründedir.
class KocDosyaDeposu {
  KocDosyaDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  static int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  /// [metinMi]: uzantısı tanınmıyor ama içi düz metin ([metneBenziyor]).
  Future<KocDosya> ekle({required String yol, required String ad, required int boyut, bool metinMi = false}) async {
    final temiz = temizDosyaAdi(ad);
    final t = _clock();
    final addan = dosyaTuru(temiz);
    final tur = addan == KocDosyaTuru.diger && metinMi ? KocDosyaTuru.metin : addan;
    await _db.into(_db.kocDosyalar).insertOnConflictUpdate(
          KocDosyalarCompanion.insert(yol: yol, ad: temiz, tur: tur.name, boyut: boyut, createdAt: _sn(t)),
        );
    return KocDosya(yol: yol, ad: temiz, tur: tur, boyut: boyut, zaman: t);
  }

  static KocDosya _dosya(KocDosyaRow r) => KocDosya(
        yol: r.yol,
        ad: r.ad,
        // Eski sürüm Word/Excel/zip'i "diger" yazmıştı: tür addan yeniden bulunur.
        tur: dosyaTuru(r.ad) == KocDosyaTuru.diger ? KocDosyaTuru.coz(r.tur) : dosyaTuru(r.ad),
        boyut: r.boyut,
        zaman: DateTime.fromMillisecondsSinceEpoch(r.createdAt * 1000),
        rafta: r.rafta,
      );

  Future<KocDosya?> bul(String yol) async {
    final r = await (_db.select(_db.kocDosyalar)..where((d) => d.yol.equals(yol))).getSingleOrNull();
    return r == null ? null : _dosya(r);
  }

  /// Dosyayı "Koçun dosyaları"na koyar. Fotoğrafın kaydı yoktur, burada açılır ([boyut] ile).
  Future<void> rafaKoy(String yol, {required int boyut}) async {
    if (await bul(yol) == null) await ekle(yol: yol, ad: 'Fotoğraf ${yol.split('/').last}', boyut: boyut);
    await (_db.update(_db.kocDosyalar)..where((d) => d.yol.equals(yol))).write(const KocDosyalarCompanion(rafta: Value(true)));
  }

  /// Raftan çıkarır; dosyanın kendisi durur (sohbette ya da bilgi deposunda geçiyor olabilir).
  Future<void> raftanCikar(String yol) =>
      (_db.update(_db.kocDosyalar)..where((d) => d.yol.equals(yol))).write(const KocDosyalarCompanion(rafta: Value(false)));

  Future<void> adlandir(String yol, String ad) =>
      (_db.update(_db.kocDosyalar)..where((d) => d.yol.equals(yol))).write(KocDosyalarCompanion(ad: Value(temizDosyaAdi(ad))));

  Future<Map<String, KocDosya>> hepsi() async => {for (final r in await _db.select(_db.kocDosyalar).get()) r.yol: _dosya(r)};

  Stream<Map<String, KocDosya>> izle() => _db.select(_db.kocDosyalar).watch().map((l) => {for (final r in l) r.yol: _dosya(r)});

  /// Yedeğe girecek bütün sohbet ekleri: kayıtlı dosyalar ve mesajlardaki ek yolları (eski
  /// sürümlerin fotoğrafları kayıtsızdır), proje dosyaları. Gizli mesajların ekleri de dahil: yedek öğrencinindir.
  Future<Set<String>> tumEkYollari() async {
    final yollar = <String>{for (final r in await _db.select(_db.kocDosyalar).get()) r.yol};
    for (final r in await _db.customSelect("SELECT ekler FROM koc_sohbet WHERE ekler != '[]' "
        "UNION ALL SELECT dosyalar AS ekler FROM koc_projeler WHERE dosyalar != '[]'").get()) {
      try {
        final l = jsonDecode(r.read<String>('ekler'));
        if (l is List) yollar.addAll(l.whereType<String>());
      } on FormatException {
        continue;
      }
    }
    return {for (final y in yollar) if (y.startsWith('koc/') && !y.contains('..')) y};
  }
}

/// Görsel başına sınır (Claude 5 MB base64; ham dosya bunun altında kalmalı).
const kocGorselEnBuyukBayt = 3600 * 1024;

/// Saklı bir sohbet dosyasını koça gidecek bloğa çevirir. Okunamayan türde ya da sınırı aşanda
/// null döner ve nedeni [eksik]e yazılır. [ad]: görünen ad (yoksa yolun sonu). [parca]: uzun metnin
/// bölümü. [icYol]: arşivin içindeki dosya.
Future<KocGorsel?> kocEkYukle(File dosya, {required String yol, String? ad, KocDosyaTuru? tur, int parca = 1, String? icYol, required List<String> eksik}) async {
  final gorunen = ad ?? yol.split('/').last;
  final addan = dosyaTuru(ad ?? yol);
  final t = addan == KocDosyaTuru.diger ? (tur ?? addan) : addan;
  if (!await dosya.exists()) {
    eksik.add('$gorunen: dosya bulunamadı');
    return null;
  }
  final boyut = await dosya.length();
  final etiket = 'Ekli dosya: $yol';

  KocGorsel? metinBlogu(String m) {
    if (m.trim().isEmpty) {
      eksik.add('$gorunen: içinde yazı yok (taranmış ya da resimden oluşuyor olabilir)');
      return null;
    }
    final b = metinParcasi(zamanTaklitsiz(m), parca: parca);
    return KocGorsel(
      mediaType: 'text/plain',
      metin: b.toplam == 1
          ? b.metin
          : '(Bölüm ${b.parca}/${b.toplam}${b.parca < b.toplam ? '; devamı için dosya_ac: parca ${b.parca + 1}' : ''})\n${b.metin}',
      etiket: etiket,
      baslik: gorunen,
    );
  }

  try {
    switch (t) {
      case KocDosyaTuru.gorsel:
        final mt = sohbetEkTuru(yol) ?? sohbetEkTuru(gorunen);
        if (mt == null) break;
        if (boyut > kocGorselEnBuyukBayt) {
          eksik.add('$gorunen: fotoğraf çok büyük');
          return null;
        }
        final bayt = await dosya.readAsBytes();
        return KocGorsel(mediaType: gorselTuruBayttan(bayt) ?? mt, base64: base64Encode(bayt), etiket: '$etiket ($gorunen)');
      case KocDosyaTuru.pdf:
        if (boyut > kocPdfEnBuyukBayt) {
          eksik.add('$gorunen: PDF çok büyük (${boyutMetni(boyut)}), yalnız saklandı');
          return null;
        }
        return KocGorsel(mediaType: 'application/pdf', base64: base64Encode(await dosya.readAsBytes()), etiket: etiket, baslik: gorunen);
      case KocDosyaTuru.metin:
        return metinBlogu(await metinDosyasiOku(dosya.path, gorunen));
      case KocDosyaTuru.belge:
        return metinBlogu(await belgeMetniOku(dosya.path, gorunen));
      case KocDosyaTuru.arsiv:
        if (icYol != null) return await _arsivIci(dosya, yol: yol, icYol: icYol, parca: parca, eksik: eksik);
        final l = await arsivListesi(dosya.path);
        return metinBlogu([
          'Arşivde ${l.length} dosya var. Birini açmak için dosya_ac: aynı yol ve ic_yol.',
          for (final e in l.take(300)) '- ${e.ad} · ${boyutMetni(e.boyut)}',
          if (l.length > 300) '…ve ${l.length - 300} dosya daha',
        ].join('\n'));
      case KocDosyaTuru.diger:
        break;
    }
  } on BelgeOkunamadi catch (e) {
    eksik.add('$gorunen: içi okunamadı (${e.mesaj}), yalnız saklandı');
    return null;
  }
  eksik.add('$gorunen: bu türün içeriği okunamıyor, yalnız saklandı');
  return null;
}

/// Arşivin içindeki dosya geçici klasöre açılır, okunur ve silinir. Arşiv içindeki arşiv yalnız
/// listelenir.
Future<KocGorsel?> _arsivIci(File arsiv, {required String yol, required String icYol, required int parca, required List<String> eksik}) async {
  final bayt = await arsivdenOku(arsiv.path, icYol);
  final ad = icYol.split('/').last;
  final klasor = await Directory.systemTemp.createTemp('koc_arsiv');
  try {
    final f = File('${klasor.path}/dosya.${uzantisi(ad).isEmpty ? 'bin' : uzantisi(ad)}');
    await f.writeAsBytes(bayt);
    return await kocEkYukle(f,
        yol: '$yol › $icYol',
        ad: ad,
        tur: metneBenziyor(bayt.take(4096).toList()) ? KocDosyaTuru.metin : null,
        parca: parca,
        eksik: eksik);
  } finally {
    try {
      await klasor.delete(recursive: true);
    } catch (_) {}
  }
}
