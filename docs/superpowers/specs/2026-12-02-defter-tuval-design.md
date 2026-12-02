# Defter tuvali: sayfalar serbest, bağlantılı, tek yakınlaştırılabilir yüzey

Tarih: 2026-12-02. Durum: Ahmet onayı bekleniyor (kurucu denetimi yapıldı).

## Niyet

Ahmet tablette defteri kullanırken sıralı sayfa yapısından (1, 2, 3 … 10) ve
v9.23'ten beri gelen "sonsuz yakınlaştırma" düzeninde sayfa yapısının bozulmasından
yakınıyor. İstediği: düşüncelerin sırayla değil **bağlantılarla** ilerlediği bir defter.
Sayfalar masaya dağıtılmış kâğıtlar gibi: yakından yazılır, uzaktan bakılıp yeniden
dizilir. Aynı defter telefonda ve bilgisayarda da aynı esneklikte görülür.

Ahmet'in sözleriyle istekler:
- Defter açılınca hiç sayfa yok.
- Tam sayfadayken "Sayfa ekle" → yeni sayfa o sayfanın **altına**, ona **bağlı** eklenir.
- %10 civarına küçültünce **Pano** görünümü gelir; oradan sayfalar taşınır.
- Büyütünce eklenen sayfalar normal sayfa gibi görünür, alt alta bağlı durur, taşınabilir.
- Sayfalara ad verilebilir.
- Eski kurallar (sıralı numara vb.) temizlenir, arayüz yenilenir.
- Yeni kısım hata vermemeli.

## Hedefler

1. Tek yüzey: sayfalar dünya koordinatında (sayfa birimi, sayfa genişliği 1404) kendi
   konumlarında durur. Yakınlaştırma tek hareketle yazma düzeyinden Pano düzeyine iner.
2. Serbest tuval (Ahmet seçti, "A"): kaydırma her yöne serbest; Pano'daki yerleşim ile
   büyütülmüş görünüm aynı. Aşağı kaydırmak bağlantıyı izlemez.
3. Pano düzeyinde (eşik altı) sayfa kart olur: sürükle-taşı, ad ver, bağlantı çiz/sil.
4. Sayfa ekleme: alttaki "Sayfa ekle" düğmesi; yeni sayfa altına yerleşir + bağlantı.
5. Sayfa büyüyünce (sonsuz sayfa aşağı uzar) altında bağlı duran sayfalar aynı miktar
   aşağı kayar, üst üste binme olmaz.
6. Telefon, tablet, bilgisayar aynı ekranı kullanır (zaten `InkNotebookScreen` ortak).
7. Eski defterler kayıpsız yeni yerleşime geçer.

## Hedef dışı

- Veritabanı şeması değişmez (şema 26 kalır). Gerekli alanlar zaten var:
  `ink_note_pages.title|boardX|boardY|boardW|boardH|parentPageId`, `ink_page_links`.
- Kalem/silgi/kement/metin kutusu/görsel/el yazısı → metin mantığı değişmez; yalnızca
  hangi dönüşüm altında çizildikleri değişir.
- PDF katmanları, soru kartı çizimleri dokunulmaz.
- Yeni paket yok.

## Kaçınılacaklar (başarısızlık sayılır)

- Herhangi bir çizginin, sayfanın, öğenin kaybolması ya da yerinin kayması.
- Yakınlaştırmada/kaydırmada kalemin yanlış sayfaya ya da yanlış konuma yazması.
- Büyüyen sayfanın altındakinin üstüne binmesi.
- Pano düzeyinde kalemin çizmesi (orada kalem/parmak taşır, çizmez).
- Akıcılığın v9.27'den kötü olması (yalnız görünen sayfalar canlı kalır).

## Yaklaşımlar

1. **Defter akışını iki boyutlu yapmak (SEÇİLDİ).** `NoteFlowView`'un kalem altyapısı
   aynen kalır; sayfaların dikey dizilimi yerine Pano konumları kullanılır, en düşük
   zum ~%5'e iner, eşik altında kart görünümü + sürükleme (Pano ekranından taşınır).
   Gerekçe: en riskli ve en çok sınanmış kısım (kalem, avuç, yerel Ink, görünen aralık)
   korunur; değişen kısım saf Dart'a çekilip testlenir.
