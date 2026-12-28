abstract final class AppRoutes {
  // Alt gezinme sekmeleri: Bugün, Koç, Defter, Kitaplar, Deneme.
  static const home = '/';
  static const books = '/books';
  static const notebook = '/notebook';
  static const mockExams = '/mock';
  static const insights = '/insights';
  static const anlikTab = '/anlik';
  static const koc = '/koc';
  static const kocHakkimda = '/koc/hakkimda';
  static const kocGizli = '/koc/gizli';
  static const kocOkuma = '/koc/okuma';
  static const kocBilgi = '/koc/bilgi';
  static const kocDosyalar = '/koc/dosyalar';
  static String kocTablo(String id) => '/koc/dosyalar/$id';
  static const kocYonerge = '/koc/yonerge';
  static String kocProje(String id) => '/koc/proje/$id';
  static const tools = '/tools';
  static const practiceTest = '/tools/test';
  static const claudeChanges = '/tools/degisiklikler';
  static const takvim = '/takvim';
  static const yapilacaklar = '/yapilacaklar';
  static const uzunGorevler = '/uzun';
  static String uzunGorev(String id) => '/uzun/$id';
  static const alarmlar = '/alarmlar';
  static const hedef = '/hedef';
  static const saglik = '/saglik';

  // Tam ekran sayfalar
  static const newSession = '/session/new';
  static const activeSession = '/session/active';
  static String sessionResults(String id) => '/session/$id/results';
  static const newQuestion = '/questions/new';
  static const incompleteQuestions = '/questions/incomplete';
  static String question(String id) => '/questions/$id';
  static String editQuestion(String id) => '/questions/$id/edit';
  static const plan = '/plan';
  static const newPlan = '/plan/new';
  static const sessions = '/sessions';
  static const newNote = '/notes/new';
  static const newAnlik = '/anlik/yeni';
  static String anlik(String id) => '/anlik/not/$id';
  static const people = '/kisiler';
  static String person(String id) => '/kisiler/$id';
  static const tags = '/etiketler';
  static const settings = '/settings';
  static const bildirimler = '/settings/bildirimler';
  static const kocTakvimi = '/koc/takvim';
  static const kocKesif = '/koc/kesif';
  static String note(String id) => '/notes/$id';
  static String book(String id) => '/books/$id';
  static String bookTest(String bookId, String nodeId) => '/books/$bookId/tests/$nodeId';
  static const review = '/review';
  static const newMockExam = '/mock/new';
  static const karneImport = '/mock/karne';
  static String mockExam(String id) => '/mock/$id';
  static String editMockExam(String id) => '/mock/$id/edit';
}
