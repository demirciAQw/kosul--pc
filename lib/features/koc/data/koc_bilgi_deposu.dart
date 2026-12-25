import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_bilgi.dart';
import '../domain/koc_gizli.dart';

/// Yazma sonucu: aynı kanıt ikinci kez gelirse satır eklenmez.
enum BilgiYazimi { yeni, zatenVar, yanlisIsaretli }

/// Bilgi deposunun tablosu (`koc_bilgiler`, şema 29, senkron: değişiklik defterine girer, geri
/// alınabilir). Satır silinmez ve değeri değiştirilmez; yalnız [durumYaz] durumunu değiştirir.
class KocBilgiDeposu {
  KocBilgiDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;

  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static BilgiGozlemi _gozlem(KocBilgiRow r) => BilgiGozlemi(
        id: r.id,
        tur: BilgiTuru.coz(r.tur),
        konu: r.konu,
        alan: r.alan,
        deger: r.deger,
        kaynak: BilgiKaynagi.coz(r.kaynak) ?? BilgiKaynagi.cikarim,
        zaman: r.createdAt,
        yol: r.yol,
        mesajId: r.mesajId,
        durum: BilgiDurumu.coz(r.durum) ?? BilgiDurumu.gecerli,
        gecerliSon: r.gecerliSon,
      );

  SimpleSelectStatement<$KocBilgilerTable, KocBilgiRow> _sorgu() =>
      _db.select(_db.kocBilgiler)..orderBy([(b) => OrderingTerm.asc(b.createdAt), (b) => OrderingTerm.asc(b.id)]);

  /// Bütün satırlar, eskiden yeniye (gizliler dahil: öğrencinin kendi ekranı için).
  Future<List<BilgiGozlemi>> hepsi() async => [for (final r in await _sorgu().get()) _gozlem(r)];

  Stream<List<BilgiGozlemi>> izle() => _sorgu().watch().map((l) => [for (final r in l) _gozlem(r)]);

  /// Koçun (ve dışa aktarmanın) görebildiği satırlar. Gizlenen mesajdan çıkan bilgi ve yalnız
  /// gizli mesajlarda duran dosyanın bilgisi dönmez.
  Future<List<BilgiGozlemi>> gorunur(GizliKume gizli) async {
    final l = await hepsi();
    if (gizli.bos) return l;
    final yollar = await _gizliYollar(gizli);
    return [
      for (final g in l)
        if (!(g.mesajId != null && gizli.gizliMi('koc_sohbet', g.mesajId!)) && !yollar.contains(g.yol)) g,
    ];
  }

  Future<Set<String>> _gizliYollar(GizliKume gizli) async {
    final gizliler = <String>{}, aciklar = <String>{};
    for (final r in await _db.customSelect("SELECT id, ekler FROM koc_sohbet WHERE ekler != '[]'").get()) {
      final Object? l;
      try {
        l = jsonDecode(r.read<String>('ekler'));
      } on FormatException {
        continue;
      }
      if (l is List) (gizli.gizliMi('koc_sohbet', r.read<String>('id')) ? gizliler : aciklar).addAll(l.whereType<String>());
    }
    return gizliler.difference(aciklar);
  }

  static String _kisa(String metin, String ad, int enUzun) {
    final t = metin.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) throw ArgumentError('"$ad" boş olamaz.');
    if (t.length > enUzun) throw ArgumentError('"$ad" en çok $enUzun karakter olmalı; bilgiyi böl ya da kısalt.');
    return t;
  }

  /// Bir gözlem yazar. Aynı kanıt (aynı değer, aynı kaynak, aynı dosya ya da aynı mesaj) ikinci kez
  /// yazılmaz. Yanlış işaretlenmiş bir değer, aynı dosyadan ya da tahmin olarak geri gelemez.
  Future<BilgiYazimi> ekle({
    required BilgiTuru tur,
    required String konu,
    required String alan,
    required String deger,
    required BilgiKaynagi kaynak,
    String? yol,
    String? mesajId,
    DateTime? gecerliSon,
  }) async {
    final yeni = BilgiGozlemi(
      id: _ids.next(),
      tur: tur,
      konu: _kisa(konu, 'konu', bilgiEnUzunAd),
      alan: _kisa(alan, 'alan', bilgiEnUzunAd),
      deger: _kisa(deger, 'deger', tur == BilgiTuru.dosya ? bilgiEnUzunOzet : bilgiEnUzunDeger),
      kaynak: kaynak,
      zaman: _clock(),
      yol: yol,
      mesajId: mesajId,
      gecerliSon: gecerliSon,
    );
    if (yeni.degerAnahtari.isEmpty || yeni.alanAnahtari.startsWith('|') || yeni.alanAnahtari.endsWith('|')) {
      throw ArgumentError('konu, alan ve deger harf ya da rakam içermeli.');
    }
    for (final g in await hepsi()) {
      if ((g.tur == BilgiTuru.dosya) != (tur == BilgiTuru.dosya)) continue;
      if (g.alanAnahtari != yeni.alanAnahtari || g.degerAnahtari != yeni.degerAnahtari || g.kaynak != kaynak) continue;
      final ayniKanit = yol != null ? g.yol == yol : g.yol == null && g.mesajId == mesajId;
      if (g.durum == BilgiDurumu.yanlis && (ayniKanit || kaynak == BilgiKaynagi.cikarim)) return BilgiYazimi.yanlisIsaretli;
      if (ayniKanit && g.durum == BilgiDurumu.gecerli) return BilgiYazimi.zatenVar;
    }
    await _db.into(_db.kocBilgiler).insert(KocBilgilerCompanion.insert(
          id: yeni.id,
          tur: tur.anahtar,
          konu: yeni.konu,
          alan: yeni.alan,
          deger: yeni.deger,
          kaynak: kaynak.anahtar,
          yol: Value(yol),
          mesajId: Value(mesajId),
          gecerliSon: Value(gecerliSon),
          createdAt: yeni.zaman,
          updatedAt: yeni.zaman,
        ));
    return BilgiYazimi.yeni;
  }

  /// Satırların durumunu değiştirir (silmez). Dönen: değişen satır sayısı.
  Future<int> durumYaz(Iterable<String> idler, BilgiDurumu durum) => (_db.update(_db.kocBilgiler)
        ..where((b) => b.id.isIn(idler.toList()) & b.durum.equals(durum.anahtar).not()))
      .write(KocBilgilerCompanion(durum: Value(durum.anahtar), updatedAt: Value(_clock())));
}
