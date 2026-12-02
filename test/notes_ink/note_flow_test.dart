import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/ink/data/ink_stroke_repository.dart';
import 'package:kocum/features/ink/domain/ink_stroke_record.dart';
import 'package:kocum/features/notes/data/ink_notebook_repository.dart';
import 'package:kocum/features/notes/data/note_view_mode_store.dart';
import 'package:kocum/features/notes/domain/flow_layout.dart';
import 'package:kocum/features/notes/domain/ink_notebook.dart';
import 'package:kocum/features/notes/domain/page_template.dart';
import 'package:kocum/features/notes/presentation/ink_notebook_screen.dart';
import 'package:kocum/features/notes/presentation/note_flow_view.dart';
import 'package:kocum/features/notes/presentation/note_page_editor.dart';

void main() {
  group('FlowLayout', () {
    final l = FlowLayout([(w: 100, h: 200), (w: 100, h: 100), (w: 100, h: 200)], width: 50, gap: 10, endHeight: 40);

    test('üst konum, toplam, son kart', () {
      expect(l.heights, [100, 50, 100]);
      expect(l.tops, [0, 110, 170]);
      expect(l.endTop, 280);
      expect(l.total, 320);
    });

    test('indexAt: boşluk üstteki sayfaya, sınırlara kırpılır', () {
      expect(l.indexAt(-5), 0);
      expect(l.indexAt(105), 0);
      expect(l.indexAt(110), 1);
      expect(l.indexAt(169), 1);
      expect(l.indexAt(999), 2);
    });

    test('visibleRange: ±1 sayfa payı, sınırlı', () {
      expect(l.visibleRange(0, 50), (first: 0, last: 1));
      expect(l.visibleRange(120, 130), (first: 0, last: 2));
      expect(l.visibleRange(0, 50, margin: 0), (first: 0, last: 0));
      expect(FlowLayout(const [], width: 10).visibleRange(0, 10), (first: 0, last: -1));
    });

    test('flowNearEnd: alt %15', () {
      expect(flowNearEnd(850, 1000), isTrue);
      expect(flowNearEnd(849, 1000), isFalse);
      expect(flowNearEnd(10, 0), isFalse);
    });

    test('görünüm tercihi: varsayılan akış, bozuk değer akış', () {
      expect(NoteViewMode.parse(null), NoteViewMode.flow);
      expect(NoteViewMode.parse('tek'), NoteViewMode.single);
      expect(NoteViewMode.parse('?'), NoteViewMode.flow);
    });
  });

  group('akış ekranı', () {
    late AppDatabase db;
    late InkNotebookRepository repo;
    late InkStrokeRepository strokes;

    Future<String> setup(WidgetTester t, {int pages = 3}) async {
      late String nb;
      await t.runAsync(() async {
        db = AppDatabase(NativeDatabase.memory());
        await db.customSelect('SELECT 1').get();
        repo = InkNotebookRepository(db);
        strokes = InkStrokeRepository(db);
        nb = await repo.createNotebook(title: 'Akış');
        await repo.ensureVisiblePage(nb);
        for (var i = 1; i < pages; i++) {
          await repo.addPage(nb);
        }
      });
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 15));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.runAsync(db.close);
      });
      t.view.physicalSize = const Size(1200, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      return nb;
    }

    Future<void> wait(WidgetTester t, [int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> mount(WidgetTester t, String nb) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: InkNotebookScreen(notebookId: nb, stylusOnlyOverride: true)),
        ),
      );
      await wait(t);
    }

    String indicator(WidgetTester t) => t.widget<Text>(find.byKey(const Key('note-page-indicator'))).data!;

    testWidgets('varsayılan akış: sayfalar alt alta, yalnız görünen (±1) sayfa canlı', (t) async {
      final nb = await setup(t, pages: 5);
      await mount(t, nb);
      expect(find.byKey(const Key('note-flow-content')), findsOneWidget);
      expect(find.byType(NotePageEditor), findsNothing);
      expect(indicator(t), '1 / 5');
      // 1200x2000 ekran: 1. sayfa + 2. sayfanın bir kısmı görünür, +1 pay = 3 canlı katman (5'in hepsi değil).
      expect(find.byKey(const Key('note-page-ink')), findsNWidgets(3));
      expect(find.byKey(const Key('note-flow-add')), findsOneWidget);
    });

    testWidgets('kalem görünen sayfaya çizer; dikey kaydırınca gösterge güncellenir', (t) async {
      final nb = await setup(t);
      late List<InkNotePageRecord> pg;
      await t.runAsync(() async => pg = await repo.pages(nb));
      await mount(t, nb);
      final r = t.getRect(find.byKey(const Key('note-page-ink')).first);
      final g = await t.startGesture(r.center, kind: PointerDeviceKind.stylus);
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(r.center + Offset(i * 20.0, i * 10.0));
      }
      await g.up();
      await t.pump();
      // Kayıt kuyruğu sahte saatteki zamanlayıcıyı da bekler: runAsync içinde flush takılır,
      // bu yüzden iki saat dönüşümlü ilerletilir.
      await wait(t, 10);
      late List<InkStroke> rows;
      await t.runAsync(() async {
        rows = await strokes.forPage(NotePageOwner(pg[0].id, pg[0].pageNo), attemptNo: 0, layer: 0, noQuestion: true);
      });
      expect(rows, hasLength(1));

      // Parmakla yukarı kaydır: 2. sayfa görünür olur.
      await t.dragFrom(const Offset(600, 1500), const Offset(0, -1400));
      await wait(t, 12);
      expect(indicator(t), '2 / 3');
    });

    testWidgets('"Yeni sayfa" kartı geçerli sayfanın altına ekler; kaydırma yerinde kalır (G1b)', (t) async {
      final nb = await setup(t, pages: 2);
      await mount(t, nb);
      final st = t.state<NoteFlowViewState>(find.byType(NoteFlowView));
      st.scrollToPage(st.pages.last.id, animate: false);
      await wait(t);
      final before = st.viewMatrix.clone();
      await t.tap(find.byKey(const Key('note-flow-add')));
      await wait(t, 14);
      expect(st.pages, hasLength(3));
      expect(st.viewMatrix, before, reason: 'akış eklenen sayfaya zıplamaz');
      expect(indicator(t), '2 / 3');
    });

    testWidgets('G1b: araya sayfa ekle, kaydır, yakınlaştır, çiz: eski çizgiler yerinde, yeni sayfa çizilebilir', (t) async {
      final nb = await setup(t, pages: 2);
      late List<InkNotePageRecord> pg;
      await t.runAsync(() async {
        pg = await repo.pages(nb);
        await repo.setPageTemplate(pg[0].id, PageTemplate.grid);
        pg = await repo.pages(nb);
      });
      await mount(t, nb);
      final st = t.state<NoteFlowViewState>(find.byType(NoteFlowView));
      Future<void> draw(Offset from) async {
        final g = await t.startGesture(from, kind: PointerDeviceKind.stylus);
        for (var i = 1; i <= 6; i++) {
          await g.moveTo(from + Offset(i * 20.0, i * 8.0));
        }
        await g.up();
        await t.pump();
        await wait(t, 10);
      }

      Future<List<InkStroke>> rowsOf(InkNotePageRecord p) async {
        late List<InkStroke> r;
        await t.runAsync(() async {
          r = await strokes.forPage(NotePageOwner(p.id, p.pageNo), attemptNo: 0, layer: 0, noQuestion: true);
        });
        return r;
      }

      // 1. sayfaya çiz; 1. sayfa görünürken "+ sayfa" (geçerli sayfanın altına).
      await draw(t.getRect(find.byKey(const Key('note-page-ink')).first).center);
      final first = (await rowsOf(pg[0])).single;
      final before = st.viewMatrix.clone();
      await t.tap(find.byKey(const Key('note-page-add-top')));
      await wait(t, 14);
      late List<InkNotePageRecord> now;
      await t.runAsync(() async => now = await repo.pages(nb));
      expect(now.map((p) => p.id).toList(), [pg[0].id, now[1].id, pg[1].id], reason: 'altına eklenir');
      expect(now[1].template, pg[0].template, reason: 'aynı şablon');
      expect((now[1].width, now[1].height), (pg[0].width, pg[0].height), reason: 'aynı boyut');
      expect(st.viewMatrix, before, reason: 'kaydırma yerinde kalır');
      expect(indicator(t), '1 / 3');

      // Yeni sayfaya kaydır, yakınlaştır ve çiz.
      st.scrollToPage(now[1].id, animate: false);
      await wait(t);
      st.zoomTo(2);
      await wait(t);
      await draw(const Offset(500, 700));
      expect(await rowsOf(now[1]), hasLength(1), reason: 'yeni sayfa hemen çizilebilir');
      // Eski çizgi aynı sayfada ve aynı koordinatlarda.
      final again = (await rowsOf(pg[0])).single;
      expect(again.id, first.id);
      expect(again.points, first.points);
      expect(await rowsOf(pg[1]), isEmpty);
    });

    testWidgets('menü "Sona sayfa ekle" akışta gerçekten sona ekler ve oraya kayar', (t) async {
      final nb = await setup(t, pages: 3);
      await mount(t, nb);
      await t.tap(find.byKey(const Key('note-page-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('note-page-add')));
      await wait(t, 14);
      late List<InkNotePageRecord> now;
      await t.runAsync(() async => now = await repo.pages(nb));
      expect(now, hasLength(4));
      expect(indicator(t), '4 / 4');
    });

    testWidgets('görünüm anahtarı: tek sayfa ve kalıcılık', (t) async {
      final nb = await setup(t, pages: 2);
      await mount(t, nb);
      await t.tap(find.byKey(const Key('note-view-toggle')));
      await wait(t);
      expect(find.byType(NotePageEditor), findsOneWidget);
      expect(find.byKey(const Key('note-flow-content')), findsNothing);
      late NoteViewMode saved;
      await t.runAsync(() async => saved = await NoteViewModeStore(db).load());
      expect(saved, NoteViewMode.single);
      // Yeniden açılınca tek sayfa; anahtarla akışa dönülür.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      await mount(t, nb);
      expect(find.byType(NotePageEditor), findsOneWidget);
      await t.tap(find.byKey(const Key('note-view-toggle')));
      await wait(t);
      expect(find.byKey(const Key('note-flow-content')), findsOneWidget);
    });

    testWidgets('son sayfanın alt %15inde yazınca öneri çipi çıkar; dokununca sayfa eklenir', (t) async {
      final nb = await setup(t, pages: 1);
      await mount(t, nb);
      expect(find.byKey(const Key('note-flow-suggest')), findsNothing);
      final r = t.getRect(find.byKey(const Key('note-page-ink')).first);
      final start = Offset(r.center.dx, r.top + r.height * 0.92);
      // Yuva/alt bölge ekranda kalsın diye sayfayı yukarı al.
      final st = t.state<NoteFlowViewState>(find.byType(NoteFlowView));
      st.scrollToPage(st.pages.first.id, animate: false);
      await t.pump();
      expect(start.dy, lessThan(2000));
      final g = await t.startGesture(start, kind: PointerDeviceKind.stylus);
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(start + Offset(i * 15.0, 0));
      }
      await g.up();
      await wait(t, 2);
      expect(find.byKey(const Key('note-flow-suggest')), findsOneWidget);
      await t.tap(find.byKey(const Key('note-flow-suggest')));
      await wait(t, 12);
      // G1b: sayfa eklenir ama akış zıplamaz (görünen sayfa 1 kalır).
      expect(indicator(t), '1 / 2');
      expect(st.pages, hasLength(2));
      expect(find.byKey(const Key('note-flow-suggest')), findsNothing);
    });
  });
}
