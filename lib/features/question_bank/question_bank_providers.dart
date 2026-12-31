import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';
import '../curriculum/curriculum_providers.dart';
import '../curriculum/domain/curriculum.dart';
import '../library/domain/library.dart';
import '../library/domain/progress.dart';
import '../library/library_providers.dart';
import '../koc/domain/koc_gizli.dart';
import '../koc/koc_providers.dart';
import 'data/question_card_repository_impl.dart';
import 'data/solved_question_repository.dart';
import 'domain/card_progress_bulk.dart';
export 'domain/card_progress_bulk.dart' show CardProgress;
import 'domain/learning_progress.dart';
import 'domain/phone_attempts.dart';
import 'domain/recurrence.dart';
import 'domain/question_bank.dart';
import 'domain/question_card.dart';
import 'domain/question_grouping.dart';
import 'domain/quick_mark.dart';
import 'domain/smart_search.dart';
import 'data/search_store.dart';
import '../settings/settings_providers.dart';
import '../curriculum/domain/yks.dart';
import '../../core/text/turkish_text.dart';
import '../ocr/ocr_providers.dart';
import '../ocr/domain/ocr.dart';
import '../ocr/auto_tag_providers.dart';
import 'similar_providers.dart';
import 'data/question_extra_repository.dart';
import 'domain/question_extra.dart';

final questionCardRepositoryProvider = Provider<QuestionCardRepository>(
    (ref) => DriftQuestionCardRepository(ref.watch(appDatabaseProvider)));

final questionExtraRepositoryProvider = Provider((ref) => QuestionExtraRepository(
      ref.watch(appDatabaseProvider),
      media: ref.watch(mediaStorageProvider),
      ids: ref.watch(idGeneratorProvider),
      clock: ref.watch(clockProvider),
    ));

final questionExtrasProvider = StreamProvider.family<List<QuestionExtra>, String>(
    (ref, id) => ref.watch(questionExtraRepositoryProvider).watch(id));

/// Kart → elle ya da koçun verdiği test adı.
final testNamesProvider = StreamProvider<Map<String, String>>((ref) => ref.watch(questionExtraRepositoryProvider).watchTestNames());

final saveQuestionCardProvider = Provider((ref) => SaveQuestionCard(
      repository: ref.watch(questionCardRepositoryProvider),
      media: ref.watch(mediaStorageProvider),
      ids: ref.watch(idGeneratorProvider),
      clock: ref.watch(clockProvider),
    ));

final updateQuestionCardProvider = Provider((ref) => UpdateQuestionCard(
      repository: ref.watch(questionCardRepositoryProvider),
      media: ref.watch(mediaStorageProvider),
      clock: ref.watch(clockProvider),
    ));

final quickMarkProvider = Provider((ref) => QuickMarkQuestions(
      repository: ref.watch(questionCardRepositoryProvider),
      ids: ref.watch(idGeneratorProvider),
      clock: ref.watch(clockProvider),
    ));

final deleteQuestionCardProvider = Provider((ref) => DeleteQuestionCard(
      repository: ref.watch(questionCardRepositoryProvider),
      media: ref.watch(mediaStorageProvider),
    ));

final gradeReviewProvider = Provider((ref) => GradeReview(
      repository: ref.watch(questionCardRepositoryProvider),
      clock: ref.watch(clockProvider),
    ));

// ───────────────────────── Defter: filtre + gruplama ─────────────────────────

class QuestionFilterNotifier extends Notifier<QuestionFilter> {
  @override
  QuestionFilter build() => const QuestionFilter();

  void setText(String? value) {
    final trimmed = value?.trim();
    state = state.copyWith(text: () => (trimmed == null || trimmed.isEmpty) ? null : trimmed);
  }

  void setStarredOnly(bool value) => state = state.copyWith(starredOnly: value);
  void apply(QuestionFilter filter) => state = filter;
  void reset() => state = const QuestionFilter();
}

final questionFilterProvider =
    NotifierProvider<QuestionFilterNotifier, QuestionFilter>(QuestionFilterNotifier.new);

class GroupByNotifier extends Notifier<GroupBy> {
  @override
  GroupBy build() => GroupBy.subject;
  void set(GroupBy value) => state = value;
}

