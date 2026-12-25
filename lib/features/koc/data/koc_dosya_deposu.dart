import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_dosya.dart';

/// Sohbet dosyalarının kaydı (`koc_dosyalar`). Dosyanın kendisi medya klasöründedir.
class KocDosyaDeposu {
  KocDosyaDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  static int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  Future<KocDosya> ekle({required String yol, required String ad, required int boyut}) async {
    final temiz = temizDosyaAdi(ad);
    final t = _clock();
    await _db.into(_db.kocDosyalar).insertOnConflictUpdate(
          KocDosyalarCompanion.insert(yol: yol, ad: temiz, tur: dosyaTuru(temiz).name, boyut: boyut, createdAt: _sn(t)),
        );
    return KocDosya(yol: yol, ad: temiz, tur: dosyaTuru(temiz), boyut: boyut, zaman: t);
  }

  static KocDosya _dosya(KocDosyaRow r) => KocDosya(
        yol: r.yol,
        ad: r.ad,
        tur: KocDosyaTuru.coz(r.tur),
        boyut: r.boyut,
        zaman: DateTime.fromMillisecondsSinceEpoch(r.createdAt * 1000),
      );

  Future<KocDosya?> bul(String yol) async {
    final r = await (_db.select(_db.kocDosyalar)..where((d) => d.yol.equals(yol))).getSingleOrNull();
    return r == null ? null : _dosya(r);
  }

  Future<Map<String, KocDosya>> hepsi() async => {for (final r in await _db.select(_db.kocDosyalar).get()) r.yol: _dosya(r)};

  Stream<Map<String, KocDosya>> izle() => _db.select(_db.kocDosyalar).watch().map((l) => {for (final r in l) r.yol: _dosya(r)});

  /// Yedeğe girecek bütün sohbet ekleri: kayıtlı dosyalar ve mesajlardaki ek yolları (eski
  /// sürümlerin fotoğrafları kayıtsızdır). Gizli mesajların ekleri de dahil: yedek öğrencinindir.
  Future<Set<String>> tumEkYollari() async {
    final yollar = <String>{for (final r in await _db.select(_db.kocDosyalar).get()) r.yol};
    for (final r in await _db.customSelect("SELECT ekler FROM koc_sohbet WHERE ekler != '[]'").get()) {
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
/// null döner ve nedeni [eksik]e yazılır. [ad]: görünen ad (yoksa yolun sonu).
Future<KocGorsel?> kocEkYukle(File dosya, {required String yol, String? ad, required List<String> eksik}) async {
  final gorunen = ad ?? yol.split('/').last;
  final tur = dosyaTuru(ad ?? yol);
  if (!await dosya.exists()) {
    eksik.add('$gorunen: dosya bulunamadı');
    return null;
  }
  final boyut = await dosya.length();
  switch (tur) {
    case KocDosyaTuru.gorsel:
      final mt = sohbetEkTuru(yol) ?? sohbetEkTuru(gorunen);
      if (mt == null) break;
      if (boyut > kocGorselEnBuyukBayt) {
        eksik.add('$gorunen: fotoğraf çok büyük');
        return null;
      }
      final bayt = await dosya.readAsBytes();
      return KocGorsel(mediaType: gorselTuruBayttan(bayt) ?? mt, base64: base64Encode(bayt), etiket: 'Ekli dosya: $yol ($gorunen)');
    case KocDosyaTuru.pdf:
      if (boyut > kocPdfEnBuyukBayt) {
        eksik.add('$gorunen: PDF çok büyük (${boyutMetni(boyut)}), yalnız saklandı');
        return null;
      }
      return KocGorsel(mediaType: 'application/pdf', base64: base64Encode(await dosya.readAsBytes()), etiket: 'Ekli dosya: $yol', baslik: gorunen);
    case KocDosyaTuru.metin:
      var m = utf8.decode(await dosya.readAsBytes(), allowMalformed: true);
      if (m.length > kocMetinEnCokKarakter) m = '${m.substring(0, kocMetinEnCokKarakter)}\n…(kısaltıldı)';
      if (m.trim().isEmpty) {
        eksik.add('$gorunen: boş');
        return null;
      }
      return KocGorsel(mediaType: 'text/plain', metin: m, etiket: 'Ekli dosya: $yol', baslik: gorunen);
    case KocDosyaTuru.diger:
      break;
  }
  eksik.add('$gorunen: bu türün içeriği okunamıyor, yalnız saklandı');
  return null;
}
