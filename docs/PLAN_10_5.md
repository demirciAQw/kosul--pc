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
