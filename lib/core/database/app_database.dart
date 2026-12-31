import 'package:drift/drift.dart';

import '../ledger/ledger_service.dart';
import 'converters.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [
  Books,
  ContentNodes,
  CurriculumNodes,
  StudyPlans,
  PlanTasks,
  StudySessions,
  SessionItems,
  QuestionCards,
  ReviewStates,
  MockExams,
  MockExamSections,
  TestResults,
  StudyNotes,
  NotePhotos,
  OcrResults,
  AppMeta,
  AnlikNotes,
  Tags,
  AnlikNoteTags,
  QuestionCardTags,
  QuestionExtras,
  People,
  AnlikNotePeople,
  AnlikLinks,
  Degisiklikler,
  Baglam,
  Cakismalar,
  EsitlemeDurum,
  SilmeOnerileri,
  InkStrokes,
  PdfDocuments,
  InkNotebooks,
  InkNotePages,
  InkNotebookTags,
  InkNotebookPeople,
  InkPageTags,
  InkPagePeople,
  PdfPageLayers,
  InkPageText,
  SaglikGunluk,
  SaglikStres,
  SaglikUykuOturum,
  InkFolders,
  InkPageLinks,
  InkPageItems,
  KocSohbet,
  KocHakkimda,
  KocGizli,
  KocOkumaGunlugu,
  KocKullanim,
  SolvedQuestions,
  KocBildirimler,
  KocKanallar,
  TakvimKalemleri,
  Yapilacaklar,
  EkranSuresi,
  KocCizelge,
  OkuldaIslenen,
  KocTakipler,
  KocDosyalar,
  KocBilgiler,
  KocProjeler,
  OturumPlanlari,
  UzunGorevler,
  KocGunluk,
  SoruOzetleri,
  Alarmlar,
  KocGorevler,
  KocTablolar,
  KocTabloSatirlari,
  KocAnlasmalar,
  KitapParcalari,
  KitapNotlari,
])
class AppDatabase extends _$AppDatabase {
  /// Testlerde: `AppDatabase(NativeDatabase.memory())`
  AppDatabase(QueryExecutor executor, [this.ledgerSource = 'telefon']) : super(executor);

  /// Bu cihazın değişiklik defterindeki varsayılan kaynağı: `telefon` ya da `pc`.
  final String ledgerSource;

  /// v2: fotoğrafsız/çözümsüz kartlar, soru numarası, kitapsız oturum, denemeler.
  /// v3: testlerin kesin soru sayısı, planların tamamlanma tarihi.
  /// v4: test ilerlemesi (çözüldü/çözülmedi), "Diğer" nedeni için açıklama.
  /// v5: kartlarda serbest konu/kazanım adı (karneden içe aktarma).
  /// v6: eski sürümlerden kalan yetim tekrar kayıtlarını temizler.
  /// v7: ders notları (study_notes).
  /// v12: anlık notlar, ortak etiketler, kişiler ve bağlar.
  /// v13: değişiklik defteri, bağlam, çakışmalar, senkron imleçleri; tetikleyiciler.
  /// v14: silme önerileri (Claude silmez, işaretler).
  /// v15: kalem çizgileri (ink_strokes), noktalar sıkıştırılmış BLOB.
  /// v16: PDF belgeleri (pdf_documents): satır senkron olur, dosya olmaz.
  /// v17: soru kartında PDF koordinatı (pdf_document_id, pdf_page, pdf_box_*).
  /// v18: çizgi -> soru bağı (ink_strokes.question_id), çözüm katmanları.
  /// v19: kalemli defter (ink_notebooks, ink_note_pages) ve etiket/kişi bağları.
  /// v20: PDF sayfa katmanları (pdf_page_layers): çizim katmanları (full/question), dosya değişmez.
  /// v21: el yazısı metni (ink_page_text): sayfa başına türev metin, çizgiler değişmez.
  /// v22: sağlık verisi (saglik_gunluk, saglik_stres, saglik_uyku_oturum); defter dışı.
  /// v23: defter klasörleri, sayfa başlığı/konu/alt sayfa/Pano konumu, sayfa bağlantıları, sayfa öğeleri.
  /// v24: koç (koc_sohbet, koc_hakkimda, koc_gizli senkron; koc_okuma_gunlugu, koc_kullanim yerel).
  /// v25: koç bildirimleri (koc_bildirimler, yerel).
  /// v26: çözülen sorular (solved_questions, senkron): tablet "bu hatayı öğrendim mi?" girdisi.
  /// v27 (Koçum 10.0): koç kanalları (koc_sohbet.kanal, koc_kanallar), haftalık takvim,
  /// yapılacaklar, ekran süresi (yerel), koçun gizli çizelgesi ve takipleri (yerel), okulda
  /// işlenenler, sohbet ekleri (koc_sohbet.ekler).
  /// v28: sohbet dosyalarının kaydı (koc_dosyalar, yerel).
  /// v29: koçun bilgi deposu (koc_bilgiler, senkron).
  /// v30: kayıt etiketlerinde kişi adı kalmaz (`ogrenci`, `ogrenci_dedi`); veri aynı kalır.
  /// v31: koç projeleri (koc_projeler, senkron); sohbetlerde proje ve sabitleme.
  /// v32: günlük sağlık özetinde egzersiz (yerel; defter dışı).
  /// v33: çalışma saatlerinin içeriği (oturum_planlari) ve koçun takvimi (koc_gunluk), soruların
  /// koç için tarifi (soru_ozetleri) ve sesli alarmlar, senkron;
  /// yapılacaklarda başlangıç, her gün ve hatırlatma; koç sorularında olay ve anahtar.
  /// v34: uzun vadeli görevler (uzun_gorevler, senkron); alarmların türü.
  /// v35: koçun görevleri ve tabloları (koc_gorevler, koc_tablolar, koc_tablo_satirlari, senkron), anlaşmalar (koc_anlasmalar, senkron);
  /// uyku verimi, okulda işlenenin yeri (okul | dyk), "Koçun dosyaları"na konan dosya.
  /// v36: MEB kitaplarından okunan konu notları ve okumanın ilerlemesi (kitap_parcalari, kitap_notlari, yerel).
  @override
  int get schemaVersion => kSchemaVersion;