2. Pano'yu büyütülebilir yapmak: yakınlaşınca kart yerine canlı sayfa. Kalem altyapısını
   baştan bağlamak gerekir; en yüksek hata riski. Elendi.
3. İki ekranı koruyup eşikte geçiş: ucuz ama iki sistem kalır, geçişte zıplama; "tek
   tuval" isteğine ters. Elendi.

## Tasarım

### Koordinat ve zum

- Dünya birimi = sayfa birimi. Sayfa `p` dünyada `(boardX, boardY)` sol-üst köşede,
  boyutu `(p.width, p.height)` (Pano boyutu sütunları `boardW/boardH` sayfa boyutunu yansıtır).
- Görünüm: tek `TransformationController` (InteractiveViewer, `constrained: false`).
  "Genişliğe sığdır" ölçeği `fit = alanGenişliği / 1404`. Kullanıcıya gösterilen zum
  yüzdesi `z / fit`. En küçük ölçek `0.05 * fit`, en büyük mevcut `NotePageEditor.maxZoom`
  ile aynı oranda (`maxZoom * fit`).
- **Pano eşiği:** görünen yüzde `< %15` → Pano düzeyi; `≥ %15` → yazma düzeyi. Sınırda
  titremeyi önlemek için histerezis (inerken %15, çıkarken %18).
- Çift dokunuş: yazma düzeyinde "dokunulan sayfayı genişliğe sığdır"; Pano düzeyinde
  dokunulan sayfaya yakınlaş (genişliğe sığdır).

### Yazma düzeyi

- Görünür dikdörtgenle kesişen sayfalar (+ kenar payı) canlı (`_FlowPage`), diğerleri düz
  kâğıt rengi. `FlowLayout`'un yerini saf `CanvasLayout` alır: sayfa dikdörtgenleri,
  `visible(rect, margin)`, `pageAt(point)`, "görünen sayfa" = ekran ortasının üst üçte
  birindeki noktayı içeren ya da ona en yakın sayfa.
- Her sayfanın altında (sayfa dışında, sayfanın hemen altında) küçük "Sayfa ekle"
  düğmesi; yalnız yazma düzeyinde ve o sayfa görünürken. Sayfa adı sayfanın üstünde
  küçük başlık olarak görünür; dokununca ad değiştirilir.
- Kalem yalnız sayfa dikdörtgeni içinde çizer; sayfalar arası boşlukta kalem bir şey
  yapmaz (parmak kaydırır).

### Pano düzeyi

- Sayfalar kart olarak çizilir: kâğıt rengi + küçük resim (`page_thumb.dart`) + ad. Tek
  dokunma seçer; sürükleme (kalem ya da parmak) taşır; boşta sürükleme kaydırır, iki
  parmak zum.
- Bağlantılar (`ink_page_links`, `link` ve `child`) çizgi olarak hem Pano düzeyinde hem
  yazma düzeyinde görünür (`board_link_painter.dart` yeniden kullanılır).
- Üst çubukta Pano düzeyindeyken: "Bağla" modu (iki karta dokun → bağlantı), seçili
  bağlantıyı sil (Geri al SnackBar), seçili sayfayı yeniden adlandır, "Düzenle" (otomatik
  dizilim, mevcut `autoArrange`).
- Taşıma bırakılınca konum yazılır (`setBoardPositions`); üst üste bırakma serbest
  (kullanıcı isterse) ama bırakılan sayfa başka bir sayfanın tam üstüne denk gelirse
  en yakın boş yere itilir (saf fonksiyon).

### Sayfa ekleme

- Boş defter: ortada "İlk sayfayı ekle" düğmesi (şablon/boyut seçimi mevcut akıştan).
- "Sayfa ekle" (sayfa `A` altında): yeni sayfa `B`, `A` ile aynı boyut/şablon,
  konum `x = A.x`, `y = A.bottom + boşluk` (boşluk 80 birim). O yer doluysa
  "aşağı itme" kuralı (aşağıda) uygulanır. Bağlantı `A → B` türü `link` yazılır.
  Hepsi tek işlem (sayfa + konum + bağlantı; biri başarısızsa hiçbiri).
- Görünüm `B`'nin üstüne kayar.

### Aşağı itme kuralı (büyüme ve ekleme)

