import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/ink/data/ink_stroke_repository.dart';
import 'package:kocum/features/pdf/presentation/pdf_ink_input.dart';
import 'package:kocum/features/pdf/presentation/pdf_ink_session.dart';
import 'package:kocum/features/pdf/presentation/pdf_page_ink_layer.dart';

final _doc = 'c' * 64;

Future<PdfInkSession> _host(WidgetTester t, {bool allLayers = false, int layer = 0}) async {
  late AppDatabase db;
  late InkStrokeRepository repo;
  await t.runAsync(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    repo = InkStrokeRepository(db);
  });
  addTearDown(() => t.runAsync(db.close));
  final s = PdfInkSession(documentId: _doc, repository: repo, allLayers: allLayers, layer: layer);
  addTearDown(s.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PdfInkInput(
          session: s,
          stylusOnlyOverride: true,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: PdfPageInkLayer(session: s, page: 0, pageWidth: 612, pageHeight: 792),
            ),
          ),
        ),
      ),
    ),
  );
  return s;
}

/// Süren çizgi katmanının (kayıtlı çizgilerden ayrı) çizdiği yol var mı.
bool _liveDrew(WidgetTester t) {
  for (final e in find.byType(CustomPaint).evaluate()) {
    final w = e.widget as CustomPaint;
    if (w.painter.runtimeType.toString() != '_LivePainter') continue;
    final ro = e.renderObject!;
    var ok = false;
    try {
      expect(ro, paints..path());
      ok = true;
    } catch (_) {}
    if (ok) return true;
  }
  return false;
}

void main() {
  for (final c in [(false, 0), (true, 0), (true, 3)]) {
    testWidgets('PointerUp olmadan süren çizgi boyanır (allLayers=${c.$1}, katman=${c.$2})', (t) async {
      final s = await _host(t, allLayers: c.$1, layer: c.$2);
      final g = await t.startGesture(const Offset(100, 300), kind: PointerDeviceKind.stylus);
      await t.pump();
      for (var i = 1; i <= 5; i++) {
        await g.moveBy(const Offset(10, -10));
        await t.pump();
        expect(_liveDrew(t), isTrue, reason: 'hareket $i: kalem kalkmadan görünmeli');
      }
      expect(s.penActive, isTrue);
      // Süren çizgi etkin katman süzgecine takılmaz: oturumda henüz kayıtlı çizgi yok.
      expect(s.hasStrokes, isFalse);
      await g.up();
      await t.pump();
      expect(s.hasStrokes, isTrue);
      expect(_liveDrew(t), isFalse, reason: 'kalem kalkınca süren katman boşalır');
    });
  }
}