final questionGroupByProvider = NotifierProvider<GroupByNotifier, GroupBy>(GroupByNotifier.new);

/// Akıllı arama açık mı (Ayarlar › Arama).
final smartSearchEnabledProvider = Provider<bool>((ref) => ref.watch(settingsProvider).value?.smartSearch ?? true);

bool _smartActive(Ref ref) =>
    ref.watch(smartSearchEnabledProvider) && (ref.watch(questionFilterProvider).text?.trim().isNotEmpty ?? false);

/// Veritabanı sonucu: akıllı aramada metin süzgeci veritabanında değil
/// [smartSearchResultProvider]'da uygulanır (öteki filtreler burada).
final _searchBaseProvider = StreamProvider<List<QuestionCard>>((ref) {
  final filter = ref.watch(questionFilterProvider);
  final repo = ref.watch(questionCardRepositoryProvider);
  return repo.watch(_smartActive(ref) ? filter.copyWith(text: () => null) : filter);
});

/// Akıllı arama sonucu (puanlar ve "bunu mu demek istedin"); arama yoksa null.
final smartSearchResultProvider = Provider<AsyncValue<SmartSearchResult?>>((ref) {
  final base = ref.watch(_searchBaseProvider);
  if (!_smartActive(ref)) return base.whenData<SmartSearchResult?>((_) => null);
  final text = ref.watch(questionFilterProvider).text!;
  final curriculum = {for (final n in ref.watch(curriculumProvider).value ?? const <CurriculumNode>[]) n.id: n};
  // Fotoğraftan okunan soru metni (kök ve şıklar) de aranır.
  final ocr = ref.watch(ocrRecordsProvider).value ?? const <String, OcrRecord>{};
  final tags = ref.watch(autoTagsProvider);
  return base.whenData((cards) => smartSearch(cards, text, (c) {
        final read = ocr[OcrJob.questionId(c.id)];
        final node = c.mebNodeId == null ? null : curriculum[c.mebNodeId];
        final topic = node?.title ?? (c.topicText == null ? null : titleCaseTr(c.topicText!));
        return [
          if (topic != null) SearchField(topic, fieldWeights.topic),
          SearchField(subjectName(c.subject), fieldWeights.subject),
          SearchField(c.sourceName, fieldWeights.source),
          if (c.testLabel != null) SearchField(c.testLabel!, fieldWeights.test),
          if (c.reasonText != null) SearchField(c.reasonText!, fieldWeights.reason),
          if (c.note != null) SearchField(c.note!, fieldWeights.note),
          SearchField(c.status.label, fieldWeights.status),
          // Okunan metin parçalarıyla: soru cümlesi (biraz daha ağır), paragraf /
          // verilen bilgi (grafik açıklamaları dahil), şıklar, öncüller.
          if (read != null && read.ok)
            ...() {
              final parts = questionPartsOf(read);
              return [
                if (parts.prompt.isNotEmpty) SearchField(parts.prompt, fieldWeights.ocr + 0.1),
                if (parts.passage.isNotEmpty) SearchField(parts.passage, fieldWeights.ocr),
                if (parts.options.isNotEmpty) SearchField(parts.options, fieldWeights.ocr),
                if (parts.given.isNotEmpty) SearchField(parts.given, fieldWeights.ocr),
              ];
            }(),
          // Otomatik konu ve soru türü ("grafik yorumlama", "paragraf" …).
          if (tags[c.id] != null) SearchField(tags[c.id]!.summary, fieldWeights.reason),
        ];
      }));
});

/// Defter'de gösterilen sorular: akıllı aramada alaka sırasıyla.
final filteredQuestionsProvider = Provider<AsyncValue<List<QuestionCard>>>((ref) {
  final smart = ref.watch(smartSearchResultProvider);
  final result = smart.value;
  if (result != null) return AsyncData(result.cards);
  return ref.watch(_searchBaseProvider);
});

final searchHistoryRepositoryProvider = Provider((ref) => SearchHistoryRepository(ref.watch(appDatabaseProvider)));
final searchLogProvider = Provider<SearchLog>((ref) => SearchLog());

