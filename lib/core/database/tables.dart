// Tablolar yalnızca ilkel tipler kullanır; enum'lar `.name` olarak metin
// saklanır ve eşleme her özelliğin data katmanında yapılır. Böylece core,
// hiçbir özelliğin domain'ine bağımlı olmaz.
import 'package:drift/drift.dart';

import 'converters.dart';

// ───────────────────────── Kaynaklar ─────────────────────────

@DataClassName('BookRow')
class Books extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  TextColumn get publisher => text().nullable()();
  TextColumn get examType => text()(); // TYT | AYT | YDT
  TextColumn get subject => text()();
  IntColumn get pageCount => integer()();
  RealColumn get avgQuestionsPerPage => real()();
  TextColumn get templateAuthor => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Kitap içindekiler ağacı (Ünite → Konu → Alt konu), adjacency list.
@DataClassName('ContentNodeRow')
@TableIndex(name: 'ix_content_nodes_book_parent', columns: {#bookId, #parentId})
class ContentNodes extends Table {
  TextColumn get id => text()();
  TextColumn get bookId => text().references(Books, #id, onDelete: KeyAction.cascade)();
  TextColumn get parentId => text().nullable()();
  TextColumn get level => text()(); // unit | topic | subtopic
  TextColumn get title => text()();
  IntColumn get pageStart => integer().nullable()();
  IntColumn get pageEnd => integer().nullable()();
  IntColumn get sortOrder => integer()();
  TextColumn get mebNodeId =>
      text().nullable().references(CurriculumNodes, #id, onDelete: KeyAction.setNull)();
  RealColumn get mebMatchScore => real().nullable()();

  /// Şablonda verilmişse testteki kesin soru sayısı (v3). Optik form bununla açılır.
  IntColumn get questionCount => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// MEB Standart Kazanım Ağacı (asset'ten tohumlanır, upsert ile güncellenir).
@DataClassName('CurriculumNodeRow')
@TableIndex(name: 'ix_curriculum_subject', columns: {#examType, #subject})
class CurriculumNodes extends Table {
  TextColumn get id => text()(); // kalıcı anahtar: "tyt.mat.problemler.yas"
  TextColumn get parentId => text().nullable()();
  TextColumn get examType => text()();
  TextColumn get subject => text()();
  TextColumn get title => text()();
  TextColumn get aliases => text().map(const StringListConverter())();
  IntColumn get depth => integer()();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── Planlama ─────────────────────────

/// Tarih aralıklı görev havuzu (günlük program dayatmaz).
@DataClassName('StudyPlanRow')
class StudyPlans extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  DateTimeColumn get startsOn => dateTime()();
  DateTimeColumn get endsOn => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  /// "Tamamladım" işareti (v3). Null = sürüyor.
  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (ends_on >= starts_on)'];
}

@DataClassName('PlanTaskRow')
@TableIndex(name: 'ix_plan_tasks_plan', columns: {#planId})
class PlanTasks extends Table {
  TextColumn get id => text()();
  TextColumn get planId => text().references(StudyPlans, #id, onDelete: KeyAction.cascade)();
  TextColumn get bookId => text().nullable().references(Books, #id, onDelete: KeyAction.cascade)();
  TextColumn get contentNodeId =>
      text().nullable().references(ContentNodes, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text()();
  IntColumn get targetQuestions => integer().nullable()();
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── Çalışma oturumları ─────────────────────────

/// Süre `startedAt` damgasından hesaplanır; sayaç asla "tick" saklamaz.
/// Bu yüzden uygulama öldürülse, telefon yeniden başlasa bile süre kaybolmaz.
@DataClassName('StudySessionRow')
class StudySessions extends Table {
  TextColumn get id => text()();
  TextColumn get status => text()(); // running | awaitingResults | completed
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get planId =>
      text().nullable().references(StudyPlans, #id, onDelete: KeyAction.setNull)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SessionItemRow')
@TableIndex(name: 'ix_session_items_session', columns: {#sessionId})
class SessionItems extends Table {
  TextColumn get id => text()();
  TextColumn get sessionId =>
      text().references(StudySessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get bookId => text().nullable().references(Books, #id, onDelete: KeyAction.setNull)();
  TextColumn get contentNodeId =>
      text().nullable().references(ContentNodes, #id, onDelete: KeyAction.setNull)();
  TextColumn get mebNodeId => text().nullable()(); // analiz için anlık görüntü
  TextColumn get label => text()(); // anlık görüntü: kitap silinse de geçmiş okunur kalır
  TextColumn get pages => text().map(const IntListConverter())();
  IntColumn get estimatedQuestions => integer().nullable()();
  IntColumn get correct => integer().nullable()();
  IntColumn get wrong => integer().nullable()();
  IntColumn get blank => integer().nullable()();
  IntColumn get sortOrder => integer()();

  /// "TYT Matematik". Kitapsız oturumlarda dersin tek kaynağı (v2).
  TextColumn get subject => text().nullable()();

  /// questions | lecture | video | review | other. Kitaplı bloklarda null = soru çözümü (v2).
  TextColumn get activity => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── Hata / Boş / GK defteri ─────────────────────────

@DataClassName('QuestionCardRow')
@TableIndex(name: 'ix_cards_subject_meb', columns: {#subject, #mebNodeId})
@TableIndex(name: 'ix_cards_created', columns: {#createdAt})
@TableIndex(name: 'ix_cards_starred', columns: {#isStarred})
class QuestionCards extends Table {
  TextColumn get id => text()();
  TextColumn get status => text()(); // wrong | blank | correct
  TextColumn get origin => text()(); // book | independent | mockExam

  /// Medya köküne göre GÖRELİ yol. v2'den itibaren isteğe bağlı: fotoğrafsız
  /// "hızlı" kartlar Eksikler listesinde tamamlanmayı bekler.
  TextColumn get questionImage => text().nullable()();
  TextColumn get solutionImage => text().nullable()();
  TextColumn get solutionText => text().nullable()();
  TextColumn get sourceName => text()();
  TextColumn get bookId => text().nullable().references(Books, #id, onDelete: KeyAction.setNull)();
  TextColumn get contentNodeId =>
      text().nullable().references(ContentNodes, #id, onDelete: KeyAction.setNull)();
  TextColumn get sessionId =>
      text().nullable().references(StudySessions, #id, onDelete: KeyAction.setNull)();
  TextColumn get mebNodeId =>
      text().nullable().references(CurriculumNodes, #id, onDelete: KeyAction.setNull)();
  TextColumn get subject => text()(); // "TYT Matematik" (hızlı filtre için denormalize)
  IntColumn get testTotalQuestions => integer().nullable()();
  TextColumn get reason => text().nullable()();

  /// "Diğer" nedeni seçildiğinde kullanıcının kendi açıklaması (v4).
  TextColumn get reasonNote => text().nullable()();

  /// Serbest konu/kazanım adı (v5): karneden gelen "ÖZDEŞLİKLER" gibi. MEB
  /// listesinde karşılığı olmasa da analizde konu olarak sayılır.
  TextColumn get topicText => text().nullable()();

  /// Şıklar (v8): sorunun doğru cevabı ve öğrencinin işaretlediği ("A"–"E").
  TextColumn get correctAnswer => text().nullable()();
  TextColumn get givenAnswer => text().nullable()();
  RealColumn get avgSecondsPerQuestion => real().nullable()();
  IntColumn get difficulty => integer()();
  BoolColumn get isStarred => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();
  TextColumn get searchText => text()(); // normalizeTr ile katlanmış arama metni
  DateTimeColumn get createdAt => dateTime()();

  // ── v2: "testin 7. sorusu" ile hızlı kayıt ──
  IntColumn get questionNo => integer().nullable()();

  /// Anlık görüntü: "Problemler › Yaş Problemleri – Kavrama" (kitap silinse de okunur kalır).
  TextColumn get testLabel => text().nullable()();
  TextColumn get sessionItemId =>
      text().nullable().references(SessionItems, #id, onDelete: KeyAction.setNull)();
  TextColumn get mockExamId =>
      text().nullable().references(MockExams, #id, onDelete: KeyAction.setNull)();

  // ── v17: soru = PDF koordinatı (tablet). Hepsi boşsa kart PDF'siz. ──
  /// `pdf_documents.id` (= sha256). Bağ yalnızca bilgidir: PDF bu cihazda
  /// olmayabilir, satır silinse de kart önizlemesiyle yaşar (yabancı anahtar yok).
  TextColumn get pdfDocumentId => text().nullable()();

  /// Sayfa, 0'dan (`ink_strokes.pdfPage` ile aynı).
  IntColumn get pdfPage => integer().nullable()();

  /// Kutu: sayfa birimi (1/72 inç), döndürülmüş sayfa, sol-üst başlangıç, y aşağı.
  RealColumn get pdfBoxLeft => real().nullable()();
  RealColumn get pdfBoxTop => real().nullable()();
  RealColumn get pdfBoxRight => real().nullable()();
  RealColumn get pdfBoxBottom => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  // v1'deki "doğru çözüm zorunlu" kuralı kaldırıldı: çözüm artık isteğe bağlı,
  // eksik kartlar Eksikler listesinde bekler.
  @override
  List<String> get customConstraints => ['CHECK (difficulty BETWEEN 1 AND 10)'];
}

/// SM-2 aralıklı tekrar durumu (kartla 1:1, ayrı tablo: zamanlayıcı değişirse
/// soru verisine dokunmadan yeni algoritmaya geçilebilir).
@DataClassName('ReviewStateRow')
@TableIndex(name: 'ix_review_due', columns: {#dueAt})
class ReviewStates extends Table {
  TextColumn get cardId => text().references(QuestionCards, #id, onDelete: KeyAction.cascade)();
  RealColumn get easeFactor => real()();
  IntColumn get intervalDays => integer()();
  IntColumn get repetitions => integer()();
  DateTimeColumn get dueAt => dateTime()();
  DateTimeColumn get lastReviewedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {cardId};
}

// ───────────────────────── Ders notları (v7) ─────────────────────────

/// Defterdeki serbest notlar: her not bir derse ("TYT Matematik") bağlıdır;
/// yazıldığı tarih ve saat kendiliğinden kaydedilir.
@DataClassName('StudyNoteRow')
class StudyNotes extends Table {
  TextColumn get id => text()();
  TextColumn get subject => text()();
  TextColumn get title => text().nullable()();
  TextColumn get body => text()();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Notun sayfa fotoğrafları (v9): el yazısı defter sayfaları, sırayla.
/// Asıl görüntü her zaman saklanır; ileride okunan metin bunun üstüne eklenir.
@DataClassName('NotePhotoRow')
class NotePhotos extends Table {
  TextColumn get id => text()();
  TextColumn get noteId => text().references(StudyNotes, #id, onDelete: KeyAction.cascade)();
  TextColumn get path => text()(); // medya köküne göre göreli
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Fotoğraftaki metin (v10): ML Kit ile telefonda okunur. Her kayıt bir
/// fotoğrafa (soru, çözüm ya da not sayfası) bağlıdır; fotoğraf değişirse
/// yeniden okunur. Soru kökü ve şıklar ayrıştırılmış olarak da saklanır.
@DataClassName('OcrRow')
class OcrResults extends Table {
  /// "question:<kart>", "solution:<kart>" ya da "note:<not>:<sıra>".
  TextColumn get id => text()();
  TextColumn get ownerType => text()(); // question | solution | note
  TextColumn get ownerId => text()();
  TextColumn get imagePath => text()(); // okunan fotoğraf (değişirse yeniden okunur)
  TextColumn get status => text()(); // done | failed
  TextColumn get fullText => text().withDefault(const Constant(''))();
  TextColumn get stem => text().nullable()(); // soru kökü
  TextColumn get optionsJson => text().nullable()(); // {"A": "...", ...}
  IntColumn get detectedNumber => integer().nullable()();
  TextColumn get linesJson => text().nullable()(); // satırlar ve konumları
  TextColumn get engine => text().withDefault(const Constant('mlkit-latin'))();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get error => text().nullable()();
  TextColumn get structureJson => text().nullable()(); // v11: sayfa yapısı ve şekiller
  DateTimeColumn get processedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── Kitap ilerlemesi (v4) ─────────────────────────

/// Bir testin (ya da kitap ağacındaki bir yaprak başlığın) çözüldü kaydı.
/// Satır yoksa çözülmedi. Sayılar optikten gelir; elle işaretlemede boş kalır.
@DataClassName('TestResultRow')
class TestResults extends Table {
  TextColumn get contentNodeId => text().references(ContentNodes, #id, onDelete: KeyAction.cascade)();
  TextColumn get bookId => text().references(Books, #id, onDelete: KeyAction.cascade)();
  IntColumn get correct => integer().nullable()();
  IntColumn get wrong => integer().nullable()();
  IntColumn get blank => integer().nullable()();
  IntColumn get total => integer().nullable()();
  DateTimeColumn get solvedAt => dateTime()();
  TextColumn get sessionId => text().nullable()();

  @override
  Set<Column> get primaryKey => {contentNodeId};
}

// ───────────────────────── Deneme sınavları (v2) ─────────────────────────

@DataClassName('MockExamRow')
class MockExams extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get kind => text()(); // tyt | ayt | ydt | branch
  DateTimeColumn get takenOn => dateTime()();
  IntColumn get durationMinutes => integer().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Denemenin ders bölümleri: "TYT Matematik, 40 soru, 28 D, 6 Y, 6 B".
@DataClassName('MockExamSectionRow')
class MockExamSections extends Table {
  TextColumn get id => text()();
  TextColumn get examId => text().references(MockExams, #id, onDelete: KeyAction.cascade)();
  TextColumn get subject => text()(); // "TYT Matematik"
  IntColumn get questionCount => integer()();
  IntColumn get correct => integer()();
  IntColumn get wrong => integer()();
  IntColumn get blank => integer()();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (correct >= 0 AND wrong >= 0 AND blank >= 0)',
        'CHECK (correct + wrong + blank <= question_count)',
      ];
}

/// Küçük anahtar-değer deposu (tohum veri sürümü, ayarlar…).
@DataClassName('AppMetaRow')
class AppMeta extends Table {
  TextColumn get metaKey => text()();
  TextColumn get metaValue => text()();

  @override
  Set<Column> get primaryKey => {metaKey};
}

// ───────────── Anlık notlar, ortak etiketler, kişiler (v12) ─────────────

/// Anlık not (v12): bir kelimeden bir sayfaya. Ders notundan (StudyNotes)
/// ayrıdır. `kind`: anlik | uyku_yattim | uyku_kalktim.
@DataClassName('AnlikNoteRow')
class AnlikNotes extends Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get body => text()();
  TextColumn get kind => text().withDefault(const Constant('anlik'))();
  IntColumn get mood => integer().nullable()(); // 1–5
  TextColumn get searchText => text().withDefault(const Constant(''))(); // normalizeTr
  TextColumn get subject => text().nullable()();
  TextColumn get mebNodeId => text().nullable()();
  TextColumn get topicText => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Not: bu Drift sürümü `references(...)` kuralını SQL'e yazmıyor; v12 tablolarında
/// yabancı anahtar `customConstraint` ile açıkça verilir (CASCADE çalışsın).
/// Ortak etiket (v12): notlarda ve soru kartlarında. `name` normalizeTr ile
/// benzersiz anahtardır, `label` görünen addır. `parentId`: üst etiket.
/// `source`: ben | claude | otomatik.
@DataClassName('TagRow')
class Tags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  TextColumn get label => text()();
  TextColumn get parentId => text().nullable().customConstraint('REFERENCES tags(id) ON DELETE SET NULL')();
  TextColumn get source => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AnlikNoteTagRow')
class AnlikNoteTags extends Table {
  /// "<noteId>:<tagId>": tek sütunlu anahtar (birleştirme ve defter için).
  TextColumn get id => text()();
  TextColumn get noteId => text().customConstraint('NOT NULL REFERENCES anlik_notes(id) ON DELETE CASCADE')();
  TextColumn get tagId => text().customConstraint('NOT NULL REFERENCES tags(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {noteId, tagId},
      ];
}

@DataClassName('QuestionCardTagRow')
class QuestionCardTags extends Table {
  /// "<cardId>:<tagId>": tek sütunlu anahtar (birleştirme ve defter için).
  TextColumn get id => text()();
  TextColumn get cardId => text().customConstraint('NOT NULL REFERENCES question_cards(id) ON DELETE CASCADE')();
  TextColumn get tagId => text().customConstraint('NOT NULL REFERENCES tags(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {cardId, tagId},
      ];
}

/// Sorunun ekleri (v38): ikinci, üçüncü soru ya da çözüm fotoğrafı, çözüm yazısı ve not.
/// `kind`: soru | cozum | not | test. `test` satırı (kimliği "<kart>:test") sorunun hangi teste ait
/// olduğunu adlandırır: ayrı kaynaklardan eklenen sorular aynı adla bir arada durur.
@DataClassName('QuestionExtraRow')
class QuestionExtras extends Table {
  TextColumn get id => text()();
  TextColumn get cardId => text().customConstraint('NOT NULL REFERENCES question_cards(id) ON DELETE CASCADE')();
  TextColumn get kind => text()();
  TextColumn get path => text().nullable()(); // medya köküne göre göreli
  TextColumn get body => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Kişiler (v12). `aliases`: aynı kişinin diğer adları (JSON listesi).
@DataClassName('PersonRow')
class People extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get aliases => text().withDefault(const Constant('[]')).map(const StringListConverter())();
  TextColumn get about => text().withDefault(const Constant(''))(); // "sınıf arkadaşı"
  TextColumn get source => text().withDefault(const Constant('ben'))(); // ben | claude
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AnlikNotePersonRow')
class AnlikNotePeople extends Table {
  /// "<noteId>:<personId>": tek sütunlu anahtar (birleştirme ve defter için).
  TextColumn get id => text()();
  TextColumn get noteId => text().customConstraint('NOT NULL REFERENCES anlik_notes(id) ON DELETE CASCADE')();
  TextColumn get personId => text().customConstraint('NOT NULL REFERENCES people(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {noteId, personId},
      ];
}

/// Nottan nota ya da soru kartına bağ (v12). Biri dolu, öbürü boş.
@DataClassName('AnlikLinkRow')
class AnlikLinks extends Table {
  TextColumn get id => text()();
  TextColumn get fromNoteId => text().customConstraint('NOT NULL REFERENCES anlik_notes(id) ON DELETE CASCADE')();
  TextColumn get toNoteId => text().nullable().customConstraint('REFERENCES anlik_notes(id) ON DELETE CASCADE')();
  TextColumn get toCardId => text().nullable().customConstraint('REFERENCES question_cards(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────── Değişiklik defteri ve senkron (v13) ─────────────

/// Her kullanıcı verisi değişikliği, SQLite tetikleyicileriyle buraya yazılır.
/// Telefon ve bilgisayar birbirinin satırlarını alır; Claude'un değişiklikleri
/// geri alınabilir. `eski` ve `yeni`: satırın tamamı (JSON); biri boş olabilir.
@DataClassName('DegisiklikRow')
class Degisiklikler extends Table {
  /// Yerel sıra: bu cihazdaki ekleniş sırası (karşıya "gördüğüm son sıra" için).
  IntColumn get yerelSira => integer().autoIncrement()();
  TextColumn get id => text().unique()(); // uuid benzeri; iki cihazda aynıdır
  TextColumn get cihazId => text()(); // değişikliği yapan cihaz
  /// telefon | pc | claude | senkron | geri_al
  TextColumn get kaynak => text()();
  TextColumn get oturumId => text().nullable()();
  TextColumn get tablo => text()();
  TextColumn get satirId => text()();
  TextColumn get islem => text()(); // ekle | degistir | sil
  TextColumn get eski => text().nullable()();
  TextColumn get yeni => text().nullable()();
  /// Hibrit mantıksal saat (bkz. core/ledger/hlc.dart).
  TextColumn get saat => text()();

  /// Karşı cihazdan geldi: geri gönderilmez.
  BoolColumn get uzak => boolean().withDefault(const Constant(false))();

  /// Bu değişikliği geri alan değişikliğin kimliği (geri alma kaydında dolu:
  /// "şu değişiklik geri alındı" bilgisi).
  TextColumn get geriAlinan => text().nullable()();

}

/// Tek satırlık bağlam: tetikleyiciler yazanın kim olduğunu ve saati buradan
/// alır. Dışarıdan yazan araçlar (kocum aracı) işlemden önce burayı doldurur.
@DataClassName('BaglamRow')
class Baglam extends Table {
  @override
  String get tableName => '_baglam';

  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get cihazId => text()();
  TextColumn get kaynak => text().withDefault(const Constant('telefon'))();
  TextColumn get varsayilan => text().withDefault(const Constant('telefon'))();
  TextColumn get oturumId => text().nullable()();

  /// 1: tetikleyiciler yazmaz (senkron uygulaması, yedek birleştirme).
  IntColumn get bastir => integer().withDefault(const Constant(0))();
  IntColumn get hlcMs => integer().withDefault(const Constant(0))();
  IntColumn get hlcN => integer().withDefault(const Constant(0))();

  /// Yalnızca testler: gerçek saat yerine bu değer (ms) kullanılır.
  IntColumn get saatMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// İki tarafta da değişen satırın kaybeden sürümü. Silinmez; iki uygulamada
/// da görünür ve istenirse geri alınır.
@DataClassName('CakismaRow')
class Cakismalar extends Table {
  TextColumn get id => text()();
  TextColumn get tablo => text()();
  TextColumn get satirId => text()();
  TextColumn get kazanan => text().nullable()(); // JSON (null: satır silinmişti)
  TextColumn get kaybeden => text().nullable()();

  /// yerel | uzak: kazanan taraf. geri_al: geri alma satırın değişmiş olması yüzünden yapılamadı.
  TextColumn get taraf => text()();
  TextColumn get saat => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get cozuldu => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Senkron imleçleri (anahtar → değer). Bilgisayara ve yedeğe gitmez.
@DataClassName('EsitlemeDurumRow')
class EsitlemeDurum extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Silme önerisi (v14): Claude bir satırı silmez, yalnızca işaretler; kullanıcı
/// iki uygulamadan birinde onaylar ya da reddeder. Senkronlanır.
@DataClassName('SilmeOnerisiRow')
class SilmeOnerileri extends Table {
  TextColumn get id => text()();
  TextColumn get tablo => text()();
  TextColumn get satirId => text()();
  TextColumn get neden => text().withDefault(const Constant(''))();
  TextColumn get oneren => text().withDefault(const Constant('claude'))();
  TextColumn get oturumId => text().nullable()();

  /// bekliyor | onaylandi | reddedildi
  TextColumn get durum => text().withDefault(const Constant('bekliyor'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────── Çizgi verisi (v15) ─────────────

/// Kalemle çizilmiş tek çizgi (T2). Sahibi ya bir PDF sayfası (`pdfDocumentId` +
/// `pdfPage`) ya da bir not sayfasıdır (`noteId` + `notePage`); koordinatlar
/// sayfa/not koordinatındadır. Belge (`pdf_documents`) ve defter sayfası
/// (`ink_note_pages`) bağları düz metin sütunlarıdır (yabancı anahtar yok).
/// Not çizgilerinde `noteId` = `ink_note_pages.id` (SAYFA kimliği, defter değil),
/// `notePage` = `ink_note_pages.pageNo` (sayfanın değişmeyen numarası).
/// `points`: `stroke_codec.dart` ikilisi (delta + zigzag + varint).
/// Silme yumuşaktır (`deleted`): defterle senkronda satır kalır.
@DataClassName('InkStrokeRow')
class InkStrokes extends Table {
  TextColumn get id => text()();
  TextColumn get pdfDocumentId => text().nullable()();
  IntColumn get pdfPage => integer().nullable()();
  TextColumn get noteId => text().nullable()();
  IntColumn get notePage => integer().nullable()();
  IntColumn get layer => integer().withDefault(const Constant(0))();

  /// Çözüm denemesi (1, 2, …); not çizgilerinde 0.
  IntColumn get attemptNo => integer().withDefault(const Constant(0))();

  /// Çözüm çizgisinin ait olduğu soru kartı (T5); not ve sayfa çizgilerinde null.
  TextColumn get questionId => text().nullable()();
  TextColumn get tool => text().withDefault(const Constant('pen'))();
  IntColumn get color => integer().withDefault(const Constant(0xFF000000))(); // ARGB
  RealColumn get width => real().withDefault(const Constant(1.0))();
  IntColumn get startedAtMs => integer()(); // epoch ms
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  BlobColumn get points => blob()();
  IntColumn get pointCount => integer().withDefault(const Constant(0))();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// PDF belgeleri (T3). Yalnızca SATIR defterle senkron olur. PDF dosyası
/// (`<veri klasörü>/pdfs/<sha256>.pdf`) defterle gitmez: her cihaz kendisi ekler
/// ya da kullanıcı isterse telefon/tablet → bilgisayar yönünde ayrıca aktarılır
/// (`SyncPaths.pdf`, isteğe bağlı; bkz. docs/KABLOSUZ_AKTARIM.md).
/// `id` = `sha256` (CHECK ile zorlanır): iki cihazda aynı PDF aynı satır olur.
/// İki cihaz aynı PDF'i senkrondan ÖNCE ayrı içe aktarırsa iki "ekle" gelir ve
/// defter satırı HLC'si yeni olan sürümle tümden yazar; kaybeden sürüm
/// (kitap bağı, ofset) Çakışmalar'da kalır (geri alınabilir). Alan alan
/// birleştirme yoktur. `ink_strokes.pdfDocumentId` bu kimliği taşır.
/// `bookPageOf = pdfIndex + 1 + pageOffset` (pdfIndex 0 tabanlı). Silme yumuşaktır.
@DataClassName('PdfDocumentRow')
class PdfDocuments extends Table {
  TextColumn get id => text()();
  TextColumn get sha256 => text()();
  TextColumn get title => text().withLength(min: 1, max: 300)();
  IntColumn get pageCount => integer()();
  TextColumn get fileName => text()();
  TextColumn get bookId => text().nullable()();
  IntColumn get pageOffset => integer().withDefault(const Constant(0))();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  /// `sha256` ayrı benzersiz değil: defterin `ON CONFLICT(id)` yazımıyla
  /// uyuşmazdı. id = sha256 kuralı burada; bozuk gelen satır uygulanmaz,
  /// defter onu Çakışmalar'a (kaybeden) düşürür, eşitleme takılmaz.
  @override
  List<String> get customConstraints => ['CHECK (id = sha256)'];
}

// ───────────── PDF sayfa katmanları (v20) ─────────────

/// PDF katmanı (şeffaf çizim katmanı; PDF dosyası değişmez). `kind`: full (tüm sayfalar, page=-1) |
/// question (tek sayfa + kutu, PDF sayfa birimi, sol-üst, y aşağı). Eski watermark/cover satırları yok sayılır.
/// `z`: katman sırası (numara = sıra, 1'den). `params`: JSON (opacity, color, width, buttonX/Y, note, noteOpen).
/// Çizgiler `ink_strokes.layer` = katman numarası.
/// `z`: küçük olan altta. Silme yumuşaktır (`deleted`). Belge için yabancı anahtar
/// yok: PDF satırı başka cihazdan sonra gelebilir.
@DataClassName('PdfPageLayerRow')
class PdfPageLayers extends Table {
  TextColumn get id => text()();
  TextColumn get pdfDocumentId => text()();
  IntColumn get page => integer()();
  TextColumn get kind => text()();
  RealColumn get boxLeft => real().nullable()();
  RealColumn get boxTop => real().nullable()();
  RealColumn get boxRight => real().nullable()();
  RealColumn get boxBottom => real().nullable()();
  TextColumn get params => text().withDefault(const Constant('{}'))();
  IntColumn get z => integer().withDefault(const Constant(0))();
  TextColumn get name => text().withDefault(const Constant(''))();
  BoolColumn get visible => boolean().withDefault(const Constant(true))();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────── Kalemli defter (v19) ─────────────

/// Kalemli defter (T6). Anlık notlardan (`anlik_notes`) ve ders notlarından
/// (`study_notes`) ayrıdır. Silme yumuşaktır (`deleted`); sayfaları ve çizgileri
/// silinmez, defter geri gelince hepsi geri gelir.
@DataClassName('InkNotebookRow')
class InkNotebooks extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  IntColumn get coverColor => integer().withDefault(const Constant(0xFF3F51B5))(); // ARGB

  /// Defterin klasörü (v23, `ink_folders.id`); null = kökte. Yabancı anahtar yok:
  /// sıra bozuk eşitlenirse takılmasın; klasör yoksa defter kökte gösterilir.
  TextColumn get folderId => text().nullable()();

  /// Yeni sayfaların şablonu: plain | ruled | grid.
  TextColumn get defaultTemplate => text().withDefault(const Constant('ruled'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Defter sayfası (T6). Sayfanın çizgileri `ink_strokes` satırlarıdır:
/// `ink_strokes.noteId = ink_note_pages.id` (defterin değil SAYFANIN kimliği) ve
/// `ink_strokes.notePage = ink_note_pages.pageNo`.
/// `pageNo`: sayfanın değişmeyen numarası (oluşturulurken verilir, defterde
/// silinmiş olanlar dahil hiç yeniden kullanılmaz). Sayfa sırası `sortOrder`'dır:
/// sayfa araya eklenince ya da taşınınca çizgi satırları yeniden yazılmaz
/// (BLOB'lu satırlar defterde şişerdi). `width`/`height`: not koordinatı
/// (varsayılan A4 oranı 1404x1984). İki cihaz aynı anda sayfa eklerse `pageNo`
/// ve `sortOrder` çakışabilir; zararsızdır (çizgiler `id` ile bulunur, sıra
/// eşitliğinde `createdAt`, sonra `id` bakılır). `notebookId` bağı için yabancı
/// anahtar yok: sıra bozuk eşitlenirse sayfa takılmasın.
@DataClassName('InkNotePageRow')
class InkNotePages extends Table {
  TextColumn get id => text()();
  TextColumn get notebookId => text()();
  IntColumn get pageNo => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// plain | ruled | grid
  TextColumn get template => text().withDefault(const Constant('ruled'))();
  RealColumn get width => real().withDefault(const Constant(1404.0))();
  RealColumn get height => real().withDefault(const Constant(1984.0))();
  IntColumn get background => integer().withDefault(const Constant(0xFFFFFFFF))(); // ARGB

  /// Sayfa başlığı (v23); null = başlıksız.
  TextColumn get title => text().nullable()();

  /// Bağlı MEB konusu (v23, `curriculum_nodes.id`); null = bağsız. Yabancı anahtar
  /// yok: konu ağacı her cihazda ayrı tohumlanır, deftere girmez.
  TextColumn get konuId => text().nullable()();

  /// Bu sayfa başka sayfanın içinden açılan alt sayfaysa ebeveyn sayfa (v23).
  TextColumn get parentPageId => text().nullable()();

  /// Pano konumu ve kart boyutu (v23, pano birimi); null = yerleşim henüz yok / varsayılan boyut.
  RealColumn get boardX => real().nullable()();
  RealColumn get boardY => real().nullable()();
  RealColumn get boardW => real().nullable()();
  RealColumn get boardH => real().nullable()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Defter klasörü (v23): klasörler iç içe olur, defterler klasöre girer.
/// `parentId` null = kök. Yabancı anahtar yok; döngüyü depo engeller, eşitlemede
/// döngü çıkarsa okuyan taraf (`folderPath`) döngüyü keser. Silme yumuşaktır.
@DataClassName('InkFolderRow')
class InkFolders extends Table {
  TextColumn get id => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get name => text().withDefault(const Constant(''))();
  IntColumn get color => integer().withDefault(const Constant(0xFF607D8B))(); // ARGB
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sayfalar arası bağlantı (v23; Pano çizgisi). `kind`: `link` (elle), `child`
/// (alt sayfa), `konu` (konu ağacında üst konu -> alt konu). `fromX/fromY`: kaynak
/// sayfada düğümün/çapanın konumu (not birimi); null = sayfanın kendisi.
@DataClassName('InkPageLinkRow')
class InkPageLinks extends Table {
  TextColumn get id => text()();
  TextColumn get notebookId => text()();
  TextColumn get fromPageId => text()();
  TextColumn get toPageId => text()();
  RealColumn get fromX => real().nullable()();
  RealColumn get fromY => real().nullable()();
  TextColumn get label => text().withDefault(const Constant(''))();
  TextColumn get kind => text().withDefault(const Constant('link'))();
  IntColumn get color => integer().withDefault(const Constant(0xFF607D8B))(); // ARGB
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sayfa öğesi (v23): çizgilerin altında/üstünde duran metin kutusu ya da görsel.
/// `kind`: `text` | `image`. Konum/boyut not biriminde, `rotation` radyan, `z` sıra.
/// `payload` (JSON): text {text,fontSize,color,bold,italic,align}; image {pxW,pxH,alpha}.
/// `mediaPath`: görselin `notes/yyyy/mm/ad.uzantı` yolu AYRI sütundadır (JSON içinde
/// kaçışlı kalırsa kablosuz aktarım fotoğrafı fark edemez). Görsel dosyası öğe silinince
/// SİLİNMEZ; birden çok öğe (çoğaltılan sayfa) aynı dosyayı paylaşır.
@DataClassName('InkPageItemRow')
class InkPageItems extends Table {
  TextColumn get id => text()();
  TextColumn get pageId => text()();
  TextColumn get kind => text()();
  RealColumn get x => real().withDefault(const Constant(0.0))();
  RealColumn get y => real().withDefault(const Constant(0.0))();
  RealColumn get w => real().withDefault(const Constant(200.0))();
  RealColumn get h => real().withDefault(const Constant(80.0))();
  RealColumn get rotation => real().withDefault(const Constant(0.0))();
  IntColumn get z => integer().withDefault(const Constant(0))();
  TextColumn get payload => text().withDefault(const Constant('{}'))();
  TextColumn get mediaPath => text().nullable()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Defter ve sayfa için Anlık etiket/kişi bağları (v19). `anlik_note_tags`
/// deseni: tek sütunlu `sahip:etiket` anahtarı. Yabancı anahtar yalnızca
/// etiket/kişiye (silinince bağ da gider); sahip yumuşak silindiği için bağ kalır.
@DataClassName('InkNotebookTagRow')
class InkNotebookTags extends Table {
  TextColumn get id => text()();
  TextColumn get notebookId => text()();
  TextColumn get tagId => text().customConstraint('NOT NULL REFERENCES tags(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {notebookId, tagId},
      ];
}

@DataClassName('InkNotebookPersonRow')
class InkNotebookPeople extends Table {
  TextColumn get id => text()();
  TextColumn get notebookId => text()();
  TextColumn get personId => text().customConstraint('NOT NULL REFERENCES people(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {notebookId, personId},
      ];
}

@DataClassName('InkPageTagRow')
class InkPageTags extends Table {
  TextColumn get id => text()();
  TextColumn get pageId => text()();
  TextColumn get tagId => text().customConstraint('NOT NULL REFERENCES tags(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {pageId, tagId},
      ];
}

@DataClassName('InkPagePersonRow')
class InkPagePeople extends Table {
  TextColumn get id => text()();
  TextColumn get pageId => text()();
  TextColumn get personId => text().customConstraint('NOT NULL REFERENCES people(id) ON DELETE CASCADE')();
  TextColumn get source => text().withDefault(const Constant('ben'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {pageId, personId},
      ];
}

// ───────────── El yazısı metni (v21) ─────────────

/// Defter sayfasının el yazısından çevrilmiş metni (ML Kit). Metin TÜREV veridir:
/// orijinal çizgiler (`ink_strokes`) hiç değişmez/silinmez. Sayfa başına tek satır:
/// `id` = sayfa kimliği (iki cihaz aynı sayfayı çevirirse satır çakışmaz, defter
/// alan alan birleştirir); `pageId` ayrıca saklanır. `strokeSig`: kayıt anında
/// sayfadaki görünür çizgilerin özeti; şimdiki özetten farklıysa metin "güncel
/// değil" gösterilir. Sayfa için yabancı anahtar yok (sıra bozuk eşitlenirse takılmasın).
@DataClassName('InkPageTextRow')
class InkPageText extends Table {
  TextColumn get id => text()();
  TextColumn get pageId => text()();

  /// Düzenlenebilir sayfa metni (kullanıcı düzeltince burası değişir).
  TextColumn get body => text().withDefault(const Constant(''))();

  /// Tanınan satırlar (JSON; konum, çizgi kimlikleri). Bkz. `TranscriptLine`.
  TextColumn get linesJson => text().withDefault(const Constant('[]'))();
  TextColumn get languageCode => text().withDefault(const Constant('tr-TR'))();
  TextColumn get strokeSig => text().withDefault(const Constant(''))();
  DateTimeColumn get recognizedAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── Sağlık verisi (v22) ─────────────────────────
// HASSAS: üç tablo da değişiklik defterine / kablosuz eşitlemeye / bilgisayara
// birleştirmeye GİRMEZ (bkz. health_tables.dart). Yedek ZIP'e (veritabanı) girer.

/// Gün başına özet. (gun, kaynak) tekildir.
@DataClassName('SaglikGunlukRow')
class SaglikGunluk extends Table {
  TextColumn get id => text()();

  /// Yerel gün, YYYY-MM-DD (uyku, uyanılan güne yazılır).
  TextColumn get gun => text()();
  IntColumn get uykuToplamDk => integer().nullable()();
  IntColumn get uykuDerinDk => integer().nullable()();
  IntColumn get uykuHafifDk => integer().nullable()();
  IntColumn get uykuRemDk => integer().nullable()();
  IntColumn get uykuUyanikDk => integer().nullable()();
  IntColumn get uykuBaslangic => integer().nullable()();
  IntColumn get uykuBitis => integer().nullable()();
  IntColumn get dinlenmeNabzi => integer().nullable()();
  RealColumn get ortalamaHrv => real().nullable()();
  IntColumn get adim => integer().nullable()();

  /// 0..100'e çevrilmiş stres ortalaması / en yükseği (null: veri yok).
  RealColumn get stresOrtalama => real().nullable()();
  RealColumn get stresMaks => real().nullable()();

  /// Şema 32: o günün egzersiz dakikası ve kısa dökümü ("koşu 30 dk").
  IntColumn get egzersizDk => integer().nullable()();
  TextColumn get egzersizOzet => text().nullable()();

  /// Şema 35: saatin gösterdiği uyku verimi ya da puanı (1..100).
  IntColumn get uykuVerim => integer().nullable()();

  /// 'health_connect' | 'ekran_goruntusu' | 'manuel' | 'huawei_zip' | 'ogrenci_dedi'
  TextColumn get kaynak => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {gun, kaynak},
      ];
}

/// Tek tek stres ölçümü. (kaynak, zaman) tekildir.
@DataClassName('SaglikStresRow')
class SaglikStres extends Table {
  TextColumn get id => text()();
  IntColumn get zaman => integer()();
  RealColumn get seviye => real()();

  /// Ölçeğin en büyük değeri: elle 5 (1..5), Huawei 100 (0..100).
  IntColumn get seviyeMaks => integer().withDefault(const Constant(100))();
  TextColumn get kaynak => text()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {kaynak, zaman},
      ];
}

/// Uyku oturumu ve aşamaları. (kaynak, baslangic) tekildir.
@DataClassName('SaglikUykuOturumRow')
class SaglikUykuOturum extends Table {
  TextColumn get id => text()();
  IntColumn get baslangic => integer()();
  IntColumn get bitis => integer()();
  TextColumn get kaynak => text()();

  /// Aşama listesi (JSON): [{"s": başlangıç ms, "e": bitiş ms, "t": "deep|light|rem|awake|…"}]
  TextColumn get asamaJson => text().withDefault(const Constant('[]'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {kaynak, baslangic},
      ];
}

// ───────────────────────── Koç (v24) ─────────────────────────
// `koc_sohbet`, `koc_hakkimda`, `koc_gizli` SENKRON olur (tek sütun `id`).
// `koc_okuma_gunlugu` ve `koc_kullanim` YEREL: deftere/eşitlemeye/birleştirmeye girmez
// (bkz. koc_tables.dart). Yabancı anahtar yok: sıra bozuk eşitlenirse satır takılmasın.

/// Koç sohbeti. `rol`: ogrenci | koc | ikinci_gorus. `kaynak`: claude | ollama | yerel | bildirim | ben.
@DataClassName('KocSohbetRow')
@TableIndex(name: 'ix_koc_sohbet_zaman', columns: {#createdAt})
class KocSohbet extends Table {
  TextColumn get id => text()();
  TextColumn get rol => text()();
  TextColumn get metin => text()();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  TextColumn get model => text().nullable()();
  TextColumn get bildirimId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// Şema 27: sohbet kanalı. `ana` = ana kanal; diğerleri `koc_kanallar.id`.
  TextColumn get kanal => text().withDefault(const Constant('ana'))();

  /// Şema 27: ekli fotoğraflar, JSON `["koc/....jpg"]` (medya köküne göre göreli yollar).
  TextColumn get ekler => text().withDefault(const Constant('[]'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// "Hakkımda" satırı. `tur`: olgu | oruntu. `kaynak`: ben | koc (öğrenci onayıyla eklenir).
@DataClassName('KocHakkimdaRow')
class KocHakkimda extends Table {
  TextColumn get id => text()();
  TextColumn get metin => text()();
  TextColumn get tur => text().withDefault(const Constant('olgu'))();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  IntColumn get sira => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koçtan gizlenen kayıt. `id` = `<tablo>:<satirId>`.
@DataClassName('KocGizliRow')
@TableIndex(name: 'ix_koc_gizli_tablo', columns: {#tablo})
class KocGizli extends Table {
  TextColumn get id => text()();
  TextColumn get tablo => text()();
  TextColumn get satirId => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Okuma günlüğü (YEREL): koça/araçlara hangi veri türleri ne kadar verildi.
/// `zaman` epoch sn; `turler` ve `adet` JSON.
@DataClassName('KocOkumaGunlugRow')
@TableIndex(name: 'ix_koc_okuma_zaman', columns: {#zaman})
class KocOkumaGunlugu extends Table {
  TextColumn get id => text()();
  IntColumn get zaman => integer()();
  TextColumn get kanal => text()(); // uygulama | cli | mcp
  TextColumn get komut => text()(); // ozet | iliski | ara | sohbet | ikinci_gorus
  TextColumn get turler => text().withDefault(const Constant('[]'))();
  TextColumn get adet => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Günlük token sayacı (YEREL). `id` = 'YYYY-AA-GG'.
@DataClassName('KocKullanimRow')
class KocKullanim extends Table {
  TextColumn get id => text()();
  IntColumn get istek => integer().withDefault(const Constant(0))();
  IntColumn get input => integer().withDefault(const Constant(0))();
  IntColumn get output => integer().withDefault(const Constant(0))();
  IntColumn get cacheRead => integer().withDefault(const Constant(0))();
  IntColumn get cacheCreation => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koç bildirimi (YEREL, şema 25): planlanan/gönderilen mesaj kaydı. `zaman` epoch sn.
/// `durum`: planli | iptal | gonderildi. `acildi`/`cevaplandi` epoch sn (boş = olmadı).
@DataClassName('KocBildirimRow')
@TableIndex(name: 'ix_koc_bildirim_zaman', columns: {#zaman})
class KocBildirimler extends Table {
  TextColumn get id => text()();
  IntColumn get bildirimNo => integer()();
  TextColumn get sablon => text()();
  TextColumn get metin => text()();
  TextColumn get neden => text().withDefault(const Constant(''))();
  IntColumn get zaman => integer()();
  TextColumn get durum => text().withDefault(const Constant('planli'))();
  IntColumn get acildi => integer().nullable()();
  IntColumn get cevaplandi => integer().nullable()();
  IntColumn get createdAt => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────── Çözülen sorular (v26) ─────────────

/// Tablette çözülen HER sorunun (doğrular dahil) hafif kaydı: "bu hatayı öğrendim mi?"
/// hesabının soru düzeyi girdisi (docs/TABLET_PDF.md, bölüm I). Görsel ve kart yok.
///
/// Benzersizlik kararı: (belge, sayfa, soru no) üzerinde benzersiz anahtar YOK. Aynı soru
/// tekrar çözülünce YENİ satır eklenir (her deneme ayrı öğrenme kanıtıdır; zaman sırası
/// `solvedAt`). Kimlik UUIDv7'dir. Yabancı anahtar YOK: kablosuz eşitlemede satır, PDF belgesi
/// satırından önce gelebilir ve belge silinince öğrenme kanıtı sessizce silinmemeli.
/// `result`: `correct` | `wrong` | `blank` (depo doğrular). `types`: virgülle ayrılmış
/// soru türü anahtarları. `topicKey`: `topicOfCard` ile aynı anahtar (`meb:<id>` ya da
/// `txt:<ders>:<katlanmış ad>`). `text`: kısa soru metni (en çok 1000 karakter; depo keser).
/// `questionId`: varsa yanlış kartın kimliği.
/// GİZLİ KURAL: koç/MCP bu tabloyu okursa `questionId` gizli (`koc_gizli`) bir karta aitse
/// satırın metni ve konusu çıkmaz. Koç/MCP bu tabloyu şimdilik OKUMUYOR.
@DataClassName('SolvedQuestionRow')
class SolvedQuestions extends Table {
  TextColumn get id => text()();
  TextColumn get pdfDocumentId => text()();
  IntColumn get pdfPage => integer()();
  IntColumn get number => integer().nullable()();
  TextColumn get result => text()();
  IntColumn get seconds => integer().nullable()();
  TextColumn get topicKey => text().nullable()();
  TextColumn get types => text().withDefault(const Constant(''))();
  TextColumn get questionText => text().named('text').nullable()();
  DateTimeColumn get solvedAt => dateTime()();
  TextColumn get questionId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// ───────────────────────── v10 (şema 27) ─────────────────────────

/// Koç sohbet kanalı (şema 27). Ana kanalın satırı YOKTUR: `koc_sohbet.kanal = 'ana'`.
/// Diğer sohbetler burada; silinmez, `arsiv` ile gizlenir.
@DataClassName('KocKanalRow')
class KocKanallar extends Table {
  TextColumn get id => text()();
  TextColumn get baslik => text()();
  BoolColumn get arsiv => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Şema 31: sohbetin bağlı olduğu proje (`koc_projeler.id`); boşsa projesiz.
  TextColumn get projeId => text().nullable()();

  /// Şema 31: listenin başına sabitlendi.
  BoolColumn get sabit => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koç projesi (şema 31, senkron): kendi yönergesi, dosyaları ve sohbetleri olan çalışma alanı.
/// Koçun bildikleri (bilgi deposu, çizelge, takvim) projeler arasında ORTAKTIR.
/// `dosyalar`: JSON `["koc/…"]` (medya köküne göre göreli yollar). Silinmez, `arsiv` ile gizlenir.
@DataClassName('KocProjeRow')
class KocProjeler extends Table {
  TextColumn get id => text()();
  TextColumn get ad => text()();
  TextColumn get yonerge => text().withDefault(const Constant(''))();
  IntColumn get renk => integer().withDefault(const Constant(0))();
  TextColumn get dosyalar => text().withDefault(const Constant('[]'))();
  BoolColumn get arsiv => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Haftalık takvim kalemi (şema 27): ders, uyku, etüt, yemek, yurt, çarşı izni, yer.
/// `gunler`: bit maskesi (Pazartesi = 1, Salı = 2, … Pazar = 64). Saatler gün başından
/// dakika; `bitisDk < baslangicDk` gece yarısını geçer (uyku). `kaynak`: ben | koc | foto.
/// Saat UYDURULMAZ: koç yalnız öğrencinin söylediğini ya da fotoğraftan okunanı yazar.
@DataClassName('TakvimKalemiRow')
class TakvimKalemleri extends Table {
  TextColumn get id => text()();
  TextColumn get tur => text()();
  TextColumn get baslik => text()();
  IntColumn get gunler => integer()();
  IntColumn get baslangicDk => integer()();
  IntColumn get bitisDk => integer()();
  TextColumn get yer => text().nullable()();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Yapılacaklar ve ödevler (şema 27). `tur`: odev | eksik_bilgi | gorev.
/// `durum`: acik | bitti | iptal (satır silinmez). `kaynak`: ben | koc.
/// `bagliTablo`/`bagliId`: örn. bilgisi eksik kitap (`books`, kitap kimliği).
@DataClassName('YapilacakRow')
class Yapilacaklar extends Table {
  TextColumn get id => text()();
  TextColumn get baslik => text()();
  TextColumn get tur => text().withDefault(const Constant('gorev'))();
  TextColumn get ders => text().nullable()();
  DateTimeColumn get sonTarih => dateTime().nullable()();
  DateTimeColumn get hatirlat => dateTime().nullable()();
  TextColumn get durum => text().withDefault(const Constant('acik'))();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  TextColumn get notMetni => text().nullable()();
  TextColumn get bagliTablo => text().nullable()();
  TextColumn get bagliId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get bittiAt => dateTime().nullable()();

  /// Şema 33: ne zaman başlanacak (uzun ödev), her gün yapılacak mı, yapılan günler
  /// (JSON, `["2026-12-27"]`) ve hatırlatma biçimi: otomatik | kapali.
  DateTimeColumn get baslangic => dateTime().nullable()();
  BoolColumn get herGun => boolean().withDefault(const Constant(false))();
  TextColumn get bitenGunler => text().withDefault(const Constant('[]'))();
  TextColumn get hatirlatma => text().withDefault(const Constant('otomatik'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ekran süresi ölçümü (YEREL, şema 27; deftere girmez). Bir zaman aralığında
/// telefonun ön planda kullanıldığı dakikalar. `uygulamalar`: JSON
/// `[{"ad": "...", "dk": 12}]` (paket adı değil, görünen ad). `baglam`: etut | oturum | gun.
@DataClassName('EkranSuresiRow')
class EkranSuresi extends Table {
  TextColumn get id => text()();
  IntColumn get baslangic => integer()(); // epoch sn
  IntColumn get bitis => integer()(); // epoch sn
  IntColumn get toplamDk => integer()();
  TextColumn get uygulamalar => text().withDefault(const Constant('[]'))();
  TextColumn get baglam => text().withDefault(const Constant('gun'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Günlük çizelgenin saatli blokları (YEREL, şema 27; deftere ve eşitlemeye girmez). 10.10'dan beri
/// öğrenci de görür, ekler, düzeltir (`gun_cizelgesi.dart`). Koç konuşmalardan, oturumlardan, takvimden ve ekran süresinden
/// "Öğrenci ne zaman ne yaptı" bloklarını doldurur. `baslangic`/`bitis`: epoch sn (`bitis` null =
/// süren ya da bilinmeyen bitiş). `tur`: uyku | ders | etut | calisma | serbest | yemek | yol |
/// telefon | diger. `kaynak`: ogrenci_dedi | oturum | takvim | ekran | cikarim. `guven`: 1 (zayıf)
/// – 3 (güçlü). Tek kaynağa güvenilmez: çelişen kayıt silinmez, ikisi de kalır.
@DataClassName('KocCizelgeRow')
class KocCizelge extends Table {
  TextColumn get id => text()();
  IntColumn get baslangic => integer()();
  IntColumn get bitis => integer().nullable()();
  TextColumn get tur => text()();
  TextColumn get aciklama => text().withDefault(const Constant(''))();
  TextColumn get ders => text().nullable()();
  TextColumn get kaynak => text().withDefault(const Constant('ogrenci_dedi'))();
  IntColumn get guven => integer().withDefault(const Constant(2))();
  IntColumn get createdAt => integer()(); // epoch sn

  @override
  Set<Column> get primaryKey => {id};
}

/// Okulda işlenen konu (şema 27, senkron): "bugün matematikte türev işlendi". Koç sorar ve
/// yazar; öğrencinin bitirmesi gereken konular buradan çıkarılır. `notAldi`: null = bilinmiyor.
/// `notId`: ders notu fotoğrafı kaydedildiyse `study_notes.id`.
@DataClassName('OkuldaIslenenRow')
class OkuldaIslenen extends Table {
  TextColumn get id => text()();
  DateTimeColumn get tarih => dateTime()();
  TextColumn get ders => text()();
  TextColumn get konu => text()();
  BoolColumn get notAldi => boolean().nullable()();
  TextColumn get notId => text().nullable()();
  TextColumn get kaynak => text().withDefault(const Constant('koc'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Şema 35: okul | dyk (DYK ya da kurs dersi).
  TextColumn get yer => text().withDefault(const Constant('okul'))();

  /// Şema 37: dersin saati, gece yarısından dakika (null: bilinmiyor).
  IntColumn get basDk => integer().nullable()();
  IntColumn get bitDk => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koçun takip soruları (YEREL, şema 27): geçiştirilen ya da sonra sorulacak sorular.
/// `sorulacak`: epoch sn, bu saatten sonra sorulur. `durum`: acik | kapandi.
/// `sayac`: kaç kez soruldu. Şema 33: `durum` ayrıca `soruldu` (sohbete düştü, cevap bekliyor),
/// `cevaplandi` ve `gecti` (öğrenci "şimdi değil" dedi) olur. Bildirim olarak da gider (sessiz saatlere denk gelmez).
@DataClassName('KocTakipRow')
class KocTakipler extends Table {
  TextColumn get id => text()();
  TextColumn get soru => text()();
  TextColumn get neden => text().withDefault(const Constant(''))();
  IntColumn get sorulacak => integer()();
  TextColumn get durum => text().withDefault(const Constant('acik'))();
  IntColumn get sayac => integer().withDefault(const Constant(0))();
  TextColumn get sonuc => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get kapandiAt => integer().nullable()();

  /// Şema 33: koçun kendi kendine sorduğu soruların olayı (koc | oturum | calisma | yapilacak |
  /// okul | deneme | merak) ve aynı olayın iki kez sorulmaması için anahtarı (`oturum:<id>`).
  TextColumn get olay => text().withDefault(const Constant('koc'))();
  TextColumn get anahtar => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Çalışma saatinde ne yapılacağı ve ne olduğu (şema 33, senkron). Haftalık takvimdeki bir etüdün
/// o günkü hâli ([takvimId] dolu) ya da tek seferlik çalışma. `durum`: planli | tamam | yarim |
/// yapilmadi. `sonuc`: öğrencinin anlattığı (beyan; ölçüm değildir). `kaynak`: ben | koc.
@DataClassName('OturumPlaniRow')
@TableIndex(name: 'ix_oturum_plani_gun', columns: {#gun})
class OturumPlanlari extends Table {
  TextColumn get id => text()();
  TextColumn get gun => text()(); // YYYY-AA-GG
  IntColumn get baslangicDk => integer()();
  IntColumn get bitisDk => integer()();
  TextColumn get takvimId => text().nullable()();
  TextColumn get ne => text().withDefault(const Constant(''))();
  TextColumn get ders => text().nullable()();
  TextColumn get kitapId => text().nullable()();
  TextColumn get durum => text().withDefault(const Constant('planli'))();
  TextColumn get sonuc => text().nullable()();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koçun kendi takvimi (şema 33, senkron): gün gün, ders ders kısa notlar. Öğrencinin takviminden
/// ayrıdır; yalnız Araçlar'dan görünür. `tur`: yapti | yapmadi | zorlandi | duzeldi | gun (günün genel
/// notu) | not. Okulda işlenenler `okulda_islenen`dedir. `kaynak`: ogrenci_dedi | olculdu | cikarim.
/// [bagli]: dayandığı kayıt, `tablo:kimlik` (ör. `study_sessions:…`).
@DataClassName('KocGunlukRow')
@TableIndex(name: 'ix_koc_gunluk_gun', columns: {#gun})
class KocGunluk extends Table {
  TextColumn get id => text()();
  TextColumn get gun => text()(); // YYYY-AA-GG
  TextColumn get ders => text().nullable()();
  TextColumn get konu => text().nullable()();
  TextColumn get tur => text().withDefault(const Constant('not'))();
  TextColumn get metin => text()();
  TextColumn get kaynak => text().withDefault(const Constant('ogrenci_dedi'))();
  TextColumn get bagli => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sesli alarmlar (şema 33, senkron). [anahtar] doluysa saati bir çalışma saatinden gelir: `etut:<takvimId>`
/// (o etüdün her günü) ya da `plan:<oturum_planlari.id>`; saat takvimle birlikte kayar. Boşsa
/// [zaman] (tek sefer) ya da [gunler] + [dk] (haftalık). `durum`: bekliyor (koç ya da uygulama
/// hazırladı, öğrenci daha Evet demedi: ÇALMAZ) | acik | kapali.
@DataClassName('AlarmRow')
class Alarmlar extends Table {
  TextColumn get id => text()();
  TextColumn get anahtar => text().nullable()();
  DateTimeColumn get zaman => dateTime().nullable()();
  IntColumn get gunler => integer().withDefault(const Constant(0))();
  IntColumn get dk => integer().withDefault(const Constant(0))();
  TextColumn get metin => text().withDefault(const Constant(''))();

  /// Boş: ayardaki varsayılan ses.
  TextColumn get ses => text().nullable()();
  TextColumn get durum => text().withDefault(const Constant('bekliyor'))();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Şema 34: ders | uyanma | diger. [anahtar]ı olan (çalışma saatine bağlı) alarm hep derstir.
  TextColumn get tur => text().withDefault(const Constant('diger'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Uzun vadeli görevler (şema 34, senkron): haftalar, aylar süren iş. Ödev ve günlük görevden ayrıdır
/// (`yapilacaklar`). [adimlar]: JSON `[{"m": "metin", "b": epoch sn ya da yok}]`; sıradaki adım ilk
/// bitmemiş olandır. [gelismeler]: JSON `[{"t": epoch sn, "m": "metin"}]`, eskiden yeniye.
/// `durum`: suruyor | bekliyor ([bekledigi] neyi beklediği) | bitti | iptal (satır silinmez).
@DataClassName('UzunGorevRow')
class UzunGorevler extends Table {
  TextColumn get id => text()();
  TextColumn get baslik => text()();
  TextColumn get ders => text().nullable()();
  TextColumn get durum => text().withDefault(const Constant('suruyor'))();
  TextColumn get bekledigi => text().withDefault(const Constant(''))();
  DateTimeColumn get sonTarih => dateTime().nullable()();
  TextColumn get adimlar => text().withDefault(const Constant('[]'))();
  TextColumn get gelismeler => text().withDefault(const Constant('[]'))();
  TextColumn get kaynak => text().withDefault(const Constant('ben'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get bittiAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sorunun KOÇ için kısa tarifi (şema 33, senkron): öğrencinin gördüğü etiketlerden ayrıdır. Koç
/// "kimyada şu konudaki yanlışlarım" denince fotoğraf açmadan bununla arar. [id] = `question_cards.id`
/// (yabancı anahtar yok: eşitlemede satır, karttan önce gelebilir). Gizli kartın tarifi koça gitmez.
@DataClassName('SoruOzetiRow')
class SoruOzetleri extends Table {
  TextColumn get id => text()();
  TextColumn get konu => text().withDefault(const Constant(''))();
  TextColumn get beceri => text().withDefault(const Constant(''))();
  TextColumn get hata => text().withDefault(const Constant(''))();
  TextColumn get ozet => text()();

  /// Koçun sohbetten kaydettiği soruda: hangi ek ve ekin neresi ("sol,üst,sağ,alt", binde; PDF'te
  /// "sayfa:…"). Aynı soru ikinci kez kaydedilmesin diye.
  TextColumn get ek => text().nullable()();
  TextColumn get kutu => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koça sohbetten gelen her türden dosyanın kaydı (şema 28, yerel). Dosyanın kendisi medya
/// klasöründe (`koc/…`) durur; burada özgün adı, türü ve boyutu tutulur ki koç sonra bulabilsin.
/// Hangi mesaja bağlı olduğu `koc_sohbet.ekler`dedir (gizli mesajın dosyası koça gösterilmez).
@DataClassName('KocDosyaRow')
class KocDosyalar extends Table {
  TextColumn get yol => text()();
  TextColumn get ad => text()();

  /// gorsel | pdf | metin | diger
  TextColumn get tur => text()();
  IntColumn get boyut => integer()();
  IntColumn get createdAt => integer()();

  /// Şema 35: öğrenci dosyayı "Koçun dosyaları"na kendisi koydu.
  BoolColumn get rafta => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {yol};
}

/// Koçun bilgi deposu (şema 29, senkron): dosyalardan ve sohbetten çıkan kısa bilgiler.
/// Her satır bir GÖZLEMDİR ("şu gün, şu kaynaktan, konu · alan = değer"); üzerine yazılmaz,
/// silinmez, yalnız `durum` değişir: gecerli | eskidi | yanlis. Güven ve çelişki saklanmaz,
/// `koc_bilgi.dart` hesaplar. `tur = dosya`: okunan dosyanın özeti ("bu dosya işlendi").
/// `kaynak`: ogrenci_dedi | dosya | uygulama | cikarim. `mesajId`: yazıldığı turdaki öğrenci mesajı;
/// o mesaj koçtan gizlenirse bilgi de koça gitmez.
@DataClassName('KocBilgiRow')
class KocBilgiler extends Table {
  TextColumn get id => text()();
  TextColumn get tur => text()();
  TextColumn get konu => text()();
  TextColumn get alan => text()();
  TextColumn get deger => text()();
  TextColumn get kaynak => text()();
  TextColumn get yol => text().nullable()();
  TextColumn get mesajId => text().nullable()();
  TextColumn get durum => text().withDefault(const Constant('gecerli'))();
  DateTimeColumn get gecerliSon => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koçun görevleri (şema 35, senkron): her gün ya da belli günlerde öğreneceği şeyler. Hazır görevler
/// kodda durur (`koc_gorev.dart`); burada yalnız öğrencinin değiştirdiği hazır görev (kimliği `gorev-…`)
/// ve koçun ya da öğrencinin açtığı görevler vardır. [soru] doluysa telefon o gün kendisi sorar;
/// [tabloId] doluysa cevap o tabloya yazılır; ikisi de boşsa koçun kendi işidir. `an`: sabah |
/// ders_sonrasi | aksam | gun. `durum`: acik | kapali | bitti. Günler YYYY-AA-GG.
@DataClassName('KocGorevRow')
class KocGorevler extends Table {
  TextColumn get id => text()();
  TextColumn get baslik => text()();
  TextColumn get soru => text().withDefault(const Constant(''))();
  TextColumn get an => text().withDefault(const Constant('gun'))();
  IntColumn get gunler => integer().withDefault(const Constant(127))();
  TextColumn get durum => text().withDefault(const Constant('acik'))();
  TextColumn get kaynak => text().withDefault(const Constant('koc'))();
  TextColumn get tabloId => text().nullable()();
  TextColumn get bitis => text().nullable()();

  /// Bu güne kadar (o gün dahil) duraklatıldı.
  TextColumn get beklet => text().nullable()();
  TextColumn get sonYapilan => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Koçun açtığı tablolar (şema 35, senkron): öğrenci "yeni bir şey takip etmek istiyorum" deyince.
/// [sutunlar]: JSON `[{"ad": "Miktar", "tur": "sayi", "birim": "ml"}]` (`koc_tablo.dart`). Hazır
/// tabloların (uyku, okul, DYK ve etüt, boş zaman) satırı yoktur; onlar kodda tanımlıdır.
/// `durum`: acik | arsiv (silinmez).
@DataClassName('KocTabloRow')
class KocTablolar extends Table {
  TextColumn get id => text()();
  TextColumn get ad => text()();
  TextColumn get aciklama => text().withDefault(const Constant(''))();
  TextColumn get sutunlar => text()();
  TextColumn get durum => text().withDefault(const Constant('acik'))();
  TextColumn get kaynak => text().withDefault(const Constant('koc'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Öğrenciyle koçun anlaşmaları (şema 35, senkron). `durum`: teklif | gecerli | bitti; öğrenci telefonu
/// sallayınca geçerli olur. [bitis] YYYY-AA-GG.
@DataClassName('KocAnlasmaRow')
class KocAnlasmalar extends Table {
  TextColumn get id => text()();
  TextColumn get metin => text()();
  TextColumn get durum => text().withDefault(const Constant('teklif'))();
  TextColumn get bitis => text().nullable()();
  DateTimeColumn get elSikisma => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Tablo satırı. [degerler]: JSON `{"Miktar": "500"}`; değerler sütun türüne göre denetlenmiş metindir.
/// [mesajId]: hangi öğrenci mesajından yazıldı; o mesaj koçtan gizlenirse satır da koça gitmez.
/// `kaynak`: ogrenci_dedi | ekran_goruntusu | cikarim.
@DataClassName('KocTabloSatiriRow')
@TableIndex(name: 'ix_koc_tablo_satiri', columns: {#tabloId, #gun})
class KocTabloSatirlari extends Table {
  TextColumn get id => text()();
  TextColumn get tabloId => text()();
  TextColumn get gun => text()();
  TextColumn get degerler => text().withDefault(const Constant('{}'))();
  TextColumn get etiketler => text().withDefault(const Constant('[]'))();
  TextColumn get kaynak => text().withDefault(const Constant('ogrenci_dedi'))();
  TextColumn get mesajId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// MEB kitaplarının okunması (şema 36, YEREL). Bir satır = kitabın [bas]..[son] sayfaları. `durum`:
/// bekliyor | gonderiliyor | gonderildi | bitti | olmadi. [paket]: Claude'daki toplu işlemin kimliği;
/// istek gider gitmez yazılır ki aynı sayfalar iki kez ödenmesin. [ayrilan] ve [harcanan] nano dolar.
@DataClassName('KitapParcaRow')
class KitapParcalari extends Table {
  TextColumn get id => text()();
  IntColumn get kitap => integer()();
  IntColumn get bas => integer()();
  IntColumn get son => integer()();
  TextColumn get durum => text().withDefault(const Constant('bekliyor'))();
  TextColumn get paket => text().nullable()();
  IntColumn get deneme => integer().withDefault(const Constant(0))();
  IntColumn get ayrilan => integer().withDefault(const Constant(0))();
  IntColumn get harcanan => integer().withDefault(const Constant(0))();
  IntColumn get zaman => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Kitaptan çıkan konu notları (şema 36, YEREL): kısa, kendi cümlesiyle; kitap metni yoktur.
/// [onkosul], [hata], [kavram]: JSON metin listesi.
@DataClassName('KitapNotuRow')
class KitapNotlari extends Table {
  TextColumn get id => text()();
  TextColumn get parca => text()();
  IntColumn get kitap => integer()();
  IntColumn get sira => integer()();
  TextColumn get konu => text()();
  TextColumn get ozet => text()();
  TextColumn get onkosul => text().withDefault(const Constant('[]'))();
  TextColumn get hata => text().withDefault(const Constant('[]'))();
  TextColumn get kavram => text().withDefault(const Constant('[]'))();
  IntColumn get sayfa => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
