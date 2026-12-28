/// Sağlık verisi tabloları (şema 22; egzersiz sütunları şema 32). Saf Dart.
///
/// HASSAS veri: bu tablolar değişiklik defterine, kablosuz eşitlemeye ve
/// bilgisayara birleştirmeye girmez (her cihaz kendi sağlık verisini kendisi
/// alır). Yedek ZIP'i tüm veritabanı olduğu için sağlık verisi yedeğe girer.
library;

const healthTables = {'saglik_gunluk', 'saglik_stres', 'saglik_uyku_oturum'};

/// Veri kaynağı adları (`kaynak` sütunu).
const healthSourceConnect = 'health_connect';
const healthSourceHuaweiZip = 'huawei_zip';
const healthSourceManual = 'manuel';

/// Koçun, öğrencinin gönderdiği ekran görüntüsünden okuduğu değer.
const healthSourceScreenshot = 'ekran_goruntusu';

/// Öğrencinin koça söylediği uyku ("7 saat uyudum"). Ölçüm değildir: en zayıf kaynaktır.
const healthSourceSaid = 'ogrenci_dedi';

/// Aynı günü birden çok kaynak yazdıysa geçerli olan (küçük olan önde): elle düzeltilen, ekran
/// görüntüsünden okunan, telefonun kaydı, öğrencinin sözü. `saglikKaynakSirasi` ile aynı sıradır.
const saglikKaynakSirasiSql = "CASE kaynak WHEN 'manuel' THEN 0 WHEN 'ekran_goruntusu' THEN 1 WHEN 'health_connect' THEN 2 WHEN 'ogrenci_dedi' THEN 4 ELSE 3 END";
