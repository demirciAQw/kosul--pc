# G3 + G4 uygulama planı (koç)

Kaynak: `docs/GUNCEL_GOREVI.md` G3/G4. Bu plan salt okunur incelemeyle çıkarıldı (2026-11-29).
Şema sırası: G2 şemayı değiştirmez (23). G3 = şema 24, G4 = şema 25. Sürüm: G3 v9.25.0, G4 v9.26.0.

## Bulgular
- `kocum` CLI'da `ozet/iliski/ara/gizli` YOK. MCP'de (`lib/mcp/kocum_tools.dart`) `ozet` (sayılar) ve
  `ara` (soru + anlık, `normalizeTr`) var; MCP salt okumada `PRAGMA query_only = ON` (`lockReadOnly`).
- "gizli kuralı" ve "okuma günlüğü" hiçbir yerde tanımlı değil → aşağıda tanımlandı.
- Kişilik kaynağı: `<eski>/CLAUDE.md` ("Koç olarak nasıl davranırsın" 1–10). "Ben" ve
  "Amaçlarım" bölümleri KİŞİSEL: koda yazılmaz (depo uzak sunucuya gidiyor). Kodda yalnız davranış kuralları.
- `claude_request.dart`: tek `user` mesajı, `system` bloğu ve `cache_control` yok; `sse.dart` usage okumuyor.
- `test/claude_api/claude_hygiene_test.dart` claude_api içinde `app_meta`, `appDatabaseProvider`,
  `customStatement` yasaklıyor → sayaç/veritabanı işleri `features/koc/data`'ya.
- `ledgerExcludedTables` dışındaki HER tablo senkron olur. Yerel tablolar: `ledgerExcludedTables`,
  masaüstü `skippedTables`, `tombstoneExempt` (`desktop/import/domain/import_rules.dart`).
- Testlerde sabit `23` (board_data, notebook_db, pdf_data, pdf_question_data×2, solve_data×2, health_data):
  `AppDatabase.kSchemaVersion` sabitine çevrilmeli.
- Güvenlik açığı: CLI `sorgu` her SELECT'i çalıştırır (gizli ve `degisiklikler` JSON'u okur); `duzelt`
  her senkron tabloya yazar.
- Bildirim: `ReminderService` ve `SessionChronometer` aynı eklentide ayrı `initialize` çağırıyor →
  dokunma işleyicisi için tek `initNotificationsOnce`.
- Gezinme: `StatefulShellRoute.indexedStack` 6 dal; yeni dal SONA eklenir. `test/tablet_menu_test.dart`
  her rotanın `tabletMenuGroups`'ta olmasını denetler.
- Yeniden kullan: `features/sync/domain/network_rules.dart` `parseComputerAddress` (Ollama adresi),
  `anlik/domain/anlik_search.dart` `sleepNights`, `handwriting/data/page_text_repository.dart`.

## Kararlar
1. Gizli: ayrı senkron tablo `koc_gizli` (id = `'<tablo>:<satırId>'`). Gizlenebilir: `anlik_notes`,
   `question_cards`, `ink_note_pages`, `koc_sohbet`, `koc_hakkimda`. CLI/MCP gizli EKLEYEBİLİR, kaldıramaz.
2. Okuma günlüğü: yerel `koc_okuma_gunlugu` (deftere/eşitlemeye girmez). Uygulama, CLI, MCP yazar.
3. Sayaç: yerel `koc_kullanim` (gün başına satır). Sohbet süresi `koc_sohbet` zamanlarından hesaplanır.
4. Ayarlar `app_meta`: `koc.ayarlar` (model, günlük sınır, ikinci görüş, Ollama), `koc.mesaj` (G4).
5. Eşitlenen: sohbet, Hakkımda, gizli. Yerel: okuma günlüğü, kullanım, bildirimler.
6. Sağlık: ozet/iliski uygulamada uykuyu yalnız `saglik.rapora_dahil` açıksa içerir. CLI/MCP uyku HİÇ.
   G4 kuralları yerel çalışır, Claude'a gitmez; uykuyu ayardan bağımsız kullanabilir.
7. Koç sekmesi: telefonda alt çubuğa 6. sekme "Koç" (dal sona); tablette menü girdisi `koc`
   (`MenuNav.shell`). Masaüstü isteğe bağlı.
8. İkinci görüş: geçmişsiz bağımsız istek (ozet + son mesaj). Kademe: Sonnet→Opus, Opus/Fable→Sonnet;
   ya da Ollama (yalnız yerel ağ). Sonuç `rol=ikinci_gorus`, ana geçmişe girmez.
