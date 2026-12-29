/// Koç tabloları (şema 24). Saf Dart.
///
/// SENKRON (deftere girer, kablosuz eşitlemede taşınır): `koc_sohbet`, `koc_hakkimda`, `koc_gizli`,
/// `koc_kanallar`, `koc_bilgiler` (şema 29: bilgi deposu; koçun yazdığı geri alınabilsin diye),
/// `koc_projeler` (şema 31), `koc_gunluk` ve `oturum_planlari`, `soru_ozetleri`, `alarmlar` (şema 33),
/// `uzun_gorevler` (şema 34), `koc_gorevler`, `koc_tablolar`, `koc_tablo_satirlari`,
/// `koc_anlasmalar` (şema 35).
/// YEREL (deftere, eşitlemeye ve bilgisayara birleştirmeye girmez): [kocLocalTables]. Yerel
/// tablolar yedek ZIP'e girer (tüm veritabanı); API anahtarı hiçbirinde YOKTUR.
library;

const kocSyncTables = {'koc_sohbet', 'koc_hakkimda', 'koc_gizli', 'koc_kanallar', 'koc_bilgiler', 'koc_projeler', 'koc_gunluk', 'oturum_planlari', 'soru_ozetleri', 'alarmlar', 'uzun_gorevler', 'koc_gorevler', 'koc_tablolar', 'koc_tablo_satirlari', 'koc_anlasmalar'};

/// `ekran_suresi` (şema 27): telefondan okunan kullanım ölçümü, cihaza özel.
/// `koc_cizelge` (şema 27): günlük çizelgenin saatli blokları; `koc_takipler`: koçun gizli takip soruları;
/// değişiklik defterine (ve "Claude'un değişiklikleri" ekranına) girmez.
/// `koc_dosyalar` (şema 28): sohbet dosyalarının adı ve türü; dosyalar da cihazdadır.
/// `kitap_parcalari`, `kitap_notlari` (şema 36): MEB kitaplarının okunması; parası bir kez ödenir, bu yüzden
/// yedeğe girer.
const kocLocalTables = {'koc_okuma_gunlugu', 'koc_kullanim', 'koc_bildirimler', 'ekran_suresi', 'koc_cizelge', 'koc_takipler', 'koc_dosyalar', 'kitap_parcalari', 'kitap_notlari'};