/// Arama geçmişi: tarayıcıdaki gibi en yeni başta.
class SearchHistoryNotifier extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() => ref.watch(searchHistoryRepositoryProvider).load();

  Future<void> add(String query) async {
    final current = state.value ?? await future;
    state = AsyncData(await ref.read(searchHistoryRepositoryProvider).save(pushHistory(current, query)));
  }

  Future<void> remove(String query) async {
    final current = state.value ?? const <String>[];
    state = AsyncData(await ref.read(searchHistoryRepositoryProvider).save([for (final e in current) if (e != query) e]));
  }

  Future<void> clear() async => state = AsyncData(await ref.read(searchHistoryRepositoryProvider).save(const []));
}

final searchHistoryProvider = AsyncNotifierProvider<SearchHistoryNotifier, List<String>>(SearchHistoryNotifier.new);

/// Filtresiz bütün defter (dışa aktarma "Tüm defter" için).
final allQuestionsProvider = StreamProvider<List<QuestionCard>>(
    (ref) => ref.watch(questionCardRepositoryProvider).watch(const QuestionFilter()));

final questionGroupsProvider = Provider<AsyncValue<List<QuestionGroup>>>((ref) {
  final cards = ref.watch(filteredQuestionsProvider);
  final by = ref.watch(questionGroupByProvider);
  final curriculum = ref.watch(curriculumProvider).value ?? const <CurriculumNode>[];
  final books = ref.watch(libraryProvider).value ?? const <Book>[];
  final tags = ref.watch(autoTagsProvider);
  final similar = by == GroupBy.similar ? ref.watch(similarGroupsProvider) : const <String, int>{};
  final testNames = by == GroupBy.test ? ref.watch(testNamesProvider).value ?? const <String, String>{} : const <String, String>{};
  return cards.whenData((list) => groupQuestions(
        list,
        by,
        curriculum: {for (final n in curriculum) n.id: n},
        bookTitles: {for (final b in books) b.id: b.title},
        fallbackTopics: fallbackTopicsFor(list, tags),
        testNames: testNames,
        similarGroups: by == GroupBy.similar ? similar : const {},
        similarTitles: by == GroupBy.similar ? similarTitlesFor(similar, list, fallbackTopicsFor(list, tags)) : const {},
      ));
});

final questionByIdProvider = StreamProvider.family<QuestionCard?, String>(
    (ref, id) => ref.watch(questionCardRepositoryProvider).watchById(id));

// ───────────────────────── Aralıklı tekrar ─────────────────────────

final dueCountProvider = StreamProvider<int>(
    (ref) => ref.watch(questionCardRepositoryProvider).watchDueCount(ref.watch(clockProvider)()));

/// Oturum başında bir kez okunur; tekrar sırasında liste kaymasın diye canlı akış değildir.
final dueReviewsProvider = FutureProvider.autoDispose<List<DueReview>>(
    (ref) => ref.watch(questionCardRepositoryProvider).dueNow(ref.watch(clockProvider)()));

// ───────────────────────── Eksikler ─────────────────────────

typedef IncompleteCard = ({QuestionCard card, List<MissingPart> missing});

final _incompleteRawProvider = StreamProvider<List<QuestionCard>>(
    (ref) => ref.watch(questionCardRepositoryProvider).watchIncomplete());

/// Fotoğrafı, çözümü, nedeni ya da konusu eksik kartlar. Konu yalnızca o dersin
/// müfredatında konu listesi varsa eksik sayılır.
final incompleteQuestionsProvider = Provider<AsyncValue<List<IncompleteCard>>>((ref) {
  final raw = ref.watch(_incompleteRawProvider);
  final curriculum = ref.watch(curriculumProvider).value ?? const <CurriculumNode>[];
  final withTopics = {for (final n in curriculum) n.subjectLabel};
  return raw.whenData((cards) {
    final out = <IncompleteCard>[];
    for (final c in cards) {
      final missing = c.missingParts(topicAvailable: withTopics.contains(c.subject));
      if (missing.isNotEmpty) out.add((card: c, missing: missing));
    }
    return out;
  });
});

final incompleteCountProvider =
    Provider<int>((ref) => ref.watch(incompleteQuestionsProvider).value?.length ?? 0);

/// Denemelerden gelen yanlış ve boşlar (deneme analizinde konu bazlı net kaybı).
final mockExamMistakesProvider = StreamProvider<List<QuestionCard>>(
    (ref) => ref.watch(questionCardRepositoryProvider).watchMockExamMistakes());

