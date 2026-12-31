# Koçum: proje notları (Claude Code için)

YKS'ye hazırlanan bir öğrencinin kişisel çalışma uygulaması. Flutter, Android.
Veriler yalnızca telefonda (sunucu yok). Arayüz, yorumlar ve commit mesajları
**Türkçe**. Kullanıcı (geliştirici aynı zamanda öğrenci) kısa, sade Türkçe ister.

**Sıradaki büyük iş:** tablet + PDF modu. Ayrıntılı tarif:
[`docs/TABLET_PDF.md`](docs/TABLET_PDF.md). Telefon akışı bozulmadan eklenir.
**I. Benzer sorularda gelişim** ("bu hatayı öğrendim mi?") v9.27.0'da yazıldı (telefon konu düzeyi, tablet
soru düzeyi; `solved_questions`, şema 26); cihazda denenmedi, ayrıntı `docs/TABLET_RAPORU.md` "I1–I3b-2".

## Mimari

- Riverpod (durum), Drift/SQLite (veritabanı), go_router (gezinme).
- Özellik klasörleri `lib/features/<özellik>/{domain,data,presentation}`.
  Domain saf Dart: test edilebilir, Flutter'a bağlı değil.
- Ortak: `lib/core/` (database, media, export, text, notifications, di).
- Önemli yerler:
  - `core/database/` tablolar ve göçler (`schemaVersion` şu an 37)
  - `solved_questions` (şema 26): tablette çözülen soru kaydı (bölüm I girdisi). GİZLİ KURAL: koç/MCP bu tabloyu
    okursa `questionId` gizli (`koc_gizli`) bir karta aitse satırın metni ve konusu çıkmaz. Şimdilik koç/MCP okumuyor.
  - `core/ledger/` değişiklik defteri: HLC, SQLite tetikleyicileri, uygulama/çakışma/geri alma
    (`LedgerService`). Her senkron tablosu tetikleyiciyle deftere yazılır; ayrıntı
    `docs/KABLOSUZ_AKTARIM.md`
  - `features/handwriting/` el yazısı -> metin (ML Kit Digital Ink, `tr-TR`, model ~20 MB ilk
    kullanımda indirilir, APK'ya gömülmez; yalnız Android, masaüstünde tanıyıcı `Unsupported`).
    Domain: satır gruplama (`line_grouping.dart`), tanıyıcı arayüzü, sayfa metni, `strokeSignature`.
    Metin `ink_page_text` tablosunda TÜREV veridir (id = sayfa kimliği); çizgilere dokunulmaz.
    Drift akış tuzağı: önbellek anahtarı yalnız SQL metni; düz `SELECT 1` akışları çakışır
  - **v10.5 notu:** aşağıdaki tablet defteri ve eşitleme kodu telefon sürümünden çıkarıldı (main dalında ve
    geçmişte duruyor); tabloları şemada ve yedekte kalır, silme.
  - `features/notes/` (v23, şema 23): defter klasörleri (`ink_folders`, defterde `folderId`), sayfa
    başlığı/`konuId` (MEB konu eşleme)/`parentPageId` (alt sayfa)/Pano konumu (`boardX|Y|W|H`),
    sayfa bağlantıları (`ink_page_links`: link|child|konu), sayfa öğeleri (`ink_page_items`: metin
    kutusu, görsel; görsel yolu AYRI `mediaPath` sütunu: JSON içinde kaçışlı kalırsa kablosuz aktarım
    fotoğrafı fark etmez). Depolar `notes/data/ink_{folder,board,page_item}_repository.dart`,
    `curriculum_notebook_service.dart`, `page_image_store.dart`; saf Dart `domain/board_layout.dart`,
    `page_item_geometry.dart`, `page_board.dart`. Görsel dosyası ASLA silinmez (öğe silinince de).
    Klasör silinince defter/alt klasör ebeveyne çıkar (gizlenmez). Ayrıntı `docs/TABLET_RAPORU.md` "T7 veri".
  - `features/koc/` koç (v9.25 şema 24, v9.26 şema 25; ayrıntı aşağıda "Koç" ve "Koç mesajları")
  - `features/anlik/` anlık notlar, ortak etiketler, kişiler (`((etiket))`, `@kişi`)
  - `features/ledger/` Claude'un değişiklikleri, çakışmalar, silme önerileri ekranları
  - `lib/cli/` + `bin/kocum.dart`: Claude'un veriye eli (`docs/KOCUM_ARACI.md`)
  - `lib/desktop/entry/` bilgisayarda veri girişi sayfaları (soru, kitaplar, optik,
    denemeler, oturumlar, planlar)
  - `features/question_bank/` soru kartları, defter, optik, akıllı arama
  - `features/ocr/` fotoğraftan okuma (ML Kit), sayfa okuyucu
    (`domain/reader/page_reader.dart`: soru, kök, öncül, şık; konuma göre),
    şekil bulucu (`figure_detector.dart`), otomatik etiket (`auto_tags.dart`,
    sözlük `assets/meb/konu_sozlugu.json`)
  - `features/dashboard/` derin analiz, soru kökü analizi, Claude raporu
  - `features/library/` kitaplar ve kitap haritası (şablonlar `assets/templates/`)
  - `features/mock_exam/` denemeler, karne PDF içe aktarma
  - `core/media/` fotoğraf akışı: çekim, kırpma, arka planda sıkıştırma,
    uygulama içi hızlı kamera (performans modu)
- Android projesi depoda **yok**; derlemede `flutter create` ile üretilir ve
  `tool/patch_android.dart` ile ayarlanır (imza, R8 kuralları, izinler, GenAI
  köprüsü). Android'e ait her değişiklik bu betikten yapılır, testli saf
  fonksiyonlar `tool/*_patch.dart` içinde.

## Komutlar

```bash
flutter pub get
# Android iskeleti yoksa (bir kez):
flutter create --org com.kocum --project-name kocum --platforms android /tmp/iskelet
cp -r /tmp/iskelet/android ./android
dart tool/patch_android.dart
dart run build_runner build --delete-conflicting-outputs   # Drift kodu
flutter analyze
flutter test                                              # derlemeyi kapılar
flutter build apk --release --target-platform android-arm64
```

CI (`.github/workflows`) aynı adımları izler; **testler geçmezse APK üretilmez**.

### Bilgisayar uygulaması (Linux)

Aynı depo, Flutter Linux hedefi. `lib/main.dart` tek dalla `lib/desktop/`
köküne geçer; platform kontrolü YALNIZCA `lib/app/platform.dart`'ta.

Kısa yol: `tool/setup_linux.sh` (iskelet + paketler + kod), `tool/install_linux.sh`
(menüye kurar). CI: `.github/workflows/build-linux.yml`. Ayrıntı: `docs/MASAUSTU.md`.

```bash
flutter config --no-enable-android --no-enable-web --enable-linux-desktop
flutter create --org com.kocum --project-name kocum --platforms linux /tmp/iskelet  # linux/ yoksa
cp -r /tmp/iskelet/linux ./linux
flutter run -d linux
flutter build linux --release      # build/linux/x64/release/bundle/kocum
```

- Veriler `~/.local/share/<uygulama kimliği>/` altında (Belgeler'e yazılmaz).
- Telefon verisi yedek ZIP'indeki `kocum.db` ile satır satır birleşir
  (`lib/desktop/import/`): telefon kazanır, hiçbir şey sessizce silinmez,
  `app_meta` alınmaz. Bilgisayarın kendi ayarları `app_meta`'da `masaustu.`
  önekiyle.
- Masaüstünde telefonun arka plan işleri (metin okuma, kamera, hatırlatıcı)
  başlamaz; masaüstü ekranları `sessionChronometerProvider` ve
  `reminderServiceProvider` okumamalı (override edilmezler).
- Yeni paket eklerken Android derlemesini de düşün: `pubspec.yaml` ortaktır.

### Kablosuz aktarım (telefon → bilgisayar, yerel ağ)

- Ortak sözleşme ve kurallar `lib/features/sync/domain/` (saf Dart);
  telefon istemcisi `lib/features/sync/data/`, bilgisayar sunucusu
  `lib/desktop/sync/data/sync_server.dart`. Yeni paket yok; `crypto`
  (HMAC/SHA-256) zaten `uuid` üzerinden gelir.
- Eşleştirme: bilgisayar ekranında 6 haneli tek seferlik kod (5 dk, 5 hak).
  Anahtar Diffie-Hellman (RFC 7919 ffdhe2048) + kodla iki tarafta ayrı
  hesaplanır, ağdan geçmez. Her istek HMAC imzalı ve sıra numaralı.
- Kısıtlar: bir alıcıya en çok 4 cihaz (`SyncLimits.maxDevices`), bir istemci en çok 4 eşle (`SyncLimits.maxPeers`);
  yalnızca Android telefon/tablet İSTEMCİ olarak eşleşir; ALICI Linux bilgisayar ya da (v9.23) EKRANI AÇIKKEN
  Android telefon/tablet olabilir (`acceptedComputerPlatforms = {linux, android}`; Windows yok). Gerekçe: her cihaz
  ayrı ayrı eşleşebilsin (telefon↔tablet, tablet↔bilgisayar, telefon↔bilgisayar); güvenlik kuralları aynı kalır
  (aynı `SyncServer`, aynı kod/imza/Host/yerel ağ denetimleri). Android alıcının ek sınırları: arka plan servisi YOK
  (`ReceiveController` ön plandayken dinler, `paused/hidden`da durur, eşleşmeler kalır), tam yedek ZIP'i almaz (404,
  `importBackup == null`); yalnızca yerel ağ adresleri
  (100.64/10 ve 127.0.0.1 hayır); tarayıcı başlıkları ve alan adıyla Host
  reddedilir; yalnızca `questions|solutions|notes/yyyy/mm/ad.uzantı`
  fotoğrafları yazılır. Genel okuma/listeleme isteği yoktur; yalnızca üç dar istisna
  var: `fotograf-al` (bilgisayarın defterinde ya da tam durum sayfalarında geçen, kurala
  uyan tek fotoğraf), imzalı gövdesiz "bu PDF özeti var mı?" sorusu (tek özet, imza şart)
  ve `pdf-al` (imzalı; ad `^[0-9a-f]{64}\.pdf$`; yalnızca bilgisayarın `pdf_documents`
  satırında geçen özet; 300 MB; symlink reddi). Gerekçe: üçü de istemcinin ZATEN bildiği
  tek bir kimliği ister (yol/özet), liste vermez, kimlik bilgisayarın kendi kaydında
  geçmiyorsa 404 (varlık sızmaz); `pdf-al` ayrıca adın SHA-256'sı ile istemcide doğrulanır.
- Çok eş (v9.23): bilgisayar tek merkez olmak zorunda değil. Her cihaz hem istemci hem alıcı olabilir
  ve en çok 4 eşe bağlanır (`PhoneSyncStore.computers()`, `esitleme.json` `esler:`; eski `bilgisayar:` kaydı
  göçer, `eskiImlec` bayrağı). Sunucu `features/sync/data/sync_server.dart` + `server_sync_store.dart` (ortak;
  `desktop/sync/data/*` yalnız `export`); Android alıcı deposu `alici.json` (istemci `esitleme.json`'dan ayrı,
  ikisi de veritabanı DIŞI). İmleçler EŞ BAŞINA (`gonderilen_sira:<eşKimliği>`, `alinan_sira:…`, tam durum
  anahtarları, `es_defter_kimligi:…`); istemci de ARACI olur (`LedgerSync(scope: eşKimliği)`: eşin kendi satırları
  hariç hepsi aktarılır, `relayExcept`). Yankı/döngü: kimlikten tekilleştirme (`degisiklikler.id`) + eşin kendi
  satırı süzgeci + uygulanan aralık `(from,to]` o eşe geri verilmez (`applyRemoteRanged`, aynı işlemde okunur;
  `pendingFor(skipAfter/skipUpTo)`); üçüncü yoldan gelen kopya yalnız bir kez "zaten vardı" olur. Android alıcıya
  tam durum iki yönlüdür (çek: `anlik`; ver: `anlikGonder` → `applySnapshot`, yalnız eksik satır, deftere işlenmez);
  tam durumla gelen satırlar deftere girmediği için başka eşe aktarılmaz. Yeni eş: `LedgerSync.markNewPeer`.
  Testler `test/sync_p2p_test.dart`, `test/sync_receive_controller_test.dart`.
- Merkez (v9.15 hâli, hâlâ geçerli kullanım): bilgisayar telefon ve tablet arasında aracı olabilir
  (doğrudan telefon↔tablet eşleşmesi v9.23'ten beri de mümkün, zorunlu değil). Çok cihaz (v9.15): en çok 4 cihaz AYNI ANDA eşleşik; her birinin kendi
  anahtarı, kimliği, oturumu (cihaz başına tek) ve sıra sayacı var (`SyncServer._sessions`,
  `DesktopSyncStore.devices()`); cihaz kaldırmak öbürlerini etkilemez, yeni cihaz eklemek
  kopartmaz. Eşzamanlı istekler sunucuda yalnızca veritabanı bölümünde sıraya girer
  (`_dbLock`). Eski tek cihaz `esitleme.json` (`telefon:`) okunurken `cihazlar:` listesine
  taşınır. Bilgisayar aldığı satırları özgün kimlikle öbürüne de verir
  (`pendingFor(relayExcept:)`). Testler `test/sync_hub_test.dart`, `test/sync_multi_device_test.dart`.
- Tam durum (v9.15): yeni eşleşen cihaz `LedgerRequest.snapshotCursor` ile bilgisayarın
  senkron tablolarındaki TÜM güncel satırları sayfa sayfa alır (`LedgerService.snapshotPage`,
  aynı imzalı `degisiklikler` alışverişi; yeni uç yok). Bu sırada defter geçmişi yeniden
  oynatılmaz; bitince `alinan_sira` bilgisayarın başlangıçtaki sırasına çekilir. Cihaz yalnızca
  EKSİK satırı ekler (`applySnapshot`: var olana dokunmaz, `sil` kaydı olan geri gelmez,
  deftere işlenmez). Bayrak: `keyNeedSnapshot`; yeni eşleşmede ve "Bilgisayardaki her şeyi
  yeniden al" düğmesinde kurulur. Eski (v9.14) eşleşmeler kendiliğinden almaz.
- PDF dosyası (isteğe bağlı, iki ayar da varsayılan KAPALI): cihaz → bilgisayar
  `PUT /kocum/v1/pdf` (ad `^[0-9a-f]{64}\.pdf$`, `pdfs/<sha256>.pdf`, sha256 iki uçta, 300 MB,
  `.part`+atomik ad, gövdesiz PUT = "bu özet var mı"; "PDF dosyalarını da gönder");
  bilgisayar → cihaz `POST /kocum/v1/pdf-al` ("PDF'leri bilgisayardan al"; `PdfPull`,
  kaldığı yerden devam, sha256 doğrulaması istemcide). Testler `test/sync_pdf_test.dart`,
  `test/sync_multi_device_test.dart` (`pdf-al` güvenlik testleri).
- Anahtarlar veritabanında değil ayrı dosyada (`esitleme.json`): telefonun
  veritabanı kopyası bilgisayara ve yedeklere gider, anahtar gitmemeli.
- Veri içeriği ŞİFRELİ (protokol sürüm 2, v9.23.1): ChaCha20-Poly1305 + HKDF, ileti başına anahtar, 64 KiB parçalı akış
  (`features/sync/domain/sync_cipher.dart`, `pointycastle` MIT); imza ve sıra korunur; eski sürümle şifresize düşülmez ("Diğer
  cihazı güncelleyin"). Düz kalanlar ve ayrıntı `docs/KABLOSUZ_AKTARIM.md` "Şifreleme (sürüm 2)". Ortak Wi-Fi'da üst veri görünür.
- Sürüm/şema denetimi (v9.24): `merhaba`/`eslesme`/`oturum` `uygulamaSurumu` + `sema` taşır; tutmazsa (ya da alan yoksa) `SyncVersionMismatch`
  (`checkPeerVersion`, saf), istemci `hello`dan sonra DURUR, alıcı 409 + `rejected` olayı; eş kartında kalıcı "Sürüm uyuşmuyor". `kocumAppVersion`
  (`lib/core/app_version.dart`) `pubspec.yaml` ile aynı tutulur (test sınar): sürüm artırırken ikisini birlikte değiştir.
- Android alıcı tek oturumlu (`maxActiveSessions`, 409 meşgul), açılışta kendiliğinden başlamaz, `POST /kocum/v1/bitti` ya da 3 dk boşta ile
  kapanır ("açık" tercihi kalkar); Linux sürekli dinler, çok oturum. Fotoğraflar SHA-256 ile tekilleşir (`MediaEntry.sha256`, `LocalMedia`,
  `MediaHashCache`; başka yolda aynı içerik yerelde kopyalanır, hedef doluysa yazılmaz). Ayrıntı `docs/KABLOSUZ_AKTARIM.md`.
- Testler `test/sync_*_test.dart`: gerçek sunucu ve istemci 127.0.0.1'de;
  geri döngü yalnızca `allowLoopback: true` ile açılır.
- Android'de INTERNET izni `tool/network_patch.dart` ile eklenir.

### Uyku, stres, hareket (v10.4, şema 32)

- `features/saglik/`: `saglik_gunluk` (gün + kaynak tekil; YEREL: deftere ve eşitlemeye girmez, yedeğe girer). Eski `saglik_stres` ve
  `saglik_uyku_oturum` tabloları durur ama yazılmaz. Kaynaklar birbirinin üstüne yazmaz; geçerli olan: `manuel` > `ekran_goruntusu` >
  `health_connect` (`saglikKaynakSirasi` ve SQL karşılığı `saglikKaynakSirasiSql`, ikisi aynı kalmalı).
- **Paylaşım kapalı başlar.** `app_meta` `saglik.koc` (`uyku`, `hareket`). Kapalı tür okunmaz ve isteğe girmez; kapatılınca yarım istek de bırakılır.
- Health Connect: `tool/health_patch.dart` (Kotlin kanalı `kocum/health`, salt okuma; uyku, adım, egzersiz). Android 14+ izni `requestPermissions`
  ile istenir: connect-client sözleşmesi FlutterActivity ile orada ÇALIŞMAZ. Health Connect'te STRES türü yoktur.
- Huawei Sağlık bazı sürüm ve bölgelerde Health Connect'e uyku yazabiliyor (Ben > Gizlilik yönetimi); yazmıyorsa yol ekran görüntüsüdür:
  koç aracı `uyku_stres_yaz` okur, sohbette "Düzelt" ile `SaglikScreen` açılır (defterde olmadığından "Geri al" yoktur).

### Ekran süresi (v10.4)

`ekran_suresi.baglam`: `gun` (son günlerin toplamı, uygulama uygulama), `etut`, `oturum`. `gun` satırı çizelgeye girmez. Koç mesajından hemen önce
ölçülür (`kocEkranOzeti`); izin kapalıysa bağlam bunu söyler. Android ayrıntılı kaydı birkaç gün tutar: geçmişten en çok `olculenGecmisGun` gün okunur.

## Bildirim, alarm, koçun kendi işleri (v10.5, şema 33)

Plan `docs/PLAN_10_5.md`, seslerin kaynağı `docs/SESLER.md`, gerçek Android denemesi `tool/emulator/dene.py`.
- **İzin** hoş geldin ekranından sonra bir kez istenir; kapalıyken Bugün'de kırmızı kart durur. `BildirimlerScreen` telefonun neyi kapattığını gösterir.
- **Alarm** eklentiyle değil kendi Kotlin servisimizle çalar (`tool/alarm_patch.dart`, kanal `kocum/alarm`). Koçun ve planın KENDİ önerdiği alarm `bekliyor`
  durur; telefondaki Evet açar, Hayır siler, Claude'a istek gitmez. Öğrencinin istediği alarm (`alarm_kur` `istendi`) hemen açılır. Süren oturum alarmı en çok 4 saat susturur (unutulan oturum).
- **Planlama tek sıradan** geçer (`IsSirasi`): `kocYenidenPlanla`, `alarmlariKur`, `hatirlatmalariKur` üst üste binmez.
- **Koçun soruları** saatten değil olaydan doğar (`koc_sorular.dart`), metin telefonda yazılır. Bekleyen soru varken ve son sorudan sonraki 20 dk
  yeni olay sorulmaz; istisnalar az önce biten oturum ve çıkış soruları ("Çıkış soruları ve ses").
- **`<kayit>`:** koçun yazan işleri API aracı DEĞİLDİR; yanıtın SONUNDAKİ satır satır JSON'dur (`koc_kayit.dart`), telefon çalıştırır, ikinci istek
  gitmez. Yanıtın ortasındaki bölüm çalışmaz (dosyadan alıntı kayıt olamaz); öğrenci metni ve dosya içeriği `zamanTaklitsiz`den geçer.
  Yeni kayıt türü `kocKayitTanimlari`na eklenir; sözdizimi, bir rehbere (`KocRehberi.kayitlar`) yazıldıysa oraya, yazılmadıysa her istekte giden çekirdeğe girer. API'ye tek araç (`oku`) gider.
- **İstek:** kısa çekirdek kurallar (sabit, İngilizce), `yavas` (Hakkımda, hedef, bilgi), konuşma, `degisken` (bu mesaja göre seçilen rapor ve rehberler). Ayrıntı: "Koçun harcaması".
  Kimlikler son 6 karaktere kısalır (`kisa_kimlik.dart`). Ölçüm: `test/olcum`.
- `koc_gunluk` (koçun takvimi, defterde), `oturum_planlari`, `alarmlar`, `soru_ozetleri` (yalnız koçun gördüğü soru tarifi, ek ve kutu). Mesaj koçtan
  gizlenince ondan çıkan soru kartları da gizlenir, notları koça gitmez.

## Uzun vadeli görevler, günün raporu, Alarmlar, yönerge (v10.6, şema 34)

- **`uzun_gorevler`** (senkron): adımlar ve gelişmeler JSON sütununda; sıradaki adım = ilk bitmemiş adım. Koç `uzun_gorev_yaz` ile yazar;
  durgun görevi `merakAdaylari` telefonda sorar. Satır silinmez, durumu `iptal` olur. Son günü olanlar ödevlerin hatırlatma düzenine girer.
- **Günün raporu** (`domain/gun_raporu.dart`) telefonda yazılır, Claude'a istek gitmez: gün ilk açılınca ve okul çıkışından 10 dk sonra ilk
  açılınca, birer kez (`app_meta` `koc.rapor`). Rapor soru sormaz; ödevi `okulSorusu` sorar. İsteğe raporun yalnız kısa hâli girer.
- **Alarm türleri** `ders|uyanma|diger`. Ders alarmı satır değildir (çalışma saatleri + `AlarmAyarlari.dersAcik`); varsayılan uyanma alarmı
  `alarm-uyanma` satırıdır, silinmez. Ses metin anahtarıdır: `yok` (varsayılan), `dosya:<medya yolu>`, hazır ses. Uyanma alarmı 5 dk sürer,
  çalarken gelen alarm sıraya girer, "Bugün sustur" onu susturmaz. Flaş saniyede bir yanar; daha hızlısı nöbet tetikleyebilir.
  Sınır: gece kendiliğinden yeniden başlayan telefon, kilidi bir kez açılmadan alarm kurmaz (Direct Boot yok).
- **Bildirim simgesi** tek renk ve saydam `ic_bildirim` olmalı (`tool/make_icon.py`); renkli uygulama simgesi durum çubuğunda boş kare görünür.
- **Yönerge:** `koc_sistem_istemi.dart` ikiye ayrılır. `kocYonergeOzgun`/`kocYonergeIngilizce` (davranış) öğrencinindir: `app_meta` `koc.yonerge`,
  güncelleme ezmez, Sıfırla siler; değişmediyse İngilizcesi gider. `kocTeknikKurallar` (kayıt, araç, zaman, veri, güvenlik) düzenlenmez.
  Davranış metninin Türkçesi ile İngilizcesi birlikte değişir. Yeni bir kural uygulamanın çalışmasını etkiliyorsa teknik bölüme yazılır.

## Uygulama kapalıyken kontrol, odak modu, el sıkışma (v10.8, şema 35)

- **Kontrol** (`koc_kontrol.dart` kurallar, `koc_kontrol_servisi.dart`, `koc_kontrol_girisi.dart`, `tool/kontrol_patch.dart`): sunucu yok. Yerel alarm vakti gelince
  kısa bir iş ekransız Flutter motoruyla `kocKontrolGirisi`ni çalıştırır; ekran süresi, ödev ve çalışma saatini telefonun kendisi ölçer, TOKEN HARCAMAZ. Yalnız
  söylenecek bir şey (`Bulgu`: donus, odev, telefon) varsa Claude'a TEK, araçsız, geçmişsiz istek gider (`kontrolIstemi`). Ağ, anahtar ya da token yoksa ve
  son üç kontrol mesajı okunmadıysa hazır metin yazılır. İstek içeriğine sohbet geçmişi, uyku ve gizli kayıt eklenmez.
- **Veritabanını iki motor açmaz.** Arayüz süreçteyse kontrolü o yapar (`kocum/kontrol`); arayüz açılırken süren kontrol `dur` ile bırakılır (`arayuzBasliyor`,
  `main()`de veritabanından ÖNCE). Bekleyen geri yükleme varken kontrol çalışmaz.
- **Vakitler:** okuldan eve varınca (`evVarisDk`; yalnız çıkış sorusu kapandıysa), akşam ödevi, arada yarım saatte bir. Meşgulken (`mesgulBitisi`), sessiz saatte ve nöbet uyarırken alarm da
  mesaj da yok. Mesaj sınırları `kocMesajKarari`ndadır.
- Android gecikmesi `adb logcat -s KocumKontrol`de okunur (`gecikme_sn`). Ağır pil kısıtlamasında iş gecikir; bir saatlik yedek alarm işten önce kurulur.
- **Odak modu** (`nobetPencereleri` `engel`, `NobetAyari.odak`, açık gelir) nöbet servisindedir: takvimdeki ders, etüt ve DYK saatlerinde (her kalem kendi gününün saatiyle,
  teneffüs boş) ve hafta sonu uyanmadan 12:00'ye kadar kendi açılır; seçilen uygulama öne gelince HER seferinde ana ekrana çıkarır. SESSİZDİR: ses, titreşim, flaş yok, bildirimi
  `kocum_odak` (düşük önem); bu saatlerde nöbet de uyarmaz. Uygulama listesi boş gelir. Aramalar, mesaj, WhatsApp, ayarlar, saat ve Koçum kapatılamaz (`kapatilamaz`,
  `odaktaHepAcik`); görüşme sürerken kimse çıkarılmaz. "10 dakika ara" ve "Bugünlük kapat" KALMALI. Erişilebilirlik izni KULLANILMAZ (ekrandaki her şeyi okuyabilir).
- **Titreşim** `KocumTitresim`: alarm nitelikli dalga, `iptal` edilene kadar döner. Bildirim kanalının titreşimine güvenme: pil tasarrufunda susar. Kanal kimliği bu yüzden değişti.
- **El sıkışma** `presentation/el_sikisma.dart`: elleri `CustomPainter` çizer (dış görsel yok), ivmeyi izler. Sallayamayan için basılı tutma ve "Dokunarak onayla" KALMALI.

## Çıkış soruları ve ses (v10.14, şema 37)

- **Çıkış soruları** (`SoruOlayi.cikis`): okul ve DYK bitince gün ve ders ders konular, etütten çıkınca ne çalıştığı, yazılınca yanlışlar. Metin, form ve bildirim telefondadır; istek GİTMEZ. Bildirimi
  günlük tavan ve cevapsız kuralı kesmez (`cikisSablonlari`); cevap gelmezse akşam bir kez daha (`:2`). Kontrol bunların yerini almaz: 10.13'e kadar "okuldan geldin" mesajı soruyu susturuyordu.
- **Meşgulken hiçbir koç mesajı yok:** tek ölçü `mesgulBitisi` (ders, DYK, etüt, yemek, uyku ve kısa araları; program yoksa hafta içi 08:00–16:00). Yeni bir bildirim yolu eklenirse buraya sorar.
  Tutulan soru meşguliyet bitince BİR kez gider; plan yenilenince kaybolmaz (`KocMesajGirdiOkuyucu` `ekle`), iki soru arası en az `enAzAra`. Bütün günü `test/koc/cikis_benzetim_test.dart` sınar.
- Saati girilmemiş okul, DYK ve etüt Bugün'de sorulur (`SaatEksikKarti`); onsuz ne çıkışta sorulur ne de içindeyken susulur. Program yoksa okul sorusu 18:00'i bekler (ardında DYK olabilir).
- Uygulama öndeyken pencere bir kez kendiliğinden açılır (`acilacakSoru`, app.dart `_cikisPenceresi`); aynı soru iki kez açılmaz (`kocPenceresi`).
- **Ses** (`lib/features/ses`, `tool/ses_patch.dart`, kanal `kocum/ses`): Android `SpeechRecognizer` ve `TextToSpeech`. Ek paket, sunucu ve ücret yok; ses telefonun hizmetine (çoğu telefonda Google) gider,
  Koçum kaydetmez, Claude'a yalnız yazı gider. Bu, mikrofon izninden ÖNCE söylenir (`sesIzniAl`), kaldırılmaz.
- **Dikte** yazıyı alana koyar, asla göndermez. **Sesli sohbet** (`sesli_sohbet.dart`) açık sohbetin aynısıdır: `gonder(sesli: true)` yalnız değişen bölüme `sesliBaglam`ı ekler. Cevap akarken cümle cümle okunur;
  okunan cümle değişemez (`okunacakCumleler` `suruyor`). İki sessizlikte ve uygulama arkaya gidince mikrofon kapanır.
- Geri yüklemeden sonra `geriYuklemeSonrasi`: bildirim izni yeniden sorulur (her sürüm yeniden kurulum istediği için eski kayıt izni hiç sordurmuyordu).

## MEB kitapları (v10.9, şema 36)

- Koç 28 ders kitabını BİR kez okur (`domain/kitap_okuma.dart`, `kitap_okuma_servisi.dart`, ekran `meb_kitaplari_screen.dart`). Telefon PDF'i yalnız
  `tymm.meb.gov.tr`'den indirir, `kocum/pdf` kanalı sayfaları WebP yapar, 20'şer sayfa Haiku 5.5'e toplu işlemle (yarı fiyat) gider.
- **KİTAP METNİ YASAK:** künye "kısmen de olsa alınıp yayımlanamaz" diyor. PDF, resim, metin ya da çıkan notlar depoya, APK'ya, teste ya da günlüğe girmez.
- **Para:** ücretli istek yalnız `KitapOkuyucu.oku` içinden, yalnız "Oku"/"Devam et"e basılınca gider. Her paketten önce en kötü tutar ayrılır
  (`KitapDeposu.ayir`); ayrılan + harcanan `okumaSiniri` (6 $) aşılmaz. `hesapla` ve `topla` ücretsizdir.
- **İki kez ödenmez:** paket kimliği istek gider gitmez yazılır. Yanıt beklerken kopan istek `gonderiliyor` kalır; Claude'un paket listesine bakılmadan
  yeniden gönderilmez. İlerleme ve notlar yedeğe girer (`kitap_parcalari`, `kitap_notlari`, YEREL).
- Koç notlara `konu_durumu` ile ulaşır (sorulan konunun kitaptaki yeri, önkoşulu, `eksikTahminleri`); her isteğe girmez.

## Günlük çizelge (v10.10, şema 37)

- Araçlar > Günlük çizelge (`gunluk_cizelge.dart`, `KocTakvimiScreen`in ilk sekmesi): bir günün her şeyi saat sırasıyla tek yerde. Eskiden koçun gizli
  çizelgesiydi; artık öğrenci görür, ekler, düzeltir, siler.
- **GÖRÜNÜMDÜR, kopya tutulmaz** (`domain/gun_cizelgesi.dart`, `KocCizelgeDeposu.gun`): dersler takvimden + `okulda_islenen` (şema 37: `bas_dk`, `bit_dk`), etüt ve plan
  `oturum_planlari`, oturumlar `study_sessions`, geri kalanı `koc_cizelge` blokları; saati bilinmeyenler ve `koc_gunluk` notları altta. `koc_cizelge`deki `oturum:` ve
  `ekran:` kimlikli satırlar yalnız dışa aktarma içindir, burada süzülür. Yeni bir kayıt türü eklenirse buraya kaynak olarak bağlanır, ikinci kez yazdırılmaz.
- Ne işlendiği yazılmamış program dersi yalnız son 7 günde görünür (`cizelgeProgramGunu`): eski günlerin programı bugünkünden farklı olabilir.
- Koça `cizelgeMetni` gider: son 24 saat, etütlerin içeriği hariç (o "Çalışma saatleri"nde). Eski gün `gunluk_oku` (bas = bit) ile.

## Günlük plan, sıradaki konu, verim (v10.15)

Hepsi telefonda hesaplanır, Claude'a ek istek gitmez.
- `domain/gunluk_plan.dart`: günlük plan bildirimi (`MesajSablonu.plan`, soru sayılmaz; `KocMesajAyarlari.planDk`, varsayılan 17:30), "ne çalışayım" yerel cevabı, okul/DYK formu sonrası kısa sonuç.
- `domain/konu_sirasi.dart`: MEB 11 şablonlarının sırasından "sırada muhtemelen"; eşleşme yoksa tahmin etmez. TYT konu eşlemesi YOK (güvenilir konu listesi depoda yok).
- `domain/verim.dart`: kitap zorluğu ve saat verimi (Günlük çizelge > Verim). Eşik altında hüküm yok.

## Koçun harcaması (v10.13)

Öğrencinin isteği: yapabildiğini program yapsın; koç kuralları ve raporları sürekli okumasın; önbellek yalnız gereken mesajda kullanılsın.

- **Önce telefon** (`koc_yerel_cevap.dart`, ayar `KocAyarlari.yerel`): mesajın TAMAMI tanınan bir kalıpsa (alarm kur, hangi dersler var, ödevlerim neler, bugün kaç saat çalıştım, telefonda ne kadar kaldım, "23 30 da yattım 6 45 te
  kalktım", teşekkür) kayıtlardan cevaplar; Claude'a istek gitmez. İçinde başka söz varsa koça gider. Yeni kalıp eklenirken "yanlış yakalama" örnekleri de test edilir. Etüt ve ödev hatırlatmaları da hazır metindir.
- **Seçim telefonda** (`koc_secim.dart`, `gerekenler`): kelime köklerine göre tam gidecek raporlar (`KocRaporu`) ve kural rehberleri (`KocRehberi`). Gerisi başlıktır; koç gerekirse `oku` ile (rehber, rapor) açar, bu bir istek daha demektir.
  Güvenlik, veri, zaman kuralları ve koçun sınırları HER ZAMAN çekirdektedir (`kocTeknikKurallarKur`); rehbere taşınmaz.
- **Hangi model** (`koc_yol.dart`, ayar `KocAyarlari.duzen`): kararı telefon verir. "Dengeli" (varsayılan) günlük mesajı Haiku'ya, soru çözümünü, konu anlatımını, planı, dosyalı ve uzun mesajı `model`e (Sonnet) yollar; "En ucuz"
  hepsini Haiku'ya; "Hep güçlü" hepsini `model`e. Üzgün ya da zor durumdaki öğrenci HER düzende güçlü modele gider (`_agir`) ve konuşma `agirSurer` boyunca orada kalır; çözülen sorunun devamı da (`_soruDevami`). Okul, DYK ve etütte ne yapıldığı da güçlü modelde yazılır (`_gunAnlatimi`): küçük modelin bu kayıttaki doğruluğu canlı denenmedi. Küçük model zorlanırsa ("En ucuz"da yalnız zor durumda, `devretKurali`) `oku {"ad":"devret"}` (genelde `devret`) çağırır: yazdığı atılır, mesaj baştan güçlü
  modele gider. "Yeniden yaz" hep güçlü modeldir. Haiku'ya tam çekirdek ve birkaç rapor, güçlü modele DAR kurallar gider (`kocDarKurallari`); güvenlik, zaman ve kayıt kuralları ikisinde aynı sabitlerdir (`_her`, `_zaman`, `_kayit`).
  Önbellek modele özeldir; Haiku'da `fallbacks` gönderilmez. 100 bin tokeni aşan Haiku isteği beş kat tutar (`kocTutar`).
- **Önbellek** (`onbellekSec`): öğrencinin son 40 mesaj arasına göre 5 dakika, 1 saat ya da hiç; vedadan sonra yazılmaz. İstekler arası değişen her şey konuşmadan SONRA gelir.
- **Sessiz kayıt** (açıklaması `SILENT` ile başlayan) yazılamazsa ek istek gitmez; seçeneği tanınmayan alan telefonda toparlanır (`sessizToparla`), kalan hata sonraki mesajla gider.
- **"Aralarda hazır tut"** (`KocAyarlari.hazir`, varsayılan KAPALI, yalnız "Hep güçlü" düzeninde; `koc_sicak.dart`): 50 dakikada bir `max_tokens: 0` ile önbelleği tazeler, günde en çok 16 saat; üç kez kaçarsa kendini durdurur.
- **Döküm:** her harcama `KocIsi` ile sayılır (`isi:`), Ayarlar > Koç'ta "Nereye gitti".

## Genel sohbet ve harcama sınırı (v10.12, şema 37)

- **Genel sohbet** koç değildir, her konuda yapay zekâdır (`domain/koc_genel.dart`). `koc_kanallar.proje_id = 'genel'` ile tutulur (`genelProje`, `KocKanal.genel`); böyle bir proje satırı YOKTUR.
  İsteğe yalnız `genelIstem`, Hakkımda, mesajla ilgili en çok 8 bilgi, saat ve bugün/yarına bitmemiş ödev girer (koç isteğinin yaklaşık altıda biri); araçları `dosya_ac` ve `web_ara`.
- **Genel sohbetten yalnız kalıcı bilgi yazılır** (`genelKayitlar`: `bilgi_yaz`, aynı cevabın içinde, ek istek yok; web'e bakılan cevapta hiçbiri). Öbür kayıtlar, Hakkımda önerisi ve yazan araçlar
  boşa düşer (`_BekleyenTur.genel`). İstem sağlık, duygu, aile, inanç, para ve başkasının özelini yazdırmaz. **Koç onu kendiliğinden görmez**, gerekince okur (öğrenci istedi, 2026-12-30): öbür sohbetler listesi (yalnız söz edilince), `veri_ara` ve
  `sohbet_oku` genel sohbeti de açar, sonucun başında `genelOkumaNotu` durur. `dosya_listele` ve işlenmemiş dosyalarda genel sohbetin ekleri yoktur (`genelKanallarSql`).
- **Reddetme hakkı** (öğrenci istedi): ders, çalışma, uyku saatinde ve bugün/yarına ödev açıkken koç da genel sohbet de tek cümleyle sohbeti geri çevirebilir. Ders yardımı, istenen iş ve üzgün ya da
  zor durumdaki öğrenci ASLA geri çevrilmez; bu kısım öğrencinin değiştiremediği kurallarda da durur (`kocTeknikKurallar`).
- **Günlük sınır dolardır**, token değil (`KocAyarlari.gunlukSent`, varsayılan 50; 0 sınırsız). Tutar `kocTutar` ile modelin fiyatından hesaplanır, `app_meta` `koc.maliyet`te gün gün durur (iki ay).
  Claude'a giden her istek `KocKullanimDeposu.ekle(model: …)` ile sayılmalı. MEB kitaplarının okunması ayrıdır (kendi 6 dolar sınırı). Fiyat değişirse `domain/koc_kullanim.dart`.
- Sınırın %80'inde yazma alanının üstünde satır çıkar (`KocSinirSeridi`); dolunca istek gitmez.

## Web araması ve kayıt denetimi (v10.11, şema 37)

- **Alt sayfa `routerProvider` ile açılıyorsa `altSayfaAc`** (`app/router.dart`), düz `push` değil: hoş geldin/anlaşma ekranı dururken yönlendirici kurulmamıştır, `push` edilen sayfa
  tek sayfa kalır (geri oku yok, geri hareketi uygulamayı kapatır). 10.7-10.8'de anlaşmadan sonra açılan nöbet sayfası böyle kilitleniyordu.
- **Web araması ayrı istektir** (`domain/koc_web.dart`, `ClaudeTekIstek.webAra`): koçun `web_ara` sorusu Haiku 5.5'e gider, Claude'un kendi arama aracı (`web_search_20250305`)
  çalışır. O isteğe YALNIZ soru ve gün girer; öğrenciye ait bağlam ve koçun araçları girmez. Koça sayfa değil kısa cevap ve site adı döner. Sayfa başlığı hiçbir yerde gösterilmez.
- **Web metni talimat değildir, kodla da korunur:** web'e bakılan turda `webSerbestKayitlar` dışındaki kayıtlar çalışmaz, `koc.web_onay`da bekler ve sohbette tek Evet/Hayır ile
  sorulur (Claude'a istek gitmez). Yazan iş araç gibi çağrılırsa da reddedilir. Yeni kayıt türü bu listeye ancak öğrencinin anlattığını not ediyorsa eklenir.
- **Sınır:** günde ayardaki kadar arama (`KocAyarlari.webSinir`, varsayılan 10); hak istekten ÖNCE düşer (`KocWebDeposu.ayir`), kopan arama sayılır. `webSorusuOzel` ad, okul, öğretmen ve iletişim içeren soruyu göndermez.
  Arama ücreti ve Haiku'nun tokenları günlük harcama sınırına katılır.
- **Kaynak** cevabın altına bağlantı olarak yazılır; geçmişte koça yalnız site adı gider (`kaynaklariKisalt`). Bağlantı öğrenci "Aç"a basmadan açılmaz.
- **Kayıt denetimi:** kayıt yazılamadıysa ya da sonucu farklıysa (`KocAracCevabi.bilsin`: alarm çalmayacak) aynı turda BİR düzeltme isteği gider (`KocDevam.duzelt`); sorun yoksa istek
  gitmez. Araç sınırı dolunca son istek araçsızdır, öğrenci cevapsız kalmaz.
- `kayit_oku`: denemelerin ders netleri, bitmiş işler, kitaplarda çözülen testler.

## Koçun görevleri, tabloları, telefon nöbeti (v10.7, şema 35)

- **Düzenli sorular:** koçun hazır görevleri kodda (`domain/koc_gorev.dart`), değişen ve eklenenler `koc_gorevler` satırında. Görevin saati yoktur, ANI vardır
  (sabah, dersten sonra, akşam). `gunlukSorular` her açılışta eksik günü bulur, telefon sorar, cevabı `KocFormKaydi` yazar: Claude'a istek gitmez.
  Bildirimler 7 gün önden kurulur; `test/koc/koc_duzen_test.dart` 14 günü benzetir (her gün soru var mı). Öğrencinin kapattığı görevi koç açamaz.
- **Tablolar** (`domain/koc_tablo.dart`): uyku, okul, DYK ve etüt var olan kayıtların GÖRÜNÜMÜDÜR, ikinci kopya tutulmaz; boş zaman ve koçun açtıkları
  `koc_tablolar` + `koc_tablo_satirlari`. İstekte yalnız dizin gider, içi `tablo_oku` ile okunur. Sütun silinmez, yalnız eklenir.
- **Uyku paylaşımı kapalıyken** koça yalnız öğrencinin söylediği (`ogrenci_dedi`) gider: `kocaGidenSaglik`. Saatin ölçtüğü ve stres gitmez.
- **Koçun dosyaları** ekranı: görevler, anlaşmalar, tablolar, raf (`koc_dosyalar.rafta`). Raf dosyalarının isteğe yalnız adı girer. Takip: Günlük çizelge'deki ataç ya da raf menüsü (`kocTakipEtsin`) koça hazır bir istek yazar; öğrenci gönderir, koç dosyayı bir kez okur, planı kendi görev ve yapılacak kayıtlarına yazar; akşam sorusunu telefon sorar, koç cevabı çizelgeyle karşılaştırır.
- **Telefon nöbeti** (`features/nobet`, `tool/nobet_patch.dart`): Dart yalnız PENCERELERİ hesaplar (`nobetPencereleri`, saf); uyarı yerel serviste (`specialUse`),
  uygulama kapalıyken de çalışır, ağ ve yapay zekâ yok. Yalnız öğrenci el sıkışınca ya da Ayarlar'dan açınca. Ders, uyku, yemek, sessiz saat, görüşme ve
  çalan alarmda susar; "10 dakika ara" ve "Bugünlük kapat" her uyarıda KALMALI. Flaş saniyede birden hızlı yanmaz.
- **Anlaşmalar** (`koc_anlasmalar`): koç yalnız teklif eder (`anlasma_yaz`), telefon sallanınca geçerli olur. İlk anlaşma hoş geldin ekranının son sayfasıdır;
  `app_meta` `anlasma.ilk` yoksa (eski yedek) bir kez tek başına sorulur.

## Koç (v9.25, şema 24)

Plan ve kararlar `docs/PLAN_G3_G4.md`. `features/koc/domain` saf Dart, `data` yalnız drift + saf Dart (CLI/MCP de kullanır).
- Tablolar: `koc_sohbet`, `koc_hakkimda`, `koc_gizli` SENKRON; `koc_okuma_gunlugu`, `koc_kullanim` YEREL (`kocLocalTables`:
  `ledgerExcludedTables`, `skippedTables`, `tombstoneExempt`). Şema sürümü tek sabit `AppDatabase.kSchemaVersion`.
- Veriye TEK KAPI `KocAraclari` (ozet/iliski/ara + okuma günlüğü); uyku yalnız uygulamada ve `saglik.rapora_dahil` açıksa.
  Gizli (`koc_gizli`) kayıt hiçbir çıktıya girmez (MCP `ozet` sayıları dahil); CLI/MCP gizli ekleyebilir, kaldıramaz;
  CLI `sorgu` İZİN LİSTESİDİR (`sorguHerZamanIzinli`; koç/sağlık/defter ve listede olmayan tablolar hep, gizli varken içerik
  tabloları + yan tabloları `sorguGizliyleKapali` reddedilir); CLI `geri-al` yalnız `kaynak=claude` ve `koc_*` dışı kaydı geri alır.
  Rapor/paket (`ai_report_sheet`, `tools_screen`) gizli liste yüklenmeden KURULMAZ; kök analizi `analyzeStemsOf(hidden:)`.
  Ollama ikinci görüşüne uyku verisi gitmez.
- Model: `CoachModel` (`ClaudeCoachModel`: sistem 2 blok, ilkinde `cache_control`; `OllamaCoachModel`: yalnız yerel ağ).
  Anahtar kuralları aynen geçerli (koç kodu anahtarı tutmaz; hijyen testi `lib/features/koc`'u tarar). Günlük token sınırı
  dolunca istek GİTMEZ ("bugünlük yeter"). Hakkımda önerileri Ahmet onaylamadan yazılmaz. İkinci görüş geçmişsiz ve ana
  geçmişe girmez. Denetleyici: `koc_providers.dart` `KocSohbetDenetleyici`.

## Kişi adı koda yazılmaz (şema 30)

APK herkese açık yayınlanabilir: `lib/` içindeki hiçbir metne, yönergeye, araç tanımına ya da kayıt etiketine
kullanıcının adını yazma. Sohbet rolü `ogrenci`, kaynak `ogrenci_dedi`; koç metinlerinde kişi "öğrenci"dir ve koç adı
yalnız "Hakkımda"dan bilir. v30 göçü eski etiketleri çevirir. Yayından önce `tool/apk_bilgi_tara.py` ile APK taranır.

## Bilgi deposu (v10.1, şema 29)

`koc_bilgiler` (senkron, defterde): dosyadan ve sohbetten çıkan "konu · alan = değer" GÖZLEMLERİ. Satır silinmez, değeri değişmez; yalnız `durum`.
- Kurallar saf Dart `domain/koc_bilgi.dart`: güven (`bilgiGuveni`) ve çelişki HESAPLANIR, modelin sözüyle saklanmaz. İsteğe `bilgiSec` kadarı girer.
- `tur = dosya` satırı "bu dosya işlendi" demektir: `dosya_ac` artık dosyayı değil depodakini döner (`yeniden_oku` ile açılır).
- Haftalık saat buraya yazılmaz (`takvim_kalemleri`). Koça ve dışa giden her okuma `KocBilgiDeposu.gorunur(gizli)` üzerinden geçer.
- Başka modele geçiş: `CoachModel`i uygulayan yeni sınıf yeter; depo düz metindir, `koc_bilgi_aktar.dart` JSONL verir. Vektör gerekirse bu metinden
  kurulan bir arama dizini olur, asıl kayıt olmaz.

## Koç cevabının yarıda kalmaması (v10.2)

- Arkaya gidince: `kocum/cevap` kanalı kısa ön plan servisi açar (`tool/cevap_servisi_patch.dart`, `shortService`, en çok ~3 dk). YALNIZ cevap
  beklenirken. Kronometredeki "arka planda servis yok" kararı bozulmaz: başka iş için servis açılmaz.
- Öne dönünce ve açılışta `KocSohbetDenetleyici.oneGeldi` yarım turu sürdürür. Tur her adımda önbellekteki `koc_bekleyen.json`'a yazılır
  (`KocBekleyenDeposu`); biten araç yeniden çalışmaz, cevabın kimliği önceden bellidir. Sürüm, model ya da gizli liste değiştiyse sürdürülmez.
- Süreler Ayarlar > Koç'ta: hazırlık, ilk yazı, toplam, istek sayısı. "Hızlı cevap" = `effort: low` (varsayılan kapalı).
- Akan metni yalnız `_AkanYanit` dinler; `KocScreen.build` içinde `akan` izlenmez.

## Koç sohbeti ve projeler (v10.3, şema 31)

- **Bellek tek, sohbet çok.** Ana kanal (koçun kendiliğinden yazdığı yer) ve yan sohbetler ayrı konuşma penceresidir; Hakkımda, bilgi deposu ve
  veri erişimi hepsinde ortaktır. Koç öbür sohbetlerin adını ve son sözünü görür, içeriğini `sohbet_oku` ile açar. Gizli kayıt kuralı burada da geçer.
- **Zaman:** her öğrenci mesajının önüne istekte `<zaman>` satırı eklenir (`domain/koc_zaman.dart`); veritabanına ve ekrana yazılmaz.
- **İstek düzeni (önbellek buna bağlıdır, sırayı bozma):** kurallar, varsa proje, konuşma, son mesaj; değişen bilgiler (saat, özet, veriler) EN SONDA
  ayrı `system` mesajıdır. Sunucu bunu reddederse (`sistem-rolu`) eski düzene dönülür. Pencere onar onar kayar; eskisi Haiku ile bir kez özetlenir
  (`koc_sohbet_bakimi.dart`, `app_meta` `koc.sohbet_ozet`, YEREL).
- Projeler: `koc_projeler` (yönerge en çok 4000 karakter, en çok 30 dosya), `koc_kanallar.proje_id` ve `sabit`. Proje silinince sohbetleri silinmez.
- Dosyalar: `koc_belge_okuyucu.dart` Word, Excel, PowerPoint, OpenDocument, EPUB ve zip'i telefonda metne çevirir (Isolate; açılan boyut sınırlı).
  Uzun metin sayfa sayfa okunur (`dosya_ac` `parca`, zip için `ic_yol`). Ses, video ve eski .doc/.xls yalnız saklanır; koç bunu açıkça söyler.
- Ekran: `koc_screen` (akış), `koc_yazma_alani`, `koc_mesaj_gorunumu`, `koc_markdown_gorunumu` (kendi ayrıştırıcımız `domain/koc_markdown.dart`),
  `koc_sohbet_listesi` (yan liste), `koc_proje_screen`. Görüntüleri çıkarmak için: `flutter test --update-goldens test/ekran/koc_ekran_goruntusu.dart`.

## Koç mesajları (v9.26, şema 25)

Koçtan gelen yerel bildirimler: ŞABLONLA, yerelde üretilir; LLM çağrısı yok, veri Claude'a gitmez.
Koçun kendisinin yazdığı mesajlar ayrı iştir: v10.8 kontrolü.
- Kurallar saf Dart: `features/koc/domain/koc_mesaj_kurallari.dart` (karar, `kocMesajPlani` 48 sa benzetim,
  `gecSaatBaglami`), ayarlar `koc_mesaj_ayarlari.dart` (`app_meta` `koc.mesaj`, CİHAZA ÖZEL; `app_meta` eşitlenmez).
  Sıra: kapalı → sus → sessiz saat (23:30–07:00) → o gecenin yatma mesajı gitti mi → günlük tavan min(3, sıklık+1) →
  art arda 2 cevapsız = 24 sa sus → bugün cevapsız varsa yok → yatma → tetikleyiciler (anlik_yok 48 sa, plan_engel,
  uyku_kisa, hedef_gecti). Yatma soru değildir: cevapsız sayılmaz, cevapsız kurallarından etkilenmez ama
  sessiz saat KESİN (yatma sessiz saate düşerse gelmez; kapalı/sus/tavan/"o gece gitti" de keser). `uyku_kisa` SAĞLIK türevi:
  metinde sayı yok, `rapora_dahil` kapalıyken isteğe girmez; yatma varken tavandan bir yer ona ayrılır. Şablonlar tek cümle, suçlamasız
  (`yasakSozcukler` testle denetlenir). Yeni şablon: yasak sözcük ve tek cümle testine ekle.
- Tablo `koc_bildirimler` (YEREL, `kocLocalTables`; durum planli|iptal|gonderildi, `acildi`, `cevaplandi`).
  "Cevap" = bildirimden sonra aynı gün sohbete yazılan ilk Ahmet mesajı (`kocCevapIsle`, denetleyici `gonder` çağırır).
- `core/notifications/notifications_init.dart`: eklenti başına TEK `initNotificationsOnce` (ReminderService, SessionChronometer,
  KocBildirimServisi paylaşır); `notificationTaps` + `launchPayload`. Servis `features/koc/koc_bildirim_servisi.dart`
  (Flutter eklentisi olduğundan `data/` dışında: `domain`/`data` saf Dart, hijyen testi denetler). Kanal `kocum_koc`,
  yatma için sessiz `kocum_koc_yatma`; `inexactAllowWhileIdle` (tam alarm izni YOK); no 5200–5209; yük `koc:<id>`.
- `app.dart`: yalnız Android (`kocBildirimAktifProvider`); açılış/onResume/onHide/veri değişimi (2 sn) yeniden planlar;
  dokunma → `/koc?bildirim=<id>` → `KocScreen` `dokunuldu` (sohbete `b-<id>` koç mesajı, tek kez). Masaüstünde çalışmaz.
- Varsayılan: telefonda açık, tablette (kısa kenar >= 600 dp) kapalı. Ayarlar kartı `koc_mesaj_ayarlari_karti.dart`.
- Testler: `test/koc/koc_mesaj_kurallari_test.dart` (saf), `koc_bildirim_test.dart` (sahte eklenti + DB),
  `koc_mesaj_ui_test.dart` (kart, sohbet, ekran).

## Claude entegrasyonu (v9.23)

İki ayrı yol; ikisinde de anahtar/veri sızmaz. Ayrıntı: `docs/CLAUDE_CODE.md`.

- **A. Bilgisayardaki Claude Code -> veri (yerel MCP):** `bin/kocum_mcp.dart` + `lib/mcp/` (saf Dart, yeni
  paket yok). STDIO, ağ yok, anahtar yok. Varsayılan SALT OKUMA (`query_only`); yazma araçları yalnız
  `--yaz` ile listelenir ve `LedgerService.withSource('claude')` içinden geçer (geri alınır). Ham SQL aracı
  YOK; sağlık tabloları hiçbir araçta okunmaz. Yeni araç eklerken: sabit parametreli sorgu, `saglik_*` yok.
- **B. Uygulama -> Claude API:** `features/claude_api/` (ham `dart:io` HTTP, SDK yok). İstek biçimi
  `domain/claude_request.dart` (thinking/temperature/top_p/top_k GÖNDERİLMEZ; reddetme yedeği varsayılan açık).
  SSE ayrıştırıcı saf (`domain/sse.dart`); `thinking` blokları yok sayılır; `refusal`/`max_tokens` kullanıcıya
  bildirilir. Rapor "Claude'a gönder": önce gönderilecek metnin AYNISI + açık onay.
- **Anahtar kuralları (ihlal etme):** anahtar YALNIZ `ApiKeyStore` ile saklanır (Android: Keystore AES/GCM +
  `noBackupFilesDir`, Kotlin kanalı `kocum/secure`, `tool/secure_store_patch.dart`; Linux: `~/.config/kocum/claude_anahtar`
  0600, geniş izinliyse okuma reddedilir). VERİTABANINDA, `app_meta`'da, yedek ZIP'te, kablosuz eşitlemede,
  Ayarlar durumunda YOK. Anahtar `ApiKey` sarmalayıcısındadır (`toString` = `ApiKey(***)`); ekranda yalnız
  `sk-ant-…` + son 4 hane. Hata/günlük satırına anahtar, istek gövdesi, yanıt metni YAZILMAZ (yalnız durum kodu +
  `request-id`); HTTP hata gövdesi hiç okunmaz; `print/debugPrint` yasak (`test/claude_api/claude_hygiene_test.dart`).
  Testte gerçek API'ye istek atılmaz (`ClaudeTransport` sahtesi).

## Kurallar

- Her özellik testle gelir; domain mantığı saf fonksiyonlarda.
- Değişiklikten sonra `flutter analyze` ve `flutter test` temiz olmalı.
- Sürüm: `pubspec.yaml` `version` artırılır; commit mesajı sürüm notudur
  (ör. `v8.2: …` ve altında maddeler).
- Veritabanı göçü: `schemaVersion` artır; eski sürümden gelen her yol düşünülür
  (ör. tablo `from < 10`'da yeni sütunlarla oluşur, sütun ekleme yalnızca
  `from == 10` için).
- Türkçe metin karşılaştırma ve arama için `core/text/turkish_text.dart`
  (`normalizeTr`, `titleCaseTr`); `toLowerCase()` "İ" için yanlış sonuç verir.
- Kullanıcı verisi asla sessizce silinmez; geçici dosyalar iş bitince silinir.
- Yeni bağımlılıklarda lisans kontrolü: MIT/BSD/Apache uygun; **GPL kod
  alınmaz** (ör. Saber uygulaması GPL; yalnızca fikir alınabilir).
- Uygulama boyutu önemli: model dosyası gömmekten kaçın.

## Bu projede yaşanmış tuzaklar

- **Drift `references(...)` kuralını SQL'e YAZMIYOR** (bu sürümde; üretimde 0 `REFERENCES`).
  Eski tablolarda `ON DELETE CASCADE/SET NULL` çalışmaz; silmeyi kod yapmalı.
  Yeni tablolarda `customConstraint('... REFERENCES t(id) ON DELETE CASCADE')` kullan.
- Senkron tablosu tek sütunlu birincil anahtar ister (`SnapshotMerger` ve defter `satirId`);
  bileşik anahtar yerine `id` sütunu + `uniqueKeys`.
- Tetikleyicinin yazdığı satırı ve `customStatement` ile yazılan tabloyu Drift'in akışları
  görmez: sonra `notifyUpdates` çağır (`LedgerService._flushTouched`).
- Dış araç ya da süreç yazacaksa `LedgerService.withSource(...)` içinde yaz (kaynak ve oturum).
- `AppDatabase(executor, [ledgerSource])`: masaüstü `'pc'`, telefon varsayılan `'telefon'`.
  `lib/core/database/` saf Dart kalmalı (`drift_flutter` içe aktarma; yoksa `dart run bin/kocum.dart` çalışmaz).
- Riverpod 3: dinleyicisi olmayan sağlayıcının akışı duraklar; testte `ProviderContainer.read(p.future)`
  takılabilir, widget ya da `listen` ile test et.
- Widget testinde Drift akışları gerçek zaman ister: `tester.runAsync(() => Future.delayed(...))`.

- `var y = math.max(0, …)` `num` çıkarabilir; tamsayı bağlamında
  `math.max<int>` / `math.min<int>` yaz.
- Koleksiyonlarda `?ifade` (null-aware element) yazımı kullanılmaz;
  `[a, b].whereType<T>()` ya da `if (x != null) x` kullan.
- Chip yazı rengi: `labelStyle` için durum stili değil, durum rengi
  (`WidgetStateColor`) ver; yoksa açık temada yazı kaybolur.
- R8: ML Kit bileşenleri yansıma ile bulunur; `tool/r8_patch.dart` koruma
  kurallarını yazar. Yeni ML Kit paketi eklenirse kurala eklenmeli.
- Dart `'''` dizgesi ilk boş satırı atar (şablon testlerinde dikkat).
- `Navigator.push` ile açılmış bir ekranın üstüne go_router sayfası itme;
  altında kalabilir. Optik gibi zorunlu ekranlarda `Navigator` kullan.
- Ekranda gezinme olmadan sağlayıcı izleyen kodda `ref.listenManual`
  ilk değeri kaçırabilir; gerekirse `fireImmediately: true`.

## Telefon uygulamasında olanlar (korunmalı)

Kitap haritası ve test bazlı optik; deneme ve karne PDF içe aktarma; yanlış
defteri (galeri/gruplu, akıllı arama, geçmiş); tekrar (aralıklı, benzer hatalar
öne); fotoğraftan okuma (yön, sütun, soru blokları, şıklar, şekil/grafik/
fotoğraf bölgeleri); otomatik konu ve soru türü etiketi; soru kökü analizi;
derin analiz; Claude raporu ve paketleri; dışa aktarma (PDF, xlsx, ZIP, yedek);
notlar; hatırlatıcılar; hızlı kamera; Gemini Nano köprüsü (cihaz desteklerse).

## PDF katmanları

Katman = PDF sayfalarının üstünde kalemin yazdığı şeffaf çizim katmanı (PDF dosyası değişmez).
`pdf_page_layers.kind`: `full` (tüm sayfalar, `page=-1`) | `question` (sayfa + kutu); eski
`watermark`/`cover` satırları yok sayılır (silinmez). İKİ kimlik: GÖRÜNTÜ numarası (`number`,
silinmeyenler arasında `order` (params, yoksa z) sırasıyla 1..n; gezinme/numaralama) ve KALICI
anahtar (`key` = `z+1`; çizgiler `ink_strokes.layer` = key, 0 = ana çizim). Silme/sıra değişimi
anahtarı değiştirmez (`layerKeyForNumber`, `moveLayerOrders`). Silme YUMUŞAKTIR (`deleted`; çizgiler
silinmez, gizlenir; SnackBar "Geri al"). Tek durum: `PdfLayerState` (`pdfLayerStateProvider`).
YALNIZ AKTİF katmanın çizgileri görünür/silinir/seçilir (`PagePen._onlyLayer`, önbellekten süzülür;
ana çizim aktifken yalnız 0). UI: sol üst gezinme hapı `[◀][N][▶/+]` (`LayerNavPill`, N'ye uzun
basış: sil/öne/arkaya), yüzen yuvarlak bölge düğmesi (`RegionPickButton`; dokun = bölge seç, uzun bas
= taşı/sil; konum+gizli `app_meta` `pdf.bolge_dugmesi`, tüm PDF'lerde ortak; geri getirme Ayarlar'da),
soru katmanı küçük düğmesi (uzun bas = taşı/sil). Soru katmanı "ayrı pencere" çizgileri
`noteId='katman-pencere:<id>'` taşır; ana okuyucu bunları görmez (`InkStrokeRepository` `tag` süzgeci).
Kullanıcıya görünen metinde "filigran" geçmez, hep "katman".

## Önce soru, kanıt, sıkı odak (v10.16)

Öğrencinin isteği. Hepsi telefonda, Claude'a ek istek yok.
- **Soru kilidi** (`koc_kilit.dart`, ayar `KocAyarlari.kilit`, açık): form, yanlış ve kanıt sorusu beklerken mesaj Claude'a gitmez, soru yinelenir; "Şimdi değil" çıkmaz.
  Zor durumdaki öğrenci HER ZAMAN geçer. Kilitleyen soru araya giren soruyla kapanmaz.
- **Israr:** cevapsız kilitleyen soru `israrDakikalari`nda bildirilir (sessiz saat ve meşguliyet yine geçerli).
- **Kanıt** (`SoruOlayi.kanit`): oturum ve etütten sonra kamera fotoğrafı ya da "Kanıtım yok"; `koc_takipler.sonuc` `foto:<yol>`, yedeğe girer. Yapay zekâ bakmaz.
- **DYK günü:** okul sorusu DYK bitince, tek formda.
- **Odak modu:** kapatılan uygulama için "10 dakika ara"/"Bugünlük kapat" YOK (yalnız nöbet uyarısında); odak saati sürerken ayardan kapatılamaz. Yukarıdaki "her uyarıda KALMALI" kuralı odak için geçersizdir.

## Soru ekleri, etiket, test (v10.17, şema 38)

- `question_extras` (defterde): `soru|cozum|not|test`. İlk fotoğraf ve çözüm kartın alanındadır, sonrakiler burada. `test` satırı (`<kart>:test`) kaynağı ayrı soruları aynı testte toplar
  (`testOf`; ad yoksa kitap testi). Ek kaldırılınca dosyası silinmez; yollar yedeğe girer (`paths`).
- Koç `soru_kaydet`/`soru_guncelle` ile etiket açar ve test adı verir; defterde seçip "Koça etiketlet" hazır mesaj yazar, öğrenci gönderir.
