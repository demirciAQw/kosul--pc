# Güncel görev (G1–G5)

Sırayla, soru sormadan uygula. Alt ajanları kullan: kod için `kodcu`, araştırma için `arastirmaci`, cihaz denemesi için `tablet-testci`, commit'ten önce `inceleyici`. İlerlemeyi `docs/GUNCEL_RAPORU.md`'ye yaz (her adımın başı ve sonu). Bağlam sıkışırsa buradan ve `git log`'dan devam et.

## Kurallar

- Mevcut `tablet-1` dalında çalış. `git push` yasak (Ahmet kendisi gönderir).
- Her adım ayrı commit. Commit'ten önce `flutter analyze` ve `flutter test` temiz olmalı. Testi silerek "geçirme".
- Yeni paket yalnızca `arastirmaci` lisansı (MIT/BSD/Apache) doğruladıktan sonra. Rapora paket adı ve lisansı yaz.
- Modülerlik: platforma özgü kod arayüz arkasında (`InkSurface`, `PdfEngine`, `CoachModel`). Domain saf Dart.
- Uygulama hafif ve akıcı kalsın. Model dosyası yok.
- Cihaz kuralları: adb komutlarında hep `-s <seri>`. `adb uninstall` ve `pm clear` yasak. Telefona kurulum yalnızca G5'te ve Ahmet "yedek aldım" yazdıysa.
- 3 ciddi denemede çözülmeyen iş rapora yazılır, `git stash` ile saklanır, sonraki adıma geçilir.

## G1: Çizim hataları (tablet)

**G1a. Çizgi kalem hareket ederken görünmüyor, kalem kalkınca beliriyor.** Önce kök nedeni bul ve rapora yaz, sonra düzelt. Şunlara bak:
- Hangi yüzey aktif (yerel Android mi, saf Flutter mi)? Noktalar `PointerMove`'da mı işleniyor, yoksa yalnızca `PointerUp`'ta mı?
- Süren çizgi, biten çizgilerden ayrı ve hafif bir katmanda mı çiziliyor (`RepaintBoundary` + `CustomPainter`, noktalar `ValueNotifier` ile)? Her noktada tüm sayfa yeniden mi çiziliyor?
- Yerel yüzeyde ön tampon (front buffer) ve hareket tahmini gerçekten açık mı? `PlatformView` içinde olaylar doğru iletiliyor mu?
- Ana iş parçacığında ağır iş (kodlama, veritabanı yazımı, PDF çizimi) çizim sırasında çalışıyor mu?

Hedef: çizgi kalem ucunu gecikmeden izlesin. `KocumInk` logcat'ine giriş→kare süresini yaz, önce/sonra ölçümü `tablet-testci` ile al ve rapora koy. Ahmet kalemle hissini ayrıca değerlendirecek.

**G1b. Alta sayfa eklenince belge istenen gibi büyümüyor.** Davranış şu olsun: "+ sayfa" düğmesi geçerli sayfanın altına aynı şablon ve boyutta yeni sayfa ekler. Belge yüksekliği büyür, kaydırma konumu yerinde kalır, önceki çizgilerin koordinatları kaymaz ve yeni sayfa hemen çizilebilir olur. Aynı davranış PDF'e eklenen boş sayfa için de geçerli. Test: sayfa ekle, kaydır, yakınlaştır, çiz, çizgilerin yerinde kaldığını doğrula. Raporda "Ahmet'in istediği davranış farklıysa yazsın" notu bırak.

## G2: Eşler arası eşitleme (bilgisayara bağımlı olmadan)

Her cihaz (telefon, tablet, bilgisayar) eşitleme **sunucusu** ya da **istemcisi** olabilsin. Telefon↔tablet, telefon↔bilgisayar, tablet↔bilgisayar eşleşmeleri birbirinden bağımsız çalışsın. Hiçbiri bilgisayara bağlı olmasın.
- Her eş için ayrı imleç (karşı tarafın son gördüğü defter sırası) tutulur.
- Bir cihazda "Eşleştirme kodu göster" (sunucu modu: tek kullanımlık kod, aynı anda tek cihaz, eşitleme bitince kapanır), diğerinde "Eşleştir". Android'de sunucu yalnızca uygulama açıkken çalışır, arka plan servisi yok.
- Üç cihazda tutarlılık: A↔B sonra B↔C sonra A↔C yapılsa da değişiklik iki kez uygulanmaz (defter satır kimliği cihaz + sıra, uygulanmış satırlar atlanır). Fotoğraf ve PDF'ler sha256 ile bir kez gider.
- Uygulama sürümü ve şema sürümü eşleşmezse eşitleme durur ve neden gösterilir.
- Testler: 127.0.0.1'de üç sahte cihaz, farklı sıralarla eşleşme, aynı satırda çakışma, bağlantı kopması, çift gönderim.
- Zaman kalırsa: eşleştirme kodundan türetilen anahtarla yük şifreleme (örn. AES-GCM). Paket gerekiyorsa `arastirmaci` ile lisansı doğrula.

## G3: Koç bilgisayara bağımlı olmadan çalışsın

