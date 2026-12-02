# Güncel rapor (G1–G5)

Görev: `docs/GUNCEL_GOREVI.md`. Dal: `tablet-1`. Başlangıç: v9.23.2+86, şema 23.

Cihazlar: tablet `<tablet-seri>` (Pad_H10_PEN), telefon `<telefon-seri>` (<telefon-modeli>).
Telefona kurulum YAPILMAYACAK: "yedek aldım" yazılmadı (G5 kuralı).

## G1: Çizim hataları (tablet)
- Başladı: 2026-11-29

### G1 önce ölçümü (tablet, kurulu `com.kocum.kocum.gece` 9.23.1+85)
- `input stylus swipe` (1500 ms) ile 3 çizgi. Swipe ortasında alınan ekranda yeni çizgi YOK,
  swipe bitince çizginin tamamı birden beliriyor: hata yeniden üretildi.
- gfxinfo (3 swipe, ~4,5 sn): yalnız 21 kare çizildi (çizim sırasında ekran yenilenmiyor),
  janky %0, p50 7 ms, p90/p99 11 ms, "high input latency" 14.
- `KocumInk` logcat'i boştu (bu sürümde giriş→kare kaydı yok).
- Yan etki: tabletteki "1-dyk" sayfasına 3 deneme çizgisi eklendi (geri al ile silinebilir).

### G1a kök neden (bulundu, düzeltildi)
- Tablette defter ve PDF'te çizimi yerel Ink katmanı (`tool/ink_overlay_patch.dart`, `InProgressStrokesView`)
  yapıyor. SurfaceFlinger dökümünde Ink yüzeyi (z=1) Flutter yüzeyinin (z=-2) üstünde ve kare alıyordu,
  yani olaylar doğru iletiliyor, ön tampon (Canvas V33 yardımcısı) açık, tahmin açık.
- Hata: `applyMask()` `strokes.maskPath`'e SAYFA bölgelerini veriyordu. androidx.ink 1.0.0'da `maskPath`
  mürekkebin GİZLENDİĞİ alandır (`CanvasInProgressStrokesRenderHelperV33.maskPaint` = `BlendMode.CLEAR`,
  sınıf dosyasından doğrulandı). Islak çizgi tam sayfanın üstünde siliniyor, kalem kalkınca Flutter
  kalıcı çizgiyi çizince beliriyordu.
- Düzeltme: maske = tüm görünüm − sayfa bölgeleri + Flutter maskeleri (araç çubuğu); boyut değişince
  yeniden kurulur (`onSizeChanged`). Regresyon testi `test/ink_overlay_patch_test.dart`.
- Saf Flutter yolu (B) da denetlendi: süren çizgi ayrı `_LivePainter` katmanında, `PointerMove`'da
  boyanıyor (`test/pdf/pdf_live_stroke_test.dart`, katman süzgeci dahil 3 durum).
- Ölçüm: "Kalem giriş tanısı" (Araçlar) açıkken `adb logcat -s KocumInk` satırları:
  `yerel giris->vsync ms=.. n=..` (Kotlin, 8 karede bir), `KocumInk B giris->vsync|giris->raster ms=..`
  (Flutter yolu) ve `KocumInk not yuzey=yerel-ink|flutter-B neden=..`. Kapalıyken iş yapılmaz.

### Ek bulgu: sonsuz özyineleme (bellek dolması)
- `InkNotebookScreen._flush()` ilk satırında kendini çağırıyordu (v9.23). Akış ↔ tek sayfa geçişi ve
  "sayfayı çoğalt" bunu tetikleyip belleği dolduruyordu (testlerde 6 GB sınırını 20 sn'de aşıyor; bu
  oturumdaki çökmelerin ve tam test koşusunun 137 ile ölmesinin sebebi). Düzeltildi.
- Aynı dosyadaki iki akış testi `runAsync` içinde `session.flush()` beklerken takılıyordu (kuyruk sahte
  saatteki zamanlayıcıyı bekliyor); testler iki saati dönüşümlü ilerletecek biçimde düzeltildi.

### Önceden bozuk olan testler (G1 sırasında onarıldı)
Değişiklik öncesi (v9.23.2) bu makinede tam test koşusu bitmiyordu:
- Defter tek sayfa/kement testleri `runAsync(editor.flush)` içinde 10 dk takılıyordu → ortak yardımcı
  `test/helpers/flush_until.dart` (iki saati dönüşümlü ilerletir).
