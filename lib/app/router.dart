import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/alarm/presentation/alarmlar_screen.dart';
import '../features/alarm/presentation/bildirimler_screen.dart';
import '../features/nobet/presentation/nobet_screen.dart';
import '../features/anlik/presentation/anlik_screens.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/ledger/presentation/ledger_screens.dart';
import '../features/home/home_screen.dart';
import '../features/koc/presentation/bilgi_deposu_screen.dart';
import '../features/koc/presentation/gizli_kayitlar_screen.dart';
import '../features/koc/presentation/hakkimda_screen.dart';
import '../features/koc/presentation/koc_dosyalar_screen.dart';
import '../features/koc/presentation/koc_kesif_screen.dart';
import '../features/koc/presentation/koc_proje_screen.dart';
import '../features/koc/presentation/koc_screen.dart';
import '../features/koc/presentation/koc_takvimi_screen.dart';
import '../features/koc/presentation/koc_yonerge_screen.dart';
import '../features/koc/presentation/meb_kitaplari_screen.dart';
import '../features/koc/presentation/okuma_gunlugu_screen.dart';
import '../features/library/presentation/book_detail_screen.dart';
import '../features/library/presentation/books_screen.dart';
import '../features/library/presentation/test_detail_screen.dart';
import '../features/mock_exam/domain/karne_import.dart';
import '../features/mock_exam/presentation/edit_mock_exam_screen.dart';
import '../features/mock_exam/presentation/karne_import_screen.dart';
import '../features/mock_exam/presentation/mock_exam_detail_screen.dart';
import '../features/mock_exam/presentation/mock_exams_screen.dart';
import '../features/notes/presentation/note_editor_screen.dart';
import '../features/planning/presentation/create_plan_screen.dart';
import '../features/saglik/presentation/saglik_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/planning/presentation/plan_screen.dart';
import '../features/question_bank/presentation/question_prefill.dart';
import '../features/question_bank/presentation/screens/add_question_screen.dart';
import '../features/question_bank/presentation/screens/incomplete_screen.dart';
import '../features/question_bank/presentation/screens/notebook_screen.dart';
import '../features/question_bank/presentation/screens/question_detail_screen.dart';
import '../features/question_bank/presentation/screens/review_screen.dart';
import '../features/study_session/presentation/screens/active_session_screen.dart';
import '../features/study_session/presentation/screens/session_history_screen.dart';
import '../features/study_session/presentation/screens/session_results_screen.dart';
import '../features/study_session/presentation/screens/session_setup_screen.dart';
import '../features/study_session/domain/study_session.dart';
import '../features/takvim/presentation/takvim_screen.dart';
import '../features/uzun/presentation/uzun_gorevler_screen.dart';
import '../features/yapilacaklar/presentation/yapilacaklar_screen.dart';
import '../features/koc/presentation/hedef_screen.dart';
import '../features/tools/presentation/tools_screen.dart';
import '../features/tools/presentation/practice_test_screen.dart';
import 'app_shell.dart';
import 'routes.dart';

/// Alt sayfayı ana ekranın ÜSTÜNE açar. Hoş geldin ya da anlaşma ekranı dururken yönlendirici daha
/// kurulmamıştır; o anda `push` edilen sayfa tek sayfa olarak kalırdı: geri oku çıkmaz, geri hareketi
/// uygulamayı kapatırdı. O yüzden önce ana ekranın kurulması beklenir.
void altSayfaAc(GoRouter router, String yol) {
  final d = router.routerDelegate;
  if (d.currentConfiguration.isNotEmpty) {
    unawaited(router.push(yol));
    return;
  }
  void kuruldu() {
    if (d.currentConfiguration.isEmpty) return;
    d.removeListener(kuruldu);
    // Bildirim çizim sırasında gelebilir: yeni sayfa ondan sonra açılır.
    scheduleMicrotask(() => unawaited(router.push(yol)));
  }

  d.addListener(kuruldu);
}