  /// Kablosuz eşitleme sürüm denetimi örneksiz okuyabilsin diye (`SyncClient`/`SyncServer` varsayılanı).
  static const kSchemaVersion = 38;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          // Aynı anda yalnızca BİR koşan oturum olabilir: kısmi benzersiz indeks.
          await customStatement(
            'CREATE UNIQUE INDEX ux_single_running_session '
            "ON study_sessions(status) WHERE status = 'running'",
          );
          await _createV2Indexes();
          await _createLedgerTables(m);
          await _createInkIndexes();
          await _createNotebookIndexes();
          await _createPdfLayerIndexes();
          await _createPageTextIndexes();
          await _createHealthIndexes();
          await _createBoardIndexes();
          await _createKocIndexes();
          await _createKocBildirimIndexes();
          await _createSolvedIndexes();
          await _createV27Indexes();
          await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_dosya_zaman ON koc_dosyalar(created_at)');
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(sessionItems, sessionItems.subject);
            await m.addColumn(sessionItems, sessionItems.activity);
            await m.createTable(mockExams);
            await m.createTable(mockExamSections);
            // Tablo yeniden kurulur: soru fotoğrafı isteğe bağlı olur, "çözüm
            // zorunlu" CHECK kuralı kalkar, yeni sütunlar eklenir. Drift eski
            // indeksleri kendisi yeniden oluşturur. (Bu aşamada foreign_keys
            // kapalıdır; tekrar durumları silinmez.)
            await m.alterTable(TableMigration(questionCards, newColumns: [
              questionCards.questionNo,
              questionCards.testLabel,
              questionCards.sessionItemId,
              questionCards.mockExamId,
              questionCards.reasonNote,
              questionCards.topicText,
              questionCards.correctAnswer,
              questionCards.givenAnswer,
            ]));
            await _createV2Indexes();
          }
          if (from < 3) {
            await m.addColumn(contentNodes, contentNodes.questionCount);
            await m.addColumn(studyPlans, studyPlans.completedAt);
          }
          if (from < 4) {
            await m.createTable(testResults);
            // v2 geçişindeki alterTable güncel tanımı kurduğu için sütun zaten
            // var olabilir; yalnızca eksikse ekle.
            final cols = await customSelect('PRAGMA table_info(question_cards)').get();
            if (!cols.any((c) => c.read<String>('name') == 'reason_note')) {
              await m.addColumn(questionCards, questionCards.reasonNote);
            }
            await _createV2Indexes();
          }
          if (from < 8) {
            final cols = await customSelect('PRAGMA table_info(question_cards)').get();
            final names = {for (final c in cols) c.read<String>('name')};
            if (!names.contains('correct_answer')) await m.addColumn(questionCards, questionCards.correctAnswer);
            if (!names.contains('given_answer')) await m.addColumn(questionCards, questionCards.givenAnswer);
          }
          if (from < 7) {
            await m.createTable(studyNotes);
          }
          if (from < 6) {
            await customStatement(
              'DELETE FROM review_states WHERE card_id NOT IN (SELECT id FROM question_cards)',
            );
          }
          if (from < 5) {
            final cols = await customSelect('PRAGMA table_info(question_cards)').get();
            if (!cols.any((c) => c.read<String>('name') == 'topic_text')) {
              await m.addColumn(questionCards, questionCards.topicText);
            }
          }
          // Notlar tablosundan (v7) sonra: fotoğraflar ona bağlı.
          if (from < 9) {
            await m.createTable(notePhotos);
          }
          // Fotoğraflardaki metin (ML Kit).
          if (from < 10) {
            await m.createTable(ocrResults); // yeni sütunlarla birlikte oluşur
          }
          if (from == 10) {
            await m.addColumn(ocrResults, ocrResults.structureJson);
          }
          // Anlık notlar ve etiketler (v12). Sıra: bağlananlar önce.
          if (from < 12) {
            await m.createTable(anlikNotes);
            await m.createTable(tags);
            await m.createTable(anlikNoteTags);
            await m.createTable(questionCardTags);
            await m.createTable(people);
            await m.createTable(anlikNotePeople);
            await m.createTable(anlikLinks);
          }
          if (from < 13) await _createLedgerTables(m);
          if (from < 14) await m.createTable(silmeOnerileri);
          if (from < 15) {
            await m.createTable(inkStrokes);
            await _createInkIndexes();
          }
          if (from < 16) await m.createTable(pdfDocuments);
          // v2'deki alterTable güncel tanımı kurduğu için (from < 2) sütunlar
          // zaten olabilir; yalnızca eksikse ekle (12→17, 14→17, 16→17 hepsi buradan).
          if (from < 17) {
            final cols = await customSelect('PRAGMA table_info(question_cards)').get();
            final names = {for (final c in cols) c.read<String>('name')};
            if (!names.contains('pdf_document_id')) await m.addColumn(questionCards, questionCards.pdfDocumentId);
            if (!names.contains('pdf_page')) await m.addColumn(questionCards, questionCards.pdfPage);
            if (!names.contains('pdf_box_left')) await m.addColumn(questionCards, questionCards.pdfBoxLeft);
            if (!names.contains('pdf_box_top')) await m.addColumn(questionCards, questionCards.pdfBoxTop);
            if (!names.contains('pdf_box_right')) await m.addColumn(questionCards, questionCards.pdfBoxRight);
            if (!names.contains('pdf_box_bottom')) await m.addColumn(questionCards, questionCards.pdfBoxBottom);
          }
          // v18: çizgi -> soru bağı. ink_strokes v15'te güncel tanımla kurulmuş olabilir.
          if (from < 18) {
            final cols = await customSelect('PRAGMA table_info(ink_strokes)').get();
            final names = {for (final c in cols) c.read<String>('name')};
            if (!names.contains('question_id')) await m.addColumn(inkStrokes, inkStrokes.questionId);
            await customStatement('CREATE INDEX IF NOT EXISTS ix_ink_question ON ink_strokes(question_id, attempt_no)');
          }
          // v19: tablolar yoksa kurulur (IF NOT EXISTS: Drift'in createTable'ı da öyle).
          if (from < 19) {
            await m.createTable(inkNotebooks);
            await m.createTable(inkNotePages);
            await m.createTable(inkNotebookTags);
            await m.createTable(inkNotebookPeople);
            await m.createTable(inkPageTags);
            await m.createTable(inkPagePeople);
            await _createNotebookIndexes();
          }
          // v20: tablo yoksa kurulur (14/18/19 → 20 hepsi buradan).
          if (from < 20) {
            await m.createTable(pdfPageLayers);
            await _createPdfLayerIndexes();
          }
          // v21: tablo yoksa kurulur (14/17/19/20 → 21 hepsi buradan).
          if (from < 21) {
            await m.createTable(inkPageText);
            await _createPageTextIndexes();
          }
          // v22: sağlık tabloları (14/20/21 → 22 hepsi buradan); eskilere dokunulmaz.
          if (from < 22) {
            await m.createTable(saglikGunluk);
            await m.createTable(saglikStres);
            await m.createTable(saglikUykuOturum);
            await _createHealthIndexes();
          }
          // v23: tablolar yoksa kurulur; sütunlar yalnızca eksikse eklenir (v19 öncesinden
          // gelenlerde ink_notebooks/ink_note_pages yukarıda zaten güncel tanımla kurulmuştur).
          if (from < 23) {
            await m.createTable(inkFolders);
            await m.createTable(inkPageLinks);
            await m.createTable(inkPageItems);
            final nb = {for (final c in await customSelect('PRAGMA table_info(ink_notebooks)').get()) c.read<String>('name')};
            if (!nb.contains('folder_id')) await m.addColumn(inkNotebooks, inkNotebooks.folderId);
            final pg = {for (final c in await customSelect('PRAGMA table_info(ink_note_pages)').get()) c.read<String>('name')};
            if (!pg.contains('title')) await m.addColumn(inkNotePages, inkNotePages.title);
            if (!pg.contains('konu_id')) await m.addColumn(inkNotePages, inkNotePages.konuId);
            if (!pg.contains('parent_page_id')) await m.addColumn(inkNotePages, inkNotePages.parentPageId);
            if (!pg.contains('board_x')) await m.addColumn(inkNotePages, inkNotePages.boardX);
            if (!pg.contains('board_y')) await m.addColumn(inkNotePages, inkNotePages.boardY);
            if (!pg.contains('board_w')) await m.addColumn(inkNotePages, inkNotePages.boardW);
            if (!pg.contains('board_h')) await m.addColumn(inkNotePages, inkNotePages.boardH);
            await _createBoardIndexes();
          }
          // v24: koç tabloları (14/22/23 → 24 hepsi buradan); eskilere dokunulmaz.
          if (from < 24) {
            await m.createTable(kocSohbet);
            await m.createTable(kocHakkimda);
            await m.createTable(kocGizli);
            await m.createTable(kocOkumaGunlugu);
            await m.createTable(kocKullanim);
            await _createKocIndexes();
          }
          // v25: koç bildirimleri (yerel).
          if (from < 25) {
            await m.createTable(kocBildirimler);
            await _createKocBildirimIndexes();
          }
          // v26: çözülen sorular (14/17/19/20/22/23/24/25 → 26 hepsi buradan).
          if (from < 26) {
            await m.createTable(solvedQuestions);
            await _createSolvedIndexes();
          }
          // v27: koç kanalları, takvim, yapılacaklar, ekran süresi.
          if (from < 27) {
            // 24'ten önceki kurulumda koc_sohbet yukarıda güncel şemayla (kanal dahil) kuruldu;
            // sütun varsa yeniden eklenmez.
            if (!await _hasColumn('koc_sohbet', 'kanal')) await m.addColumn(kocSohbet, kocSohbet.kanal);
            if (!await _hasColumn('koc_sohbet', 'ekler')) await m.addColumn(kocSohbet, kocSohbet.ekler);
            await m.createTable(kocKanallar);
            await m.createTable(takvimKalemleri);
            await m.createTable(yapilacaklar);
            await m.createTable(ekranSuresi);
            await m.createTable(kocCizelge);
            await m.createTable(okuldaIslenen);
            await m.createTable(kocTakipler);
            await _createV27Indexes();
          }
          // v28: koça gelen her türden dosyanın kaydı (yerel).
          if (from < 28) {
            await m.createTable(kocDosyalar);
            await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_dosya_zaman ON koc_dosyalar(created_at)');
          }
          // v29: koçun bilgi deposu. Yalnız yeni tablo eklenir; eski veriye dokunulmaz.
          if (from < 29) await m.createTable(kocBilgiler);
          if (from < 30) await _etiketleriAdsizYap();
          // v31: projeler. Eski sohbetler projesiz ve sabitsiz kalır; mesajlara dokunulmaz.
          if (from < 31) {
            await m.createTable(kocProjeler);
            if (!await _hasColumn('koc_kanallar', 'proje_id')) await m.addColumn(kocKanallar, kocKanallar.projeId);
            if (!await _hasColumn('koc_kanallar', 'sabit')) await m.addColumn(kocKanallar, kocKanallar.sabit);
          }
          // v32: egzersiz sütunları (22'den önce gelende tablo yukarıda güncel tanımla kuruldu).
          if (from < 32) {
            if (!await _hasColumn('saglik_gunluk', 'egzersiz_dk')) await m.addColumn(saglikGunluk, saglikGunluk.egzersizDk);
            if (!await _hasColumn('saglik_gunluk', 'egzersiz_ozet')) await m.addColumn(saglikGunluk, saglikGunluk.egzersizOzet);
          }
          if (from < 33) {
            await m.createTable(oturumPlanlari);
            await m.createTable(kocGunluk);
            await m.createTable(soruOzetleri);
            await m.createTable(alarmlar);
            await _createV33Indexes();
            for (final c in [yapilacaklar.baslangic, yapilacaklar.herGun, yapilacaklar.bitenGunler, yapilacaklar.hatirlatma]) {
              if (!await _hasColumn('yapilacaklar', c.name)) await m.addColumn(yapilacaklar, c);
            }
            for (final c in [kocTakipler.olay, kocTakipler.anahtar]) {
              if (!await _hasColumn('koc_takipler', c.name)) await m.addColumn(kocTakipler, c);
            }
          }
          // v34: 33'ten önce gelende alarmlar yukarıda güncel tanımla kuruldu.
          if (from < 34) {
            await m.createTable(uzunGorevler);
            if (!await _hasColumn('alarmlar', 'tur')) await m.addColumn(alarmlar, alarmlar.tur);
          }
          // v35: yeni tablolar; eski tablolara varsayılanlı sütun (yukarıda güncel tanımla kurulmuş olabilir).
          if (from < 35) {
            await m.createTable(kocGorevler);
            await m.createTable(kocTablolar);
            await m.createTable(kocTabloSatirlari);
            await m.createTable(kocAnlasmalar);
            await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_tablo_satiri ON koc_tablo_satirlari(tablo_id, gun)');
            if (!await _hasColumn('saglik_gunluk', 'uyku_verim')) await m.addColumn(saglikGunluk, saglikGunluk.uykuVerim);
            if (!await _hasColumn('okulda_islenen', 'yer')) await m.addColumn(okuldaIslenen, okuldaIslenen.yer);
            if (!await _hasColumn('koc_dosyalar', 'rafta')) await m.addColumn(kocDosyalar, kocDosyalar.rafta);
          }
          if (from < 36) {
            await m.createTable(kitapParcalari);
            await m.createTable(kitapNotlari);
          }
          // v37: ders kaydının saati (tablo yukarıda güncel tanımla kurulmuş olabilir).
          if (from < 37) {
            if (!await _hasColumn('okulda_islenen', 'bas_dk')) await m.addColumn(okuldaIslenen, okuldaIslenen.basDk);
            if (!await _hasColumn('okulda_islenen', 'bit_dk')) await m.addColumn(okuldaIslenen, okuldaIslenen.bitDk);
          }
          // v38: soru ekleri (yeni tablo).
          if (from < 38) await m.createTable(questionExtras);
          // Tablolar yeniden kurulmuş ya da sütun eklenmiş olabilir: tetikleyiciler baştan.
          await LedgerService(this).installTriggers(rebuild: true);
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await LedgerService(this).ensureReady(defaultSource: ledgerSource);
        },
      );

  /// Eski sürüm sohbet rolünü ve "kim söyledi" kaynağını kişinin adıyla yazıyordu. Bilinen öteki
  /// değerler dışındaki her şey o eski etikettir; ad koda yazılmadan yenisiyle değiştirilir.
  /// Defterdeki eski/yeni satırlar da değişir ki koçun eski değişiklikleri geri alınabilsin.
  /// Bu bir düzenleme değil: tetikleyiciler susturulur, deftere kayıt düşmez.
  Future<void> _etiketleriAdsizYap() async {
    await customStatement('UPDATE _baglam SET bastir = 1 WHERE id = 1');
    for (final (tablo, sutun, yeni, bilinen) in const [
      ('koc_sohbet', 'rol', 'ogrenci', "'koc', 'ikinci_gorus'"),
      ('koc_bilgiler', 'kaynak', 'ogrenci_dedi', "'dosya', 'uygulama', 'cikarim'"),
      ('koc_cizelge', 'kaynak', 'ogrenci_dedi', "'oturum', 'takvim', 'ekran', 'cikarim'"),
    ]) {
      await customStatement("UPDATE $tablo SET $sutun = '$yeni' WHERE $sutun NOT IN ($bilinen)");
      for (final s in const ['eski', 'yeni']) {
        await customStatement("UPDATE degisiklikler SET $s = json_set($s, '\$.$sutun', '$yeni') "
            "WHERE tablo = '$tablo' AND $s IS NOT NULL AND json_extract($s, '\$.$sutun') NOT IN ($bilinen)");
      }
    }
    await customStatement('UPDATE _baglam SET bastir = 0 WHERE id = 1');
  }

  Future<void> _createLedgerTables(Migrator m) async {
    await m.createTable(degisiklikler);
    await m.createTable(baglam);
    await m.createTable(cakismalar);
    await m.createTable(esitlemeDurum);
    await customStatement('CREATE INDEX IF NOT EXISTS ix_degisiklik_satir ON degisiklikler(tablo, satir_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_degisiklik_oturum ON degisiklikler(oturum_id)');
  }

  Future<void> _createInkIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_ink_pdf ON ink_strokes(pdf_document_id, pdf_page)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_ink_note ON ink_strokes(note_id, note_page)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_ink_question ON ink_strokes(question_id, attempt_no)');
  }

  Future<void> _createPdfLayerIndexes() async {
    await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_pdf_layer_doc ON pdf_page_layers(pdf_document_id, page)');
  }

  Future<void> _createHealthIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_saglik_gunluk_gun ON saglik_gunluk(gun)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_saglik_stres_zaman ON saglik_stres(zaman)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_saglik_uyku_bitis ON saglik_uyku_oturum(bitis)');
  }

  Future<void> _createKocBildirimIndexes() =>
      customStatement('CREATE INDEX IF NOT EXISTS ix_koc_bildirim_zaman ON koc_bildirimler(zaman)');

  Future<bool> _hasColumn(String table, String column) async =>
      (await customSelect('PRAGMA table_info($table)').get()).any((r) => r.read<String>('name') == column);

  Future<void> _createV27Indexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_sohbet_kanal ON koc_sohbet(kanal, created_at)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_yapilacak_durum ON yapilacaklar(durum, son_tarih)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_ekran_suresi_bas ON ekran_suresi(baslangic)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_cizelge_bas ON koc_cizelge(baslangic)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_okulda_islenen_tarih ON okulda_islenen(tarih)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_takip_durum ON koc_takipler(durum, sorulacak)');
  }

  Future<void> _createV33Indexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_oturum_plani_gun ON oturum_planlari(gun)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_gunluk_gun ON koc_gunluk(gun)');
  }

  Future<void> _createSolvedIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_solved_pdf ON solved_questions(pdf_document_id, pdf_page, number)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_solved_zaman ON solved_questions(solved_at)');
  }

  Future<void> _createKocIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_sohbet_zaman ON koc_sohbet(created_at)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_gizli_tablo ON koc_gizli(tablo)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_koc_okuma_zaman ON koc_okuma_gunlugu(zaman)');
  }

  Future<void> _createBoardIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_klasor_ust ON ink_folders(parent_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_klasor ON ink_notebooks(folder_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_sayfa_konu ON ink_note_pages(konu_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_sayfa_baglanti ON ink_page_links(notebook_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_sayfa_ogeleri ON ink_page_items(page_id)');
  }

  Future<void> _createPageTextIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_page_text_page ON ink_page_text(page_id)');
  }

  Future<void> _createNotebookIndexes() async {
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_sayfa ON ink_note_pages(notebook_id, sort_order)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_etiket ON ink_notebook_tags(tag_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_kisi ON ink_notebook_people(person_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_sayfa_etiket ON ink_page_tags(tag_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_defter_sayfa_kisi ON ink_page_people(person_id)');
  }

  Future<void> _createV2Indexes() async {
    await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_cards_session_item ON question_cards(session_item_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_cards_mock_exam ON question_cards(mock_exam_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_cards_session ON question_cards(session_id)');
    await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_mock_sections_exam ON mock_exam_sections(exam_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS ix_cards_content_node ON question_cards(content_node_id)');
  }
}