- `page_layout_test`: zum sınırları v9.23'te 0,02–1000 olmuş, test 0,1–30 bekliyordu (sabitlere bağlandı);
  412 px telefonda araç yuvası yatay kaydığı için "Yuva konumu" düğmesi ekran dışındaydı (test önce
  görünür kaydırıyor).
- `pdf_analysis_reader_test`: GERÇEK arayüz hatası: analiz modunda katman gezinme hapı (sol üst) analiz
  çubuğunun üstüne biniyor, "önceki yanlış" düğmesi basılamıyordu. Analiz açıkken hap 64 px aşağı iner.

### G1b: "+ sayfa"
- Önce: sayfa sona ya da araya ekleniyor ama şablonu defterin varsayılanından, boyutu SON sayfadan
  alıyordu; akış görünümü yeni sayfaya zıplıyordu.
- Şimdi: `InkNotebookRepository.addPageAfter(pageId)`: geçerli sayfanın hemen altına aynı şablon,
  boyut ve arka planla (sonsuz sayfa büyümüşse başlangıç yüksekliğiyle). Akışta kaydırma yerinde kalır,
  görünen sayfa değişmez; üstteki sayfaların konumu ve çizgi koordinatları değişmez (çizgiler sayfaya
  göre saklanır, sayfa kimliği/dizini sabit). Tek sayfa görünümünde yeni sayfaya geçilir. Akışın sonundaki
  "Yeni sayfa" kartı ve öneri çipi de görünen sayfanın altına ekler.
- Test: `test/notes_ink/note_flow_test.dart` "G1b: araya sayfa ekle, kaydır, yakınlaştır, çiz…".
- PDF'e boş sayfa ekleme özelliği kodda YOK (PDF sayfaları dosyadan gelir); bu adımda eklenmedi.
- **Ahmet'in istediği davranış farklıysa yazsın** (ör. akışta yeni sayfaya kaysın mı?).

### G1 sonu
- `flutter analyze`: hata/uyarı yok. `flutter test`: 1454/1454 (3:49; önce takılmalar yüzünden bitmiyordu).
- İnceleyici bulguları düzeltildi: analiz modunda bölge düğmesi de haple birlikte iner (çakışma testi var);
  menü "Sona sayfa ekle" gerçekten sona ekler (son sayfanın şablon/boyutu) ve oraya kayar; alt sayfanın
  altına eklenen sayfa aynı üst sayfaya bağlanır; `kur_hepsi.sh` tableti `KOCUM_TABLETLER` listesinden ya da
  sistemin "tablet" özelliğinden tanır (ekran boyutuna bakmaz), logcat'i silmez.
- Tablet "sonra" ölçümü: profile APK (9.23.3+87) derlendi ama tablet USB'den düştüğü için KURULAMADI;
  bağlanınca `tool/kur_hepsi.sh --profil --derleme-yok` ve aynı swipe ölçümü yapılacak (aşağıda güncellenir).
- Eklenen testler: `test/pdf/pdf_live_stroke_test.dart`, `test/ink/ink_latency_log_test.dart`,
  `test/ink_overlay_patch_test.dart` (maske), `test/notes_ink/note_flow_test.dart` (G1b ×3),
  `test/pdf/pdf_analysis_reader_test.dart` (çakışma), `test/helpers/flush_until.dart`.

## G2: Eşler arası eşitleme — başlangıç analizi
v9.23/v9.23.1 ile zaten VAR olanlar: Android hem istemci hem alıcı; telefon↔tablet, telefon↔PC,
tablet↔PC bağımsız eşleşme; eş başına imleç (`gonderilen_sira:<eş>` …); tek kullanımlık kod
(5 dk, 5 hak, aynı anda tek eşleşme süreci); satır tekilleştirme (`degisiklikler.id` 128 bit
rastgele kimlik — görevdeki "cihaz+sıra" ile işlevce eşdeğer, değiştirilmedi); yankı önleme;
PDF'ler sha256 ile bir kez; uçtan uca şifreleme (ChaCha20-Poly1305, `pointycastle` MIT).

EKSİK bulunanlar (bu adımda yapılacak):
1. Android alıcı eşitleme bitince kapanmıyor; aynı anda 4 cihaz eşitleyebiliyor.
2. Uygulama sürümü hiç karşılaştırılmıyor; şema ancak defter isteğinde (fotoğraf/yedekten SONRA) denetleniyor.
3. Fotoğraflar yol+boyutla tekilleşiyor, sha256 yok.
4. Testler: farklı sıralar, üç cihazda kopma, sürüm uyuşmazlığı, fotoğraf tekilleştirme, tek oturum.