Saf fonksiyon `pushDown(rects, from: pageId, dy)`: `from` sayfasının alt kenarının altında
olup yatayda onunla kesişen sayfalar `dy` kadar aşağı kayar; kayanların altındakilere de
aynı kural zincirleme uygulanır. Yanda duran (yatayda kesişmeyen) sayfalara dokunulmaz.
Sayfa büyümesi (`onGrow`) ve araya sayfa ekleme bu kuralı kullanır; yazımı tek işlem.
Kalem basılıyken büyüme zaten ertelenir (mevcut kural), konum değişimi de onunla birlikte.

### Eski defterlerin geçişi

Bir defter açıldığında (ya da Pano verisi okunurken) yerleşimi "yeni" olmayan sayfa varsa
tek seferlik, deterministik dönüşüm:
- Yeni yerleşim işareti: `boardW == width && boardH == height` (sayfa boyutu). Değilse eski.
- (Ayrıntı ve güncel kural: aşağıda "Kurucu denetiminden sonra verilen kararlar" 1, 5, 8.)
- Hiç yerleşmemiş (eski sıralı) defter: sayfalar `pageNo` sırasıyla tek sütunda alt alta
  (`x = 0`, aralık 80), ardışık sayfalar arasında `link` bağlantısı yazılmaz (yalnız konum;
  bağlantıyı Ahmet ister ise çizer). *Öneri: ardışık bağlantı yazılmasın; aksi istenirse
  açılır.*
- Pano'da yerleşmiş eski defter: bkz. karar 8 (yeniden dizilir).
- Deterministik olduğu için iki cihazda aynı anda çalışsa aynı sonucu yazar; defter
  eşitlemesi kaynağı `telefon/pc`.

### Temizlenen eski kurallar

- Sayfa numarası arayüzde görünmez (sayfa adı yoksa "Adsız sayfa"). `pageNo` veritabanında
  iç kimlik olarak kalır (çizgi sahibi, eski veri).
- Sol sayfa şeridi (`_PageStrip`), tek sayfa görünümü (`NoteViewMode`, `defter.gorunum`
  tercihi yok sayılır), sayfa okları, akış sonundaki "Yeni sayfa" kartı kalkar.
- Ayrı Pano ekranı (`InkBoardScreen`, `/…/pano` rotası): rota defter ekranına Pano
  düzeyinde açılacak biçimde yönlenir; ekran dosyası silinir.
- Sıralama (yeniden dizme) işlemleri arayüzden kalkar; dışa aktarmada sayfa sırası
  konuma göre (yukarıdan aşağı, soldan sağa).

### Telefon ve bilgisayar

- Aynı `InkNotebookScreen` + yeni tuval. Telefonda dar ekran: "genişliğe sığdır" yine
  1404 birimi ekrana oturtur; Pano eşiği yüzde ile tanımlı olduğundan aynı davranır.
- Bilgisayarda fare: tekerlek kaydırır, Ctrl+tekerlek zum; sürükleme Pano düzeyinde taşır.
- Girdi kuralları (kalem/parmak, yalnız kalem ayarı) mevcut hâliyle.

### Hata vermemesi için

- Saf Dart (`domain/`): `CanvasLayout`, zum eşiği/histerezis, `pushDown`, yeni sayfa
  konumu, eski yerleşim dönüşümü, dışa aktarma sırası. Her biri birim testli (boş defter,
  tek sayfa, çakışma, sonsuz sayfa büyümesi, eski sıralı/eski Pano defteri).
- Depo işlemleri (ekle + konum + bağlantı, büyüme + itme) tek işlem; hata durumunda
  hiçbiri yazılmaz (testli).
- Widget testleri: boş defter → ilk sayfa; "Sayfa ekle" konumu; eşik altında kart görünümü
  ve sürükleme; büyütünce kalem doğru sayfaya yazıyor (dönüşüm altında koordinat).
- Her adımda `flutter analyze` + `flutter test` temiz, commit öncesi inceleme ajanı,
  sonra tablet testi (ekran görüntüsü + kare süresi).

## Kurucu denetiminden sonra verilen kararlar (Claude'un kararı, Ahmet okurken denetler)