- `ozet`, `iliski` ve `ara` mantığını `lib/features/koc/domain` altında saf Dart yap. `kocum` komut satırı aracı ve uygulama aynı kodu kullansın. `gizli` kuralı ve okuma günlüğü aynen geçerli.
- Uygulamada **Koç** sekmesi: Claude API'yi doğrudan çağırır (bilgisayar şart değil). API anahtarı cihazda güvenli depoda saklanır, yedeğe, eşitlemeye ve günlüklere girmez. Ayarlarda "Console'da aylık harcama limiti koy" uyarısı olsun.
- `CoachModel` arayüzü: Claude (Sonnet varsayılan, ayarlardan Opus ya da Fable). Prompt caching açık: sistem istemi önbelleğe girer.
- **Token:** her istekte sistem istemi + `ozet` (~1500 token) + son birkaç mesaj. Bütün veriyi gönderme. Günlük token ve sohbet süresi sayacı Ayarlar'da görünsün. Günlük sınır dolunca koç "bugünlük yeter" desin.
- **İkinci görüş (tarafsızlık):** yalnızca Ahmet "ikinci görüş iste" dediğinde çalışır. Gizli olmayan olgular, ikinci bir Claude modeline (farklı kademe) ya da bilgisayarda yerel bir modele (Ollama, yalnızca yerel ağda ve bilgisayar açıksa) giden bağımsız bir istek olur. Başka şirketlerin API'lerini bu aşamada ekleme (veri başka şirketlere gitmesin).
- Sistem istemi `koc/CLAUDE.md` kurallarının uygulama içi kopyasıdır (dosya `lib/features/koc/domain/koc_sistem_istemi.dart`). Yanına şu bölümü ekle:

> **Genel sohbet.** Ahmet'le YKS dışındaki konularda da (ilgi alanları, gündem, fikirler) normal, sıcak bir Claude gibi konuşabilirsin. Sohbet uzayıp çalışma saatine, uykuya ya da gerçek insanlarla vakit geçirmesine yer bırakmıyorsa kısa kes. Gerçek arkadaşlarının yerini tutmazsın.
> **Hakkımda.** Ahmet'in kendi söylediği olguları (okul, hedef, ilgi alanı, takma adlı kişiler) ve veriden çıkan sayısal örüntüleri "Hakkımda" ekranına eklemeyi önerebilirsin. Psikolojik etiket, kişilik tipi ya da teşhis yazma. Ahmet her satırı görebilir, düzenleyebilir, silebilir, ve eklemek için onayı gerekir.

- Sohbet geçmişi yerelde saklanır, eşitlemeye girer ve `gizli` işaretlenebilir. "Hakkımda" ekranı: satır ekle, düzenle, sil.

## G4: Koçtan gelen mesajlar (kurallarla)

Android yerel bildirimleri (paket gerekiyorsa `arastirmaci` ile lisans kontrolü). **Mesajlar yerelde, şablonla üretilir, LLM çağrısı yok (token yemez).** Tetikleyiciler veriye dayanır: uyku, plan, çalışma saati, Anlık not.
- Günde en fazla 3 mesaj. Sessiz saatler varsayılan 23:30–07:00, ayarlanabilir.
- **Yatma hatırlatması:** Ahmet'in belirlediği saatte tek mesaj. Sonrasında o gece başka mesaj gönderilmez, ekranı açtırmaz.
- Cevap gelmezse aynı gün ikinci kez sorma. Art arda 2 cevapsız mesajdan sonra 24 saat sus. Üslup kısa, merak eden, suçlamayan: "Bugünkü planda ne engelledi?", "2 gündür Anlık yok, her şey yolunda mı?" Tek cümle.
- Mesaj açılınca sohbet açılır ve LLM'e o zaman istek gider. Sohbette uyku saati geçmişse koç kısa kesip yatmasını söyler.
- Ayarlarda: mesaj sıklığı, saatler, kapatma ve "3 gün sus" tek dokunuş. Hiçbir mesaj suçluluk ya da baskı dili kullanmaz.
- Testler: tetikleyici kuralları saf fonksiyon olarak (saat, uyku, cevap geçmişi → mesaj var/yok).

## G5: Kurulum

- `tool/kur_hepsi.sh` yaz: bağlı cihazları `adb devices -l` ile bulur, release APK'yı derler, cihaza `adb -s <seri> install -r` ile kurur, uygulamayı açar ve logcat'te göç hatası arar.
- **Tablet:** her adım bitince kur ve `tablet-testci` ile doğrula.
- **Telefon:** yalnızca en son, tüm adımlar bitince ve Ahmet "yedek aldım" yazdıysa. Şema göçü tek yönlüdür. İmza uyuşmazlığı (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`) çıkarsa dur, uygulamayı kaldırma, nedeni ve Ahmet'in yapması gerekeni (yedek alıp yeniden kurma) rapora yaz.
- **Bilgisayar:** `flutter build linux --release`, `tool/install_linux.sh` ile `~/.local` altına ve uygulama menüsüne kur. Verisine dokunma.
- Telefon, tablet ve bilgisayar aynı sürümde olmalı. Raporda her cihazın sürümünü ve şema sürümünü yaz.

## Bitirirken

`docs/GUNCEL_RAPORU.md`: ne yapıldı, ne yapılamadı, ölçümler (G1 önce/sonra), eklenen testler, Ahmet'in elle denemesi gerekenler.
