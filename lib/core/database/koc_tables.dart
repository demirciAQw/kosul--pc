/// Koç tabloları (şema 24). Saf Dart.
///
/// SENKRON (deftere girer, kablosuz eşitlemede taşınır): `koc_sohbet`, `koc_hakkimda`, `koc_gizli`.
/// YEREL (deftere, eşitlemeye ve bilgisayara birleştirmeye girmez): [kocLocalTables]. Yerel
/// tablolar yedek ZIP'e girer (tüm veritabanı); API anahtarı hiçbirinde YOKTUR.
library;

const kocSyncTables = {'koc_sohbet', 'koc_hakkimda', 'koc_gizli', 'koc_kanallar'};

/// `ekran_suresi` (şema 27): telefondan okunan kullanım ölçümü, cihaza özel.
const kocLocalTables = {'koc_okuma_gunlugu', 'koc_kullanim', 'koc_bildirimler', 'ekran_suresi'};