1. **Yerleşim işareti ve tek tek yerleştirme.** Sayfa "yeni yerleşimde" sayılır:
   `boardX != null && boardY != null && boardW == width`. Yükseklik işarete girmez
   (sonsuz sayfa büyüyünce eskiye dönmesin). Sayfa boyutu yazan HER yol (`addPage`,
   `createChildPage`, `duplicatePage`, `setPageSize`/`onGrow`, müfredat defteri) tek bir
   depo yardımcısıyla `boardW/H`'yi de sayfa boyutuna eşitler. Defterde en az bir yeni
   yerleşimli sayfa varsa **toplu dönüşüm yapılmaz**; yalnız yerleşmemiş tek tek sayfalar
   yerleştirilir: `parentPageId` varsa ebeveynin sağına, yoksa tüm sayfaların en altına
   (`x = 0`). Kullanıcının dizdiği sayfalar asla yerinden oynamaz.
2. **Sıfır sayfa.** Yeni defter sayfasız açılır (`withFirstPage: false`). Son sayfa
   silinebilir. `ensureVisiblePage` kendiliğinden sayfa yaratmaz ve geri getirmez; boş
   defterde "İlk sayfayı ekle" ve (silinmiş sayfa varsa) "Silinen sayfayı geri getir"
   düğmeleri görünür. Eşitlemeden sonra defter boş kalırsa da aynı boş görünüm.
3. **Alt sayfa (sayfa içinden çapa ile).** Özellik kalır; alt sayfa ebeveynin **sağına**
   (çapanın yüksekliğinde, araya 80 birim) yerleşir, yer doluysa aşağı itilir. "Sayfa
   ekle" `parentPageId` YAZMAZ, yalnız `link`. `link`, `child` ve `konu` bağlantılarının
   hepsi çizilir.
4. **Sayfa işlemleri.** Yazma düzeyinde her sayfanın başlığının yanında "⋮" menüsü
   (yeniden adlandır, sil, çoğalt, boyut/şablon, konu, bilgi). Pano düzeyinde aynı menü
   seçili kartta. Araç çubuğundaki işlemler "görünen sayfa"ya uygulanır. Silme boşluk
   bırakır (alttakiler yukarı çıkmaz), "Geri al" SnackBar. Boyut değişimi büyütüyorsa
   aşağı itme uygulanır, küçültüyorsa kimse yer değiştirmez.
5. **Toplu dönüşüm yazılır.** Eski defter ilk açılışta bir kez dönüştürülüp yazılır
   (`LedgerService` kaynağı cihaz); defter geçmişinde "Sayfa konumu" satırları olarak
   görünür, kabul. Eski sürümdeki eş sürüm denetimiyle zaten eşitlenmez.
6. **Aşağı itme ayrıntısı.** Ölçüt `from` sayfasının ESKİ alt kenarı: üst kenarı
   `>= eskiAlt - 1` olan ve yatayda kesişen sayfalar `dy` kayar, zincirleme. Sayfalar
   **hiç üst üste binmez** (kalem hangi sayfaya yazacağını şaşırmasın): Pano'da bırakılan
   sayfa herhangi bir sayfayla kesişiyorsa en yakın boş konuma (bırakılan noktaya en yakın,
   80 birim boşluklu) kaydırılır; saf fonksiyon `nearestFreeSpot`.
7. **Okuma sırası.** Ortak saf fonksiyon `readingOrder` (yukarıdan aşağı, aynı satır
   bandında soldan sağa). Dışa aktarma, el yazısı arama sonuçları, `by_konu_view` listesi
   ve defter açılışında "son görünen sayfa yoksa ilk sayfa" bunu kullanır. `pageNo` iç
   kimlik.
8. **Eski Pano defterleri.** Kart konumu ölçeklenmez (uzun sayfalarda çok çakışırdı);
   bağlantı ağacı varsa `layoutTree`, yoksa `pageNo` sırasıyla tek sütun, sayfa boyutlarıyla
   yeniden dizilir. Eski Pano'daki kart yeniden boyutlandırma kalkar (kart = sayfa boyutu).

## Kurucuya bırakılanlar

- Kart görünümündeki küçük resmin önbellek stratejisi.
- Histerezis değerlerinin ince ayarı (%15/%18 başlangıç).
- Pano düzeyindeki üst çubuğun düğme sırası ve simgeleri.
- `CanvasLayout`'un iç veri yapısı (doğrusal tarama yeterli; sayfa sayısı yüzlerle sınırlı).