Bilerek yapılmayan: Linux bilgisayar yalnız ALICI (sunucu) olur, istemci olmaz. Veri iki yönde aktığı
için iş görür; masaüstüne "kod gir" akışı ayrı iş. Ahmet isterse sonra eklenir.

### G2 yapılanlar (v9.24.0+88)
- **Sürüm/şema denetimi:** `merhaba`/`eslesme`/`oturum` `uygulamaSurumu` + `sema` taşır (`lib/core/app_version.dart`,
  `checkPeerVersion`). Tutmazsa ya da alan yoksa istemci `hello`dan hemen sonra DURUR (fotoğraf/yedek gitmez);
  alıcı 409 + ekranında neden; istemcide eş kartında kalıcı "Sürüm uyuşmuyor: …". Metin bakıştan bağımsız
  ("Alıcı: Koçum 9.24.0 / şema 23; istek yapan: … Eski olanı güncelleyin."). Denetim kimlik kanıtından SONRA.
  **Sonuç: 9.23.x ile 9.24+ eşleşemez; tüm cihazlar aynı sürüme güncellenmeli.**
- **Android alıcı:** açılışta kendiliğinden başlamaz; tek oturum (ikinci cihaz 409 "meşgul"); istemci sonda
  imzalı `POST /kocum/v1/bitti` gönderir, alıcı kapanır; eski istemci için 3 dk boşta kapanma. Linux değişmedi.
- **Fotoğraf SHA-256:** `MediaEntry.sha256`; alıcıda aynı içerik başka yoldaysa ağdan istenmez, yerelde kopyalanır
  (kopya kendi özetiyle doğrulanır, symlink/yol kuralı denetlenir, hedef doluysa yazılmaz). Özet önbelleği
  `foto_ozet.json` (veritabanı dışı). İçeriği farklı aynı adlı dosya ezilmeden önce `ad.<özet8>.eski.<uzantı>`
  olarak saklanır (kullanıcı verisi silinmez).
- Testler: `test/sync_g2_test.dart` (49: 6 eşleşme sırası, üç cihazda kopma, çakışma, çift gönderim, sürüm
  uyuşmazlığı, fotoğraf tekilleştirme, tek oturum/bitti, symlink), `test/sync_receive_controller_test.dart` (+5),
  `test/app_version_test.dart`. Tam takım 1510/1510, analiz temiz.
- İnceleyici bulguları düzeltildi (N² dizin taraması, 409 metni, sahte olay, eski dosya saklama, önbellek diske,
  ilerleme paydası, klasör/symlink sırası, bozuk imzalı `bitti` testi).
- Gerçek Wi-Fi'da iki cihazla DENENMEDİ (tablet bağlı değil) → Ahmet'in elle denemesi gerekenler listesinde.

## G3: Koç (v9.25.0+89, şema 24)
- **Saf Dart koç mantığı** `lib/features/koc/domain` + `data`: `ozet` (her metrikte n, eşik altı "veri yetersiz",
  ≤1500 tahmini token), `iliski` (Spearman/Pearson, n<21 hesaplanmaz, nedensellik yok), `ara` (anlık, soru,
  sayfa metni, sohbet; `normalizeTr`), `gizli` (`koc_gizli` tablosu). CLI (`ozet`, `iliski`, `ara`, `gizli liste|ekle`,
  `okuma-gunlugu`), MCP (`koc_ozet`, `koc_iliski`, `ara`) ve uygulama AYNI `KocAraclari` kapısını kullanır.
- **Gizli kuralı (yeni tanım):** gizli kayıt ozet/iliski/ara/Claude isteği/Claude raporu/CLI `sorgu`/`disa-aktar`/MCP
  çıktısına girmez. CLI/MCP gizli ekleyebilir, KALDIRAMAZ (yalnız uygulama; `duzelt`, `geri-al` koç tablolarını reddeder).
  CLI `sorgu` izin listesiyle çalışır; gizli varken içerik ve yan tabloları kapalı. Gizlenen mesaja verilen yanıt da gitmez.
- **Okuma günlüğü:** her `ozet/iliski/ara/sohbet/ikinci_gorus` okuması `koc_okuma_gunlugu`'na (cihaza özel, eşitlenmez)
  yazılır; Ayarlar > Koç > Okuma günlüğü.