9. "Cevap": koç bildiriminden sonra aynı gün sohbete yazılan ilk Ahmet mesajı.
10. Koç mesajları cihaza özel; `koc.mesaj.acik` varsayılanı telefonda açık, tablette kapalı.
11. CLI `sorgu`: `saglik_*`, `koc_*`, `degisiklikler`, `cakismalar`, `sqlite_*`, `main.`/`temp.` reddedilir;
    gizli kayıt varken `anlik_notes`, `question_cards`, `ink_page_text`, `ink_note_pages` için `sorgu`
    REDDEDİLİR (basit ve güvenli; testle belgelenir). `duzelt`/`sil-oner` koç tablolarını reddeder.
    `disa-aktar` gizli notu yazmaz. MCP `yanlis_sorular`/`konu_analizi` gizliyi süzer. Rapor (`ai_report`)
    gizli soruları çıkarır.

## Tablolar
Şema 24 (G3):
- `koc_sohbet`: id PK (uuidv7), rol (`ahmet|koc|ikinci_gorus`), metin, kaynak (`claude|ollama|yerel|bildirim|ben`),
  model?, bildirim_id?, created_at. İndeks created_at. SENKRON.
- `koc_hakkimda`: id, metin, tur (`olgu|oruntu`), kaynak (`ben|koc`), sira, created_at, updated_at. SENKRON.
- `koc_gizli`: id (`tablo:satır`), tablo, satir_id, created_at. İndeks tablo. SENKRON.
- `koc_okuma_gunlugu`: id, zaman (epoch sn), kanal (`uygulama|cli|mcp`), komut (`ozet|iliski|ara|sohbet|ikinci_gorus`),
  turler (JSON), adet (JSON). YEREL.
- `koc_kullanim`: id = 'YYYY-AA-GG', istek, input, output, cache_read, cache_creation, updated_at. YEREL.
Şema 25 (G4):
- `koc_bildirimler`: id, bildirim_no (5200–5209), sablon, metin, neden, zaman (epoch sn),
  durum (`planli|iptal|gonderildi`), acildi?, cevaplandi?, created_at. YEREL.
Göç: `if (from < 24) createTable×5 + indeksler`; `if (from < 25) createTable(kocBildirimler)`;
sondaki `installTriggers(rebuild: true)`. `core/database/koc_tables.dart`: `kocLocalTables`.
`tableLabels`: 'Koç sohbeti', 'Hakkımda', 'Koçtan gizlenenler'. Yedek ZIP tüm veritabanı (koç tabloları girer;
API anahtarı girmez — Ayarlar yedek kartına bir cümle).

## G3 dosyaları
- `lib/features/koc/domain/` (saf Dart): `koc_veri.dart` (OturumOzu, SoruOzu, DenemeOzu, PlanOzu, AnlikOzu,
  UykuGecesi, KocVeri), `koc_ozet.dart` (`kocOzet(KocVeri, {sinir=1500})`, `tahminiToken = ceil(len/4)`,
  eşikler oturum≥5, konu≥8, deneme≥3, duygu≥14 gün; altında "veri yetersiz (n=…)"; her metrikte n; hedef
  ~1300 tahmini token, aşarsa düşük öncelikli bölümden kes + "(kısaltıldı)"), `koc_iliski.dart` (pearson,
  spearman, `kocIliski(v, {gun=60, enAz=21})`, n<21 "hesaplanmadı (n=…)", "var" = |rho|≥0,3 ve |rho|>2/√n,
  metinde nedensellik uyarısı), `koc_ara.dart` (AraTur anlik|soru|sayfa|sohbet, `araParcasi`, tür başına sınır),
  `koc_gizli.dart` (`gizlenebilirTablolar`, `gizliId`, `GizliKume`), `koc_sistem_istemi.dart` (sabit metin,
  tarih/değişken YOK, ≥600 tahmini token ki önbellek çalışsın; görevdeki "Genel sohbet." ve "Hakkımda."
  paragrafları AYNEN; öneri biçimi `<hakkimda tur="olgu|oruntu">…</hakkimda>`; `kocIkinciGorusIstemi`),
  `koc_istek.dart` (`kocIstekKur`: gizli ve ikinci_gorus atılır, son 8 mesaj, ardışık aynı roller birleşir,
  ilk mesaj user, son user; `ekBaglam` G4 geç saat için), `koc_hakkimda_oneri.dart`, `koc_kullanim.dart`
  (`sinirDoldu`, `bugunlukYeterMetni`, `sohbetSuresi` 5 dk boşluk), `coach_model.dart` (`CoachModel` arayüzü,
  `KocYanit`, `KocModelSecimi` sonnet 'claude-sonnet-5-5' / opus 'claude-opus-5-5' / fable 'claude-fable-5-2',
  `ikinciGorusKademesi`), `koc_ayarlar.dart` (varsayılan günlük sınır 300000 token).
