# Sürüm geçmişi

Sürüm numarası `pubspec.yaml` içindedir; her sürüm bir git etiketidir (`v8.6`, ...). Ayrıntı için ilgili commit mesajına bak.

| Etiket | Tarih | Not |
|---|---|---|
| v0.2 | 2026-10-12 | optik form, Eksikler, kitapsız oturum, iptal, uygulama içi kırpma, deneme analizi, örüntüler, sabit imza |
| v0.3 | 2026-10-12 | hazır kitaplar (Sıfır Risk Paragraf, Aydın 11 Kimya), test bazlı soru sayısı, plan bölümü |
| v0.4 | 2026-10-13 | Kitaplar sekmesi, test bazlı optik, kitaptan hızlı soru, düzenle/sil her yerde, logo |
| v0.5 | 2026-10-13 | okul karnesinden deneme içe aktarma |
| v0.5.1 | 2026-10-17 | soru silme gerçekten siler; tekrar ve eksik sayaçları düzelir |
| v0.5.2 | 2026-10-17 | MEB 11. sınıf kitap şablonları (Biyoloji, Fizik, Kimya, Matematik, Türk Dili ve Edebiyatı) |
| v0.5.3 | 2026-10-17 | beş soru bankası ve TYT / AYT / MEB rafları |
| v6.0 | 2026-10-18 | Google tarzı tasarım ve yeni logo |
| v6.1 | 2026-10-18 | Defter'e Notlar sekmesi, beyaz arka plan |
| v6.2 | 2026-10-18 | Google tarzı seçili seçenekler, açık gri zemin geri |
| v6.3 | 2026-10-18 | şıklar zorunlu, oturum testleri hemen işaretlenir, sorular kitaba bağlanır |
| v6.4 | 2026-10-19 | çözülen testler mavi, defter galerisi, fotoğraflı not defteri |
| v6.5 | 2026-10-21 | Ayarlar ve günlük hatırlatıcılar |
| v6.6 | 2026-10-21 | dışa aktarma, geri alınabilir tekrar notu, MEB düzeltmeleri |
| v6.6.1 | 2026-10-23 | derleme hatası düzeltmesi |
| v6.6.2 | 2026-10-23 | oturum ağacında 'results' derleme hatası |
| v6.7 | 2026-10-23 | yapay zekâ raporu, tekrarda benzer hatalar öne |
| v6.8 | 2026-10-24 | açık uçlu sorular için yazılı cevap |
| v6.9 | 2026-10-24 | derin analiz, sabit program, yapay zekâ programını içe aktarma |
| v7.0 | 2026-10-24 | Araçlar sekmesi, Claude paketleri, PDF yanlış defteri, yanlışlardan test |
| v7.1 | 2026-10-24 | LibreOffice Calc / Excel için tablo dışa aktarma |
| v7.2 | 2026-10-25 | kaybolan çip yazıları, deneme optiğinde görüntüleme modu, ortalama ve seçilebilir deneme |
| v7.3 | 2026-10-25 | hızlı fotoğraf: arka planda sıkıştırma, PNG'siz kırpma, hızlı mod |
| v7.4 | 2026-10-25 | Defter tek kaydırma alanında, grup hatası giderildi; kırpma önizlemeyle hızlı |
| v7.5 | 2026-10-25 | akıllı arama, arama geçmişi, arama veri seti |
| v7.6 | 2026-10-25 | fotoğraftaki metni okuma (ML Kit, telefonda) |
| v7.7 | 2026-10-26 | Koçum okuyucu 2: yeni nesil soruları yapısıyla okuma |
| v7.8 | 2026-10-26 | soru kökü analizi |
| v7.9 | 2026-10-26 | resim açıklaması (ML Kit GenAI, Gemini Nano) ile grafik ve şekil etiketleme |
| v8.0 | 2026-10-26 | otomatik konu ve soru türü etiketleri (modelsiz, telefonda) |
| v8.0.1 | 2026-10-26 | derleme hatası: math.max/min tür çıkarımı |
| v8.0.2 | 2026-10-26 | R8 eksik sınıf hatası (ML Kit dil okuyucuları) |
| v8.0.3 | 2026-10-27 | sürüm derlemesinde metin okuma hatası (R8) |
| v8.1 | 2026-10-27 | hızlı kamera (performans modu) ve optikte 'fotoğrafı yok' göstergesi |
| v8.1.1 | 2026-10-28 | Claude Code için proje notları ve tablet + PDF modu tarifi |
| v8.1.2 | 2026-10-29 | tarif: benzer sorularda gelişim ('bu hatayı öğrendim mi?') |
| v8.2 | 2026-10-29 | kurşun kalem ve renkli kalem izi altındaki yazıyı okuma |
| v8.3 | 2026-10-29 | benzer soruları yerelde arama (yanlışlar ve doğrular ayrı) |
| v8.4 | 2026-10-29 | parça parça, terim odaklı benzerlik ve soru eşleme |
| v8.5 | 2026-11-12 | yedeğe veritabanı kopyası (kocum.db) |
| v8.6 | 2026-11-12 | Bilgisayara gönder (telefon) ve Kablosuz alma (bilgisayar) |