/// Bir kitap testine bağlı kartlar (test ekranı).
final cardsForNodeProvider = StreamProvider.family<List<QuestionCard>, String>(
    (ref, nodeId) => ref.watch(questionCardRepositoryProvider).watchForNode(nodeId));

/// Defter'de çoklu seçim (uzun bas → seç → sil).
class QuestionSelection extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void toggle(String id) => state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
  void clear() => state = const {};
  void selectAll(Iterable<String> ids) => state = {...state, ...ids};
}

final questionSelectionProvider = NotifierProvider<QuestionSelection, Set<String>>(QuestionSelection.new);

/// Defter görünümü: galeri (ızgara) ya da gruplu liste.
class NotebookGalleryMode extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool gallery) => state = gallery;
}

final notebookGalleryProvider = NotifierProvider<NotebookGalleryMode, bool>(NotebookGalleryMode.new);

/// Benzer grupların başlığı: gruptaki soruların en sık konusu, yoksa "Benzer sorular N".
Map<int, String> similarTitlesFor(Map<String, int> groups, List<QuestionCard> cards, Map<String, String> topics) {
  final counts = <int, Map<String, int>>{};
  for (final c in cards) {
    final g = groups[c.id];
    final t = topics[c.id];
    if (g == null || t == null) continue;
    final m = counts[g] ??= {};
    m[t] = (m[t] ?? 0) + 1;
  }
  final out = <int, String>{};
  for (final g in groups.values.toSet()) {
    final m = counts[g];
    final top = m == null ? null : (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    out[g] = top == null ? 'Benzer sorular $g' : '$top · benzer $g';
  }
  return out;
}


// ───────────────────── Benzer sorularda gelişim (bölüm I) ─────────────────────

final solvedQuestionRepositoryProvider =
    Provider((ref) => SolvedQuestionRepository(ref.watch(appDatabaseProvider)));

/// Kartın kendi `solved_questions` satırları (genelde 0 ya da 1).
final _mineRowsProvider = StreamProvider.autoDispose.family<List<SolvedQuestionRow>, String>(
    (ref, cardId) => ref.watch(solvedQuestionRepositoryProvider).watchByQuestionId(cardId));

/// [mine]'dan sonraki aday satırlar (dar sorgu; tüm tablo yüklenmez).
final _laterRowsProvider = StreamProvider.autoDispose.family<List<SolvedQuestionRow>, SolvedQuestionRow>(
    (ref, mine) => ref.watch(solvedQuestionRepositoryProvider).watchCandidatesAfter(mine));

/// Bu kayıt sayısından büyük hesap ayrı Isolate'te yapılır (ana iş parçacığı kilitlenmesin).
const int kProgressIsolateThreshold = 1500;

/// Testte düşürmek için geçersiz kılınır.
final progressIsolateThresholdProvider = Provider<int>((ref) => kProgressIsolateThreshold);

List<WrongProgress> _computeTablet(List<AttemptRecord> r) => computeWrongProgress(r);
List<WrongProgress> _computeTopic(List<AttemptRecord> r) => computeWrongProgress(r, similar: topicLevelSimilar);

Future<List<WrongProgress>> _compute(List<AttemptRecord> records, {required bool topicLevel, required int threshold}) {
  if (records.length <= threshold) {
    return Future.value(topicLevel ? _computeTopic(records) : _computeTablet(records));
  }
  return Isolate.run(() => topicLevel ? _computeTopic(records) : _computeTablet(records));
}

AttemptResult _resultOf(QuestionCard c) => AttemptResult.values.byName(c.status.name);

/// Yalnız yanlış/boş kart için; doğru kartta, kanıt yoksa ya da (telefonda) konusuz kartta null.
///
/// Kaynak VERİYE göre seçilir (platform sorulmaz): kartın `solved_questions` satırı varsa
/// (tablet/PDF) soru düzeyi + `tabletSimilar`; yoksa (telefon, PDF'siz kart) kartın kendisi
/// `createdAt` anında bir W sayılır ve `phoneAttempts` (test sonuçları) ile `topicLevelSimilar`.
/// Yalnız BU kart için hesaplanır: `[W, ...sonrakiler]` (dar sorgular; tüm tablo yüklenmez).
/// Tablet W'si kartın GÜNCEL durumuyla kurulur: ilk işaretleme "doğru" olup kart sonradan
/// yanlışa çevrilmişse de satır görünür (satır kanıt olarak kalır, düzenleme yeni satır yazmaz).
/// KARAR: konusuz kartta (telefon) satır GİZLENİR; konu yoksa benzer soru tanımsızdır.
/// Kayıtlar değişince yeniden hesaplanır; büyük hesap Isolate'te.
final cardProgressProvider = FutureProvider.autoDispose.family<CardProgress?, String>((ref, cardId) async {
  final card = await ref.watch(questionByIdProvider(cardId).future);
  if (card == null || card.status == QuestionStatus.correct) return null;
  final threshold = ref.watch(progressIsolateThresholdProvider);
  final mineRows = await ref.watch(_mineRowsProvider(cardId).future);
  final mine = mineRows.lastOrNull;
  if (mine != null) {
    final later = await ref.watch(_laterRowsProvider(mine).future);
    final w = AttemptRecord(
      id: mine.id,
      at: mine.solvedAt,
      result: _resultOf(card),
      topicKey: mine.topicKey,
      types: attemptRecordsOf([mine]).firstOrNull?.types ?? const <String>{},
      text: mine.questionText ?? '',
    );
    final list = await _compute([w, ...attemptRecordsOf(later)], topicLevel: false, threshold: threshold);
    final p = list.where((x) => x.wrong.id == mine.id).firstOrNull;
    return p == null ? null : (progress: p, topicLevel: false);
  }
  final books = await ref.watch(libraryProvider.future);
  final results = await ref.watch(testResultsProvider.future);
  final nodes = await ref.watch(curriculumProvider.future);
  final cur = {for (final n in nodes) n.id: n};
  final topic = topicOfCard(card, cur);
  if (topic == null) return null;
  final self = AttemptRecord(id: 'kart:${card.id}', at: card.createdAt, result: _resultOf(card), topicKey: topic.key);
  final later = [
    for (final a in phoneAttempts(
      books,
      results.values.where((r) => r.solvedAt.isAfter(card.createdAt)),
      curriculum: cur,
    ))
      // Kartın kendi testinin sonucu "sonraki benzer" sayılmaz.
      if (a.id != card.contentNodeId && a.topicKey == topic.key) a,
  ];
  final list = await _compute([self, ...later], topicLevel: true, threshold: threshold);
  final p = list.where((x) => x.wrong.id == self.id).firstOrNull;
  return p == null ? null : (progress: p, topicLevel: true);
});


/// Isolate'e (ya da doğrudan) giden tüm girdi: yalnız düz veri.
class _ProgressJob {
  const _ProgressJob({
    required this.misses,
    required this.rows,
    required this.books,
    required this.results,
    required this.curriculum,
    required this.hidden,
  });
  final List<QuestionCard> misses;
  final List<SolvedQuestionRow> rows;
  final List<Book> books;
  final List<TestResult> results;
  final Map<String, CurriculumNode> curriculum;
  final Set<String> hidden;
}

/// Satırlardan kart girdilerini kurar ve tek geçişte hesaplar (saf; Isolate içinde de çalışır).
Map<String, CardProgress> _progressJob(_ProgressJob j) {
  final lastRow = <String, SolvedQuestionRow>{}; // satırlar zamana göre artan: sonuncu kazanır
  for (final r in j.rows) {
    final q = r.questionId;
    if (q != null) lastRow[q] = r;
  }
  final wRows = <String, String>{};
  final noRow = <QuestionCard>[];
  for (final c in j.misses) {
    final r = lastRow[c.id];
    if (r != null) {
      wRows[c.id] = r.id;
    } else {
      noRow.add(c);
    }
  }
  var phoneRecords = const <AttemptRecord>[];
  final phoneCards = <PhoneCardInput>[];
  if (noRow.isNotEmpty) {
    phoneRecords = phoneAttempts(j.books, j.results, curriculum: j.curriculum);
    for (final c in noRow) {
      final t = topicOfCard(c, j.curriculum);
      if (t == null) continue; // konusuz telefon kartı: gizli (tek kart sürümüyle aynı)
      phoneCards.add(PhoneCardInput(
        cardId: c.id,
        excludeAttemptId: c.contentNodeId,
        self: AttemptRecord(
          id: phoneSelfId(c.id),
          at: c.createdAt,
          result: _resultOf(c),
          topicKey: t.key,
          correctN: 0,
          wrongN: 0,
          blankN: 0,
        ),
      ));
    }
  }
  return bulkCardProgress(
    tabletRecords: attemptRecordsOf(j.rows),
    tabletWRows: wRows,
    phoneRecords: phoneRecords,
    phoneCards: phoneCards,
    excludeQuestionIds: j.hidden,
    tabletQuestionOf: {
      if (j.hidden.isNotEmpty)
        for (final r in j.rows)
          if (r.questionId != null) r.id: r.questionId!,
    },
  );
}

/// Önce TÜM girdiler okunur (ilk await'ten sonra `ref.watch` yok), sonra hesap yapılır; büyükse Isolate'te.
Future<Map<String, CardProgress>> _allProgress(Ref ref, {required bool hideSecret}) async {
  final cardsF = ref.watch(allQuestionsProvider.future);
  final gizliF = hideSecret ? ref.watch(kocGizliProvider.future) : Future<GizliKume?>.value(null);
  final threshold = ref.watch(progressIsolateThresholdProvider);
  final repo = ref.watch(solvedQuestionRepositoryProvider);
  final booksF = ref.watch(libraryProvider.future);
  final resultsF = ref.watch(testResultsProvider.future);
  final nodesF = ref.watch(curriculumProvider.future);
  final (cards, gizli, books, results, nodes) = await (cardsF, gizliF, booksF, resultsF, nodesF).wait;
  final hidden = kocGizliSoruKimlikleri(gizli);
  final misses = [for (final c in cards) if (c.status != QuestionStatus.correct) c];
  if (misses.isEmpty) return const <String, CardProgress>{};
  final rows = await repo.list();
  final job = _ProgressJob(
    misses: misses,
    rows: rows,
    books: books,
    results: results.values.toList(),
    curriculum: {for (final n in nodes) n.id: n},
    hidden: hidden,
  );
  if (rows.length + job.results.length <= threshold) return _progressJob(job);
  return Isolate.run(() => _progressJob(job));
}

/// TÜM yanlış/boş kartların "bu hatayı öğrendim mi?" sonucu, tek geçişte (kart başına sağlayıcı yok).
/// Tek kart için [cardProgressProvider] ile AYNI sonuç. YEREL kullanım (tekrar sırası): gizli liste
/// beklenmez. Claude raporu/paketi bunu KULLANMAZ: [reportCardProgressProvider]. Büyük hesap
/// (satır dönüştürme + telefon kayıtları dahil) Isolate'te.
final allCardProgressProvider =
    FutureProvider.autoDispose<Map<String, CardProgress>>((ref) => _allProgress(ref, hideSecret: false));

/// Rapor/paket için: gizli liste (`koc_gizli`) YÜKLENMEDEN kurulmaz; gizli kartların sonucu ve onların
/// `solved_questions` satırları (başka kartların "sonraki benzer" sayısına bile) girmez.
final reportCardProgressProvider =
    FutureProvider.autoDispose<Map<String, CardProgress>>((ref) => _allProgress(ref, hideSecret: true));

/// Tekrar sıralaması için kart -> durum (kanıtı olmayan kart yok).
Map<String, LearnStatus> learnStatusOf(Map<String, CardProgress> m) =>
    {for (final e in m.entries) e.key: e.value.progress.status};

/// Tekrar ekranı bekleme sınırı; testte kısaltılır.
final reviewLearnTimeoutProvider = Provider<Duration>((ref) => const Duration(milliseconds: 1500));

/// Hesabı [timeout] kadar bekler; hata ya da zaman aşımında BOŞ harita (eski sıra) döner. Hiçbir zaman fırlatmaz.
Future<Map<String, LearnStatus>> learnStatusOrEmpty(Future<Map<String, CardProgress>> f, Duration timeout) =>
    f.then(learnStatusOf).timeout(timeout, onTimeout: () => const <String, LearnStatus>{}).catchError(
          (Object _) => const <String, LearnStatus>{},
        );