/// Alt çubuktaki sekmeler, sırasıyla: Bugün, Koç, Defter, Kitaplar, Deneme.
/// Dal indeksleri [AppShell] ile aynı sırada.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.koc,
                // `?bildirim=<id>`: koç bildirimine dokunuldu (KocScreen sohbete düşürür).
                builder: (context, state) => KocScreen(bildirimId: state.uri.queryParameters['bildirim']),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.notebook,
                builder: (context, state) => const NotebookScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.books,
                builder: (context, state) => const BooksScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.mockExams,
                builder: (context, state) => const MockExamsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: AppRoutes.kocHakkimda, builder: (context, state) => const HakkimdaScreen()),
      GoRoute(path: AppRoutes.kocGizli, builder: (context, state) => const GizliKayitlarScreen()),
      GoRoute(path: AppRoutes.saglik, builder: (context, state) => const SaglikScreen()),
      GoRoute(path: AppRoutes.kocBilgi, builder: (context, state) => const BilgiDeposuScreen()),
      GoRoute(path: AppRoutes.kocDosyalar, builder: (context, state) => const KocDosyalarScreen()),
      GoRoute(path: '/koc/dosyalar/:id', builder: (context, state) => KocTabloScreen(id: state.pathParameters['id']!)),
      GoRoute(path: AppRoutes.kocKitaplar, builder: (context, state) => const MebKitaplariScreen()),
      GoRoute(path: AppRoutes.kocYonerge, builder: (context, state) => const KocYonergeScreen()),
      GoRoute(path: AppRoutes.kocOkuma, builder: (context, state) => const OkumaGunluguScreen()),
      GoRoute(path: '/koc/proje/:id', builder: (context, state) => KocProjeScreen(id: state.pathParameters['id']!)),
      // Analiz artık Araçlar'ın altında, tam ekran sayfa.
      GoRoute(path: AppRoutes.insights, builder: (context, state) => const DashboardScreen()),
      GoRoute(path: AppRoutes.anlikTab, builder: (context, state) => const AnlikScreen()),
      // Tam ekran sayfalar: alt çubuğun üstünde açılır. Sabit yollar (new,
      // incomplete) parametreli yollardan ÖNCE gelmeli.
      GoRoute(
        path: AppRoutes.newSession,
        builder: (context, state) => SessionSetupScreen(hazir: state.extra is List<SessionItemDraft> ? state.extra! as List<SessionItemDraft> : const []),
      ),
      GoRoute(path: AppRoutes.activeSession, builder: (context, state) => const ActiveSessionScreen()),
      GoRoute(
        path: '/session/:id/results',
        builder: (context, state) => SessionResultsScreen(sessionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.newQuestion,
        builder: (context, state) => AddQuestionScreen(prefill: state.extra as QuestionPrefill?),
      ),
      GoRoute(path: AppRoutes.incompleteQuestions, builder: (context, state) => const IncompleteQuestionsScreen()),
      GoRoute(
        path: '/questions/:id/edit',
        builder: (context, state) => AddQuestionScreen(editCardId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/questions/:id',
        builder: (context, state) => QuestionDetailScreen(cardId: state.pathParameters['id']!),
      ),
      GoRoute(path: AppRoutes.newAnlik, builder: (context, state) => const AnlikEditorScreen()),
      GoRoute(
        path: '/anlik/not/:id',
        builder: (context, state) => AnlikEditorScreen(noteId: state.pathParameters['id']!),
      ),
      GoRoute(path: AppRoutes.people, builder: (context, state) => const PeopleScreen()),
      GoRoute(
        path: '/kisiler/:id',
        builder: (context, state) => PersonNotesScreen(personId: state.pathParameters['id']!),
      ),
      GoRoute(path: AppRoutes.tags, builder: (context, state) => const TagsScreen()),
      GoRoute(path: AppRoutes.plan, builder: (context, state) => const PlanScreen()),
      GoRoute(path: AppRoutes.newPlan, builder: (context, state) => const CreatePlanScreen()),
      GoRoute(path: AppRoutes.sessions, builder: (context, state) => const SessionHistoryScreen()),
      GoRoute(path: AppRoutes.settings, builder: (context, state) => const SettingsScreen()),
      GoRoute(path: AppRoutes.nobet, builder: (context, state) => const NobetScreen()),
      GoRoute(path: AppRoutes.bildirimler, builder: (context, state) => const BildirimlerScreen()),
      GoRoute(path: AppRoutes.kocKesif, builder: (context, state) => const KocKesifScreen()),
      GoRoute(path: AppRoutes.kocTakvimi, builder: (context, state) => const KocTakvimiScreen()),
      GoRoute(path: AppRoutes.tools, builder: (context, state) => const ToolsScreen()),
      GoRoute(path: AppRoutes.practiceTest, builder: (context, state) => const PracticeTestScreen()),
      GoRoute(path: AppRoutes.claudeChanges, builder: (context, state) => const ClaudeChangesScreen()),
      GoRoute(path: AppRoutes.takvim, builder: (context, state) => const TakvimScreen()),
      GoRoute(path: AppRoutes.yapilacaklar, builder: (context, state) => const YapilacaklarScreen()),
      GoRoute(path: AppRoutes.uzunGorevler, builder: (context, state) => const UzunGorevlerScreen()),
      GoRoute(path: '/uzun/:id', builder: (context, state) => UzunGorevScreen(id: state.pathParameters['id']!)),
      GoRoute(path: AppRoutes.alarmlar, builder: (context, state) => const AlarmlarScreen()),
      GoRoute(path: AppRoutes.hedef, builder: (context, state) => const HedefScreen()),
      GoRoute(
        path: AppRoutes.newNote,
        builder: (context, state) => NoteEditorScreen(initialSubject: state.extra as String?),
      ),
      GoRoute(
        path: '/notes/:id',
        builder: (context, state) => NoteEditorScreen(noteId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/books/:id/tests/:nodeId',
        builder: (context, state) => TestDetailScreen(
          bookId: state.pathParameters['id']!,
          nodeId: state.pathParameters['nodeId']!,
        ),
      ),
      GoRoute(
        path: '/books/:id',
        builder: (context, state) => BookDetailScreen(bookId: state.pathParameters['id']!),
      ),
      GoRoute(path: AppRoutes.review, builder: (context, state) => const ReviewScreen()),
      GoRoute(path: AppRoutes.newMockExam, builder: (context, state) => const EditMockExamScreen()),
      GoRoute(
        path: AppRoutes.karneImport,
        builder: (context, state) => KarneImportScreen(plan: state.extra! as KarneImportPlan),
      ),
      GoRoute(
        path: '/mock/:id/edit',
        builder: (context, state) => EditMockExamScreen(examId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/mock/:id',
        builder: (context, state) => MockExamDetailScreen(examId: state.pathParameters['id']!),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
