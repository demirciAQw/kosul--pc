import '../../../core/database/app_database.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_mesaj_ayarlari.dart';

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
}
