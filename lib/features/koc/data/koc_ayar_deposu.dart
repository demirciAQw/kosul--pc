import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_sistem_istemi.dart';

/// Koç ayarları `app_meta` `koc.ayarlar` anahtarında (API anahtarı BURADA DEĞİL; o `ApiKeyStore`'da).
class KocAyarDeposu {
  KocAyarDeposu(this._db);
  final AppDatabase _db;

  Future<KocAyarlari> oku() async {
    final r = await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocAyarAnahtari))).getSingleOrNull();
    return KocAyarlari.ayristir(r?.metaValue);
  }

  Future<void> yaz(KocAyarlari a) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocAyarAnahtari, metaValue: a.toJson()));

  static const _bilgiAnahtari = 'koc.bilgi_goruldu';

  /// İlk kullanımdaki "veri Anthropic'e gider" bilgisi gösterildi mi (cihaza özel).
  Future<bool> bilgiGoruldu() async =>
      (await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(_bilgiAnahtari))).getSingleOrNull())?.metaValue == '1';

  Future<void> bilgiGorulduYaz() =>
      _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _bilgiAnahtari, metaValue: '1'));

  /// Koç mesaj ayarları (`koc.mesaj`, cihaza özel; `app_meta` eşitlenmez). Kayıt yoksa [varsayilanAcik].
  Future<KocMesajAyarlari> mesajOku({required bool varsayilanAcik}) async {
    final r = await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocMesajAnahtari))).getSingleOrNull();
    return KocMesajAyarlari.ayristir(r?.metaValue, varsayilanAcik: varsayilanAcik);
  }

  Future<void> mesajYaz(KocMesajAyarlari a) =>
      _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocMesajAnahtari, metaValue: a.toJson()));

  static const _yonergeAnahtari = 'koc.yonerge';
  SimpleSelectStatement<$AppMetaTable, AppMetaRow> get _yonerge => _db.select(_db.appMeta)..where((m) => m.metaKey.equals(_yonergeAnahtari));

  /// Öğrencinin değiştirdiği yönerge; null: özgün metin. Güncelleme bunu değiştirmez, yedeğe girer.
  Stream<String?> yonergeIzle() => _yonerge.watchSingleOrNull().map((r) => r?.metaValue);
  Future<String?> yonergeOku() async => (await _yonerge.getSingleOrNull())?.metaValue;

  /// Özgün metnin aynısı yazılırsa kayıt silinir: koç yine kısa olan İngilizcesiyle çalışır.
  Future<void> yonergeYaz(String metin) {
    final m = metin.trim();
    if (m.isEmpty) throw ArgumentError('Yönerge boş olamaz.');
    if (m.length > kocYonergeEnUzun) throw ArgumentError('Yönerge en çok $kocYonergeEnUzun harf olabilir.');
    if (m == kocYonergeOzgun) return yonergeSifirla();
    return _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _yonergeAnahtari, metaValue: m));
  }

  Future<void> yonergeSifirla() => (_db.delete(_db.appMeta)..where((m) => m.metaKey.equals(_yonergeAnahtari))).go();
}