- **Koç sekmesi** (telefonda 6. sekme, tablette menü): Claude API doğrudan (bilgisayar gerekmez). Model Sonnet
  varsayılan / Opus / Fable. Sistem istemi önbellekli (`cache_control`), istek = sistem + Hakkımda + ozet + son 8 mesaj.
  Günlük token sınırı (varsayılan 300 000) dolunca istek gitmez, "bugünlük yeter". Ayarlar'da bugünkü token
  (giriş/çıkış/önbellek) ve sohbet süresi; "Console'da aylık harcama limiti koy" uyarısı.
- **İkinci görüş:** yalnız düğmeyle; geçmişsiz bağımsız istek (ozet + son mesaj), farklı Claude kademesi ya da
  yerel ağdaki Ollama (uyku verisi Ollama'ya gitmez). Başka şirket API'si yok.
- **Sistem istemi** `koc_sistem_istemi.dart`: `eski/CLAUDE.md` davranış kuralları + görevdeki "Genel sohbet." ve
  "Hakkımda." paragrafları aynen. Kişisel bölümler (Ben, Amaçlarım, kişiler, şehir) KODA YAZILMADI (depo uzak
  sunucuya gidiyor); bunlar Hakkımda ekranına Ahmet'in kendisi ekleyebilir.
- **Hakkımda:** ekle/düzenle/sil/gizle; koçun önerileri onaysız eklenmez. Sohbet geçmişi yerel, eşitlenir, gizlenebilir.
- API anahtarı yalnız `ApiKeyStore`'da (değişmedi); koç kodu anahtar deposunu görmez; hijyen testi koçu da tarar.
- Testler: `test/koc/` (≈90 test: şema/göç, eşitleme, domain, veri, CLI/MCP, denetleyici, rapor süzgeci, arayüz).
  Tam takım 1614/1614, analiz temiz. İnceleyici iki gerçek sızıntı buldu (rapor sağlayıcısı, `sorgu` yan tabloları),
  düzeltildi.
- Yapılmayan: masaüstünde Koç sekmesi yok (Linux Ayarlar'da kart görünür). Önbellek alt sınırı modele göre
  değişebilir: ilk gerçek konuşmada Ayarlar'da `önbellek okuma > 0` görülmeli (Ahmet'in denemesi).

## G4: Koçtan gelen mesajlar (v9.26.0+90, şema 25)
- Yerel bildirim, şablonla, **LLM çağrısı yok**. Yeni paket yok (`flutter_local_notifications` zaten vardı).
- Kurallar saf Dart `koc_mesaj_kurallari.dart` (43 test): günde ≤3; sessiz saat 23:30–07:00 (ayarlanır, gece
  yarısını aşar, KESİN: yatma saati sessiz saate düşerse hatırlatma gelmez, kart uyarır); yatma hatırlatması tek
  mesaj, sessiz kanal (ses/titreşim yok, ekranı açtırmaz), sonrasında o gece mesaj yok; cevapsız mesajdan sonra aynı
  gün tekrar sorma; art arda 2 cevapsızdan sonra 24 saat sus; "3 gün sus" tek dokunuş. Tetikleyiciler: 48 sa Anlık
  yok, akşam plan engeli (hedefin <%50'si), kısa uyku (sabah), hedef geçildi. Şablonlar tek cümle, suçlamasız
  (yasak sözcük testi); uyku şablonu sayı içermez.
- Arka plan işi yok: uygulama öne/arka plana geçerken ve veri değişince önümüzdeki 48 saat `zonedSchedule`
  (inexact) ile planlanır; tek sıra (iç içe planlama yok); yalnız gelecekteki bekleyenler iptal edilir.
- Bildirime dokununca Koç sohbeti açılır, bildirim metni sohbete koç mesajı olarak düşer. **Not:** LLM isteği
  dokununca değil, Ahmet ilk cevabı yazınca gider (token tasarrufu; görev metninden küçük sapma — Ahmet farklı
  isterse kolay değişir). Sohbette yatma saati geçmişse koç kısa kesip yatmasını söyler (`gecSaatBaglami`).
- Sağlık verisi yalnız yerel kararda kullanılır; sağlık türevli bildirim metni `saglik.rapora_dahil` kapalıyken
  Claude isteğine girmez.
- Varsayılan: telefonda açık, tablette kapalı (iki cihaz aynı anda mesaj atmasın). Ayarlar: aç/kapat, sıklık,
  sessiz saatler, yatma saati, günlük hedef, "3 gün sus", planlanan mesajlar önizlemesi.
- Testler: kurallar 43, servis/depo 23+, arayüz 9; tam takım 1700/1700, analiz temiz. İnceleyici bulguları
  (sağlık sızıntısı, eşzamanlı planlama, gösterilmiş bildirimin iptali, yatma/sessiz saat, soğuk başlangıç,
  tablo büyümesi) düzeltildi.
- Gerçek cihazda bildirim zamanlaması DENENMEDİ (cihaz bağlı değildi).

## G1 sonra ölçümü (tablet, 9.26.0 profile, `com.kocum.kocum.gece`)
| | Önce 9.23.1 | Sonra 9.26.0 |
|---|---|---|
| Swipe ortasında (0,7 sn) çizgi | YOK | VAR (çizginin büyük kısmı canlı görünüyor) |
| Kare (3 swipe, ~4,5 sn) | 21 | 21 |
| Janky | %0 | %4,8 (1 kare) |
| p50 / p90 / p99 | 7 / 11 / 11 ms | 8 / 25 / 25 ms |
| High input latency | 14 | 18 |
- `KocumInk` (tanı açıkken): `yerel giris->vsync ms=` 3–16 (ort. ~12 ms), 180 nokta / 1502 ms. Islak çizgiyi yerel
  Ink ön tamponu çizdiği için Flutter kare sayısı değişmiyor; adb'nin yapay kalemi olayları toplu verdiği için
  sayılar gerçek kalemden kötü olabilir.
- G1b tablette: "+" geçerli sayfanın altına ekledi, kaydırma yerinde kaldı, yeni sayfaya çizilebildi.
- Hata/çökme/göç kaydı yok. Ekran görüntüleri oturum geçici klasöründe (`g1_sonra/`).
- Tablette kalan: "1-dyk" sayfasında sağ altta 3 deneme çizgisi (önceki ölçümden de 3 tane) — elle silinmeli.

## G5: Kurulum
- `tool/kur_hepsi.sh`: cihazları bulur, APK derler (`--derleme-yok` ile atlar), `adb -s <seri> install -r`, açar,
  logcat'te göç hatası arar. Telefon yalnız `--telefon-yedek-alindi` ile; tablet `KOCUM_TABLETLER` ya da sistem
  "tablet" özelliğiyle tanınır. `uninstall`/`pm clear` yok; imza uyuşmazlığında durur.
- Sürümler:
  | Cihaz | Paket | Sürüm | Şema |
  |---|---|---|---|
  | Tablet (<tablet-seri>) | `com.kocum.kocum.gece` (profile) | 9.26.0+90 | 25 (göç hatasız) |
  | Bilgisayar | `~/.local/opt/kocum` | 9.26.0+90 | 25 (ilk açılışta göç eder; ben açmadım) |
  | Telefon (<telefon-seri>) | `com.kocum.kocum` (release) | KURULMADI: Ahmet "yedek aldım" dedi ama telefon USB'ye bağlı değildi | — |
- Telefon bağlanınca: `tool/kur_hepsi.sh --telefon-yedek-alindi --derleme-yok` (release APK hazır:
  `build/app/outputs/flutter-apk/app-release.apk`). Not: betik bağlı tablete de release paketini (`com.kocum.kocum`,
  ayrı ve boş uygulama) kurar; istemiyorsan tableti çıkar ya da `KOCUM_TABLETLER=yok` ver.
- **Önemli:** 9.24+ sürüm denetimi yüzünden 9.23.x çalıştıran cihazla eşitleme durur; hepsini 9.26.0 yap.

## Ahmet'in elle denemesi gerekenler
1. Tablette gerçek kalemle hızlı yazı: ıslak çizgi kalemi izliyor mu, kalkınca titreme/kayma/çift çizgi var mı;
   yakınlaştırılmış sayfada; avuç teması.
2. "+ sayfa" davranışı istediğin gibi mi (akışta yeni sayfaya kaymaması doğru mu?).
3. Koç sekmesi: Ayarlar'a API anahtarı gir, Console'da aylık harcama limiti koy; bir iki mesaj sonra Ayarlar'da
   "önbellek okuma" > 0 mı (önbellek çalışıyor mu); "İkinci görüş"; Hakkımda önerisi "Ekle".
4. Koç mesajları (telefonda): yatma saatini ayarla, bildirim geliyor mu, dokununca sohbet açılıyor mu; "3 gün sus".
5. Eşitleme: telefon↔tablet ve tablet↔bilgisayar (hepsi 9.26.0); alıcı "kod göster" ile açılır, bitince kapanır.
6. Bilgisayarda Koçum'u aç (şema 25'e göç eder).
