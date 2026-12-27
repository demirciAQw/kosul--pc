# Koçum 10.5 planı

Amaç: koç veri toplar. Olan bitene bakıp merak ettiğini kendisi sorar, cevapları saklar, eksikleri bu veriden söyler.

## Bakılanlar
- My Study Life ve açık kaynak ders programı uygulamaları: haftalık program tek yerde durur; ödevde başlangıç, bitiş ve hatırlatma vardır. Kod alınmadı.
- PITCH (arXiv 2509.24073, günlük plan ve yansıtma için kendiliğinden yazan yardımcı): sabit saatli sorular uygunsuz ana denk geliyor, aynı hedefte ısrar ve bitmeyen sohbet bıktırıyor; kısa mesaj, tek soru, konuyu bırakabilmek işe yarıyor.
- Sonuç: soru saatten değil OLAYDAN doğar; tek soru; metin telefonda hazırlanır (token yok); Claude yalnız öğrenci cevap verince çalışır.

## Yapılacaklar
1. **Bildirim:** izin ilk açılışta istenir; "Bildirimler ve alarmlar" ekranı neyin kapalı olduğunu ve düzeltme düğmesini gösterir; deneme bildirimi ve deneme alarmı.
2. **Çalışma saatleri:** takvimdeki etütler ve tek seferlik planlar. Her birinin "ne yapılacak"ı vardır (`oturum_planlari`). 5 dakika önce sesli alarm.
3. **Alarm:** kendi Kotlin servisimiz; sesler telefonun Türkçe sesi ve bu depoda üretilen tonlar; titreşim; Kapat, Bugün sustur; ayarları.
4. **Koçun soruları:** olaylar (oturum bitti, çalışma saati geçti, yapılacak işaretlendi, okul çıktı, uygulama açıldı) ve merak listesi (eksik veri). Bugün'de "Koç soruyor" kartı, sohbette koç mesajı, uygulama kapalıysa bildirim. Sorulacak bir şey yoksa susar. Sabit saat yoktur.
5. **Koçun takvimi** (Araçlar): gün gün, ders ders kısa notlar (`koc_gunluk`), kaynağıyla. "İşlendi ama hâlâ yanlış" gibi sonuçlar telefonda, yanlış defteri ve denemelerden hesaplanır.
6. **Ödev ve görev:** başlangıç, bitiş, her gün, otomatik hatırlatma, işaretleme.
7. **Haftalık sabit program** Ayarlar'dan kalkar, satırları takvime taşınır (yedekten dönünce de).
8. **Token:** kısa ve önbellekte kalan yönerge, az değişen bağlam ayrı ve önbellekli, kısa kimlikler, bir saatlik önbellek, kullanım dökümü.
9. **Soru çözme ve deftere yazma:** koç önce soruyu kısa ve okul yöntemiyle çözer; aynı yanıtta her sorunun yeri, etiketleri ve kısa tarifi gelir, telefon keser ve deftere ekler. İkinci istek ve ikinci görsel yoktur. Aynı ekin aynı yeri ikinci kez kaydedilmez; koç kartından geri alınır.
10. **Koçun kendi soru tarifi** (`soru_ozetleri`): konu, beceri, hata türü, bir satır özet. Arama telefonda yapılır, koça yalnız eşleşen satırlar gider. Eski sorulara koç onları açtıkça yazılır.
11. **Koçla keşif:** üstte sorular, altta koçun paneli. Koç soru öne çıkarabilir; öğrenci dokununca koç hangi soruya bakıldığını sonraki mesajda görür.
12. **Kayıt bölümü:** koçun yazdığı her şey yanıtın sonundaki gizli `<kayit>` satırlarıyla gelir ve telefonda çalışır; kayıt için ikinci istek gitmez. Çalışmayan kaydı koç bir sonraki mesajda görür.
13. **Alarm onayı:** koçun kurduğu alarm kapalı durur; küçük Evet/Hayır telefonda açar ya da siler, Claude'a mesaj gitmez.
14. **En son temizlik:** kullanılmayan kod, yerine yenisi gelen menüler. Özellik ve veri kaybı yok.