- `lib/features/koc/data/` (drift + saf Dart, flutter YOK; CLI de içe aktarır): `koc_veri_okuyucu.dart`
  (sabit parametreli SQL; gizliler süzülür; `uyku` bayrağı yalnız uygulama verir), `koc_gizli_deposu.dart`,
  `koc_okuma_gunlugu.dart` (`DbOkumaGunlugu`, MCP için `KilitliDbOkumaGunlugu`: try/finally query_only OFF →
  sabit INSERT → ON), `koc_arama_deposu.dart`, `koc_araclari.dart` (TEK KAPI: ozet/iliski/ara + günlük),
  `koc_sohbet_deposu.dart`, `koc_hakkimda_deposu.dart`, `koc_kullanim_deposu.dart`, `koc_ayar_deposu.dart`,
  `claude_coach_model.dart` (sistem iki blok: [kurallar + cache_control ephemeral] + [Hakkımda + ozet + ek bağlam];
  effort 'medium'), `ollama_coach_model.dart` (`POST http://<ip>:11434/api/chat` stream:false; yalnız yerel ağ; 60 sn).
- `lib/features/claude_api/` (anahtar kuralları AYNEN): `buildClaudeChatRequest` (system blokları,
  `cache_control`, çok mesaj; thinking/temperature/top_p/top_k YOK), `sse.dart` `ClaudeUsage`
  (message_start usage 4 alan; message_delta output_tokens üzerine yazar), `ClaudeClient.send` + reply.usage.
  Mevcut `buildClaudeRequest` değişmez. Hijyen testi `lib/features/koc`'u da tarar.
- Sunum: `koc_providers.dart` (sohbet denetleyici: sınır doluysa yerel "bugünlük yeter", istek gitmez),
  `koc_screen.dart` (`/koc`, `?bildirim=`), `hakkimda_screen.dart`, `gizli_kayitlar_screen.dart`,
  `okuma_gunlugu_screen.dart`, `koc_ayarlar_karti.dart` (model, sınır, bugünkü sayaçlar + sohbet süresi,
  "Console'da aylık harcama limiti koy" uyarısı, ikinci görüş/Ollama). "Koçtan gizle" menüsü: anlık düzenleyici,
  soru detayı, defter sayfası. Gezinme: routes/router (dal sona), app_shell (6. hedef), tablet_menu.
- CLI: `ozet [--json]`, `iliski`, `ara <metin>`, `gizli liste|ekle`, `okuma-gunlugu`. MCP: `koc_ozet`, `koc_iliski`,
  `ara` → KocAraclari. Belgeler: KOCUM_ARACI.md, CLAUDE_CODE.md, CLAUDE.md.

## G4 dosyaları
- `koc_mesaj_kurallari.dart` (saf): girdi (simdi, acik, siklik az|normal|sik, sessiz 23:30–07:00, yatma?,
  susBitis?, gecmis, sonAnlik, bugunCalismaDk, gunlukHedefDk, planKalan, dunUykuDk) → karar (var/yok, şablon,
  metin, neden). Sıra: kapalı → sus → sessiz saat → yatma (o gecenin yatma mesajı gittiyse hepsi yok) →
  günlük tavan min(3, sıklık+1) → art arda 2 cevapsız + 24 saat → bugün cevapsız varsa yok → yatma adayı →
  tetikleyiciler (anlik_yok 48 sa, plan_engel ≥17:00 ve <%50 hedef, uyku_kisa <13:00 ve <360 dk, hedef_gecti).
  Aday zamanlar: az 19:00; normal 13:00,19:30; sık 10:00,15:00,20:00; + yatma. Şablonlar tek cümle,
  suçlamasız (yasak: "yine", "hiç", "neden yapmadın", "tembel", "başarısız"). `kocMesajPlani` 48 saat ileri
  benzetim (planlanan cevapsız sayılır). `gecSaatBaglami`.
- `core/notifications/notifications_init.dart` (tek init + dokunma akışı), `koc_bildirim_servisi.dart`
  (kanal `kocum_koc`, `zonedSchedule` inexactAllowWhileIdle, payload `koc:<id>`, 5200–5209 iptal/yeniden planla),
  `app.dart` yaşam döngüsü (onResume/onHide yeniden planla; veri değişiminde 2 sn erteleme), dokunma →
  `/koc?bildirim=<id>`, bildirim metni sohbete koç mesajı olarak düşer; LLM isteği ancak Ahmet yazınca.
- Ayarlar kartı: aç/kapat, sıklık, sessiz saatler, yatma saati, günlük hedef, "3 gün sus" tek dokunuş.
- Testler: her kural ayrı saf test (saat, uyku, cevap geçmişi → var/yok).

## Riskler
`sorgu` delinmesi; gizli işaretinin eşitlemeye kadar gecikmesi; önbellek alt sınırı (≥512 token);
Fable ZDR'de 400; inexact zamanlama kayması; iki cihaz aynı anda mesaj; 6 sekmede dar ekran taşması;
Ollama düz HTTP (uyarı); sabit `23` testleri.