## Masaüstü ve eşitleme (v8.6 öncesi ve sırası)

| Commit | Not |
|---|---|
| masaüstü 1 | bilgisayar uygulaması iskeleti |
| masaüstü 2 | bağımlılıksız ZIP okuyucu |
| masaüstü 3 | telefon yedeğini birleştirme motoru |
| masaüstü 4 | içe aktarma ekranı, izlenen klasör, koç klasörü |
| masaüstü 5 | Defter (tablo + ayrıntı) |
| belge | bilgisayar uygulaması notları (CLAUDE.md) |
| v8.6 hazırlık | tüm veri yedeğini toplayan ortak kod |
| eşitleme 1 | ortak kurallar, eşleştirme ve imza (domain) |
| eşitleme 2 | bilgisayarın yerel ağ sunucusu |
| eşitleme 3 | telefon istemcisi ve uçtan uca testler |
| eşitleme 4 | Android ağ izni ve belgeler |
| v8.7 | 2026-11-20 | Anlık notlar, ortak etiketler, Kişiler, uyku kaydı (Yattım/Kalktım); şema 12 |
| v8.7.1 | 2026-11-20 | telefonda ve bilgisayarda veri girişi arayüzleri (Notlar, Kişiler, Etiketler, Defter'de etiket) |
| v8.8 | 2026-11-20 | değişiklik defteri, iki yönlü senkron, çakışmalar, geri alma; şema 13 |
| v8.9 | 2026-11-20 | kocum aracı (Claude için düzenleme ve geri alma), silme önerileri, dış değişiklik izleme; şema 14 |
| masaüstü 7–12 | 2026-11-20 | bilgisayarda veri girişi: soru, kitaplar, optik, denemeler, oturumlar, planlar; Analiz salt okunur |
| v8.10 | 2026-11-20 | bilgisayarda tüm veri girişi |
| v8.11 | 2026-11-20 | hoş geldin ekranı; alt çubuk 5 sekme (Bugün çubuktan çıktı, logo ana ekrana götürür); Araçlar Ayarlar içine taşındı |
| v8.12 | 2026-11-20 | bilgisayarda Bugün sayfası (tekrarı gelen sorular, ders ve konuya göre); Kitaplar TYT / AYT / MEB raflarına ayrıldı |
| v10.3 | 2026-12-27 | koç sohbeti baştan: mesaj saati farkındalığı, yan sohbet listesi, arama, sabitleme, projeler, durdur / düzenle / yeniden yaz, Word, Excel, PowerPoint ve zip okuma; koçun yeni logosu (düdük); şema 31 |
| v10.4 | 2026-12-27 | koç ekran süresini gün gün ve uygulama uygulama görür; uyku ve hareket Health Connect'ten, uyku ve stres ekran görüntüsünden (Ayarlar > Uyku, stres ve hareket; kapalı başlar); şema 32 |
| v10.5 | 2026-12-27 | bildirimler düzeldi (izin ilk açılışta istenir, neyin kapalı olduğu ve deneme düğmeleri: Ayarlar > Bildirimler ve alarmlar); çalışmadan 5 dakika önce sesli ve titreşimli alarm; koçun hazırladığı alarm küçük Evet/Hayır ile açılır; başlangıç ve bitiş tarihli ödev ve görevler; koç olaylardan sonra kendisi sorar; koçun ders ders takvimi ve eksik konular (Araçlar); sorulan soruyu çözüp kesip deftere ekler; Koçla keşif; haftalık sabit program takvime taşındı; token harcaması yaklaşık yarıya indi; arayüzü kalmamış tablet defteri ve eşitleme kodu çıkarıldı (tablolar ve yedekler duruyor, kod bu sürümden önceki geçmişte); şema 33 |
| v10.6 | 2026-12-28 | Bugün'de ödevlerin altında uzun vadeli görevler (adımlar, durum, gelişmeler; koç takip eder); gün ilk açılınca ve okuldan dönünce günün raporu, okuldan sonra ödev sorusu; Alarmlar sekmesi: Ders ve Uyanma alarmı sessiz gelir, yenisi ve kendi ses dosyan eklenir, titreşim ve flaş; "şu saate alarm kur" denince koç sormadan kurar; koçun yönergesi Ayarlar'dan okunur, düzenlenir, sıfırlanır; bildirim simgesi artık boş görünmez; şema 34 |
| v10.7 | 2026-12-28 | koç her gün düzenli sorar: uyku, okul, DYK, etüt, boş zaman ve bir iki merak sorusu; cevaplar tek dokunuşluk formla telefona yazılır, token harcamaz; Koçun dosyaları (Ayarlar): koçun görevleri, doldurduğu tablolar, bildikleri, ona verilen her türden dosya; koç "yeni bir şey takip etmek istiyorum" denince yeni tablo açar; telefon nöbeti: çalışma saatinde ve teslimi yakın ödev bitene kadar bildirim, flaş ve tam sayfa uyarı, uygulama kapalıyken de; ilk açılışta ve yeni anlaşmalarda telefonu sallayarak el sıkışma; koç daha kısa yazar; şema 35 |
| v10.8 | 2026-12-28 | koç uygulama kapalıyken de kontrol eder: okuldan eve varınca, çalışma saati bitince ve akşam; ekran süresine ve ödevlere telefonda bakar (token harcamaz), söyleyecek bir şeyi varsa kendi yazar, mesajı sohbete ve bildirime düşer; internet yoksa hazır metin; el sıkışmada sallandıkça titreyen ve sallanan eller; nöbet uyarısı kesilmeden titrer; odak modu: ders, etüt ve DYK saatlerinde ve hafta sonu sabahı 12:00'ye kadar kendi açılır, seçilen uygulamaları her açılışta sessizce kapatır (Ayarlar > Odak modu ve telefon nöbeti; liste boş gelir) |
| v10.9 | 2026-12-29 | MEB kitapları (Ayarlar > Koçun dosyaları): koç MEB'in yeni programındaki 28 ders kitabını (9, 10 ve 11. sınıf; 12'den yalnız Din Kültürü) bir kez okur, konu başına kısa not çıkarır, yanlış yapılan konunun altında eksik olabilecek eski konuyu tahmin eder; tutar önce ücretsiz hesaplanır, okuma yalnız Oku'ya basınca başlar, 6 dolarda durur, yarıda kalırsa kaldığı yerden sürer, aynı sayfa iki kez ödenmez; kitap metni saklanmaz; şema 36 |
| v10.10 | 2026-12-29 | günlük çizelge (Araçlar): okul, DYK, etüt, oturumlar ve uygulama dışındaki çalışma tek yerde, saat sırasıyla; dokununca yazılır ve düzelir; koçun gizli çizelgesi artık görünür, koç günü oradan takip eder; şema 37 |
| v10.11 | 2026-12-29 | koç web'de arayabilir (Ayarlar > Koç, kapatılabilir, günde en çok 10): soru öğrenciye ait bilgi olmadan ayrı bir istekle aranır, cevabın altında kaynak bağlantısı durur; web'e bakılan cevaptaki görev, alarm ve tablo kayıtları tek Evet/Hayır ile sorulur; koç yazdığı kaydın olmadığını görürse aynı cevapta düzeltir; denemelerin ders netlerini, bitmiş işleri ve kitaplarda çözülen testleri okur; Günlük çizelge'den koçun takip edeceği dosya eklenir; anlaşmadan ya da bildirimden açılan sayfalarda geri oku hep vardır |
| v10.12 | 2026-12-29 | genel sohbet: Koç sekmesinde "Genel" seçilince ders dışı her konuda yapay zekâ; koç bu sohbeti görmez, yalnız öğrenciyi tanıtan kalıcı bilgiler "Koçun bildikleri"ne geçer; koç ve genel sohbet, ödev ya da ders varken sohbeti tek cümleyle geri çevirebilir (ders yardımını ve zor durumda olanı asla); günlük sınır token yerine dolar (varsayılan 0,50 $, Ayarlar > Koç), web araması sayısı da ayarlanır; bugünkü ve bu ayki yaklaşık tutar; sınırın %80'inde uyarı |
| v10.13 | 2026-12-30 | koç daha az harcar: basit istekleri (alarm, ders programı, açık ödevler, çalışma ve telefon süresi, uyku saati, teşekkür) ve düz hatırlatmaları telefon kendisi yapar, Claude'a gitmez (Ayarlar > Koç > Basit işleri telefon yapsın); koça her mesajda yalnız kısa kurallar ve rapor başlıkları gider, ayrıntılı kural ve raporlar yalnız gereken mesajda, eksik kalanı koç kendisi açar; önbellek süresi öğrencinin yazma aralarına göre seçilir; kaydedilemeyen gizli not için ayrı istek gitmez; Ayarlar > Koç'ta harcamanın işlere göre dökümü; isteğe bağlı "Aralarda hazır tut" (kapalı gelir) |
| v10.14 | 2026-12-30 | sesle yazma ve eller serbest sesli sohbet (telefonun kendi ses hizmetiyle, ek ücret yok; koç ve genel sohbet); okul ve DYK bitince "günün nasıl geçti, hangi derste ne işlediniz", etütten çıkınca ne yaptığı, ardından yanlış sorular: hepsi telefonda sorulur ve yazılır, sesle de doldurulur, uygulama açıkken penceresi kendiliğinden gelir; ders, DYK, etüt, yemek ve uyku sırasında koçtan hiçbir mesaj gelmez, tutulan soru çıkınca bir kez gelir; sınav günü sınavı sorar; Bugün'de eksik okul, DYK ve etüt saatleri istenir; yedekten dönünce bildirim izni yeniden sorulur; koç bir kez daha ucuzlar: Ayarlar > Koç > Harcama (Dengeli, En ucuz, Hep güçlü); Dengeli'de günlük mesajları küçük model, soru çözümünü, konu anlatımını ve planı güçlü model yazar, kararı telefon verir, küçük model zorlanırsa mesajı güçlüye bırakır, üzgün ya da zor durumdaki öğrenciye hep güçlü model cevap verir; "Yeniden yaz" güçlü modeldir; koç genel sohbetleri gerekince arayıp okuyabilir; oradaki sağlık, duygu, aile, inanç, para ve başkasına ait sözleri kayda yazmaz |
