import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart' show GosterilenSorular;
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_kesif_screen.dart';

void main() {
  testWidgets('keşif: üstte sorular, altta koçun paneli; dokunma ve koçun seçimi aynı soruyu gösterir', (t) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    late AppDatabase db;
    await t.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      for (final (i, konu) in ['Gazlar', 'Çözünürlük', 'Asit baz'].indexed) {
        await db.into(db.questionCards).insert(QuestionCardsCompanion.insert(
            id: 'q$i', status: 'wrong', origin: 'independent', sourceName: 'Föy', subject: 'AYT Kimya', difficulty: 5, createdAt: DateTime(2026, 12, 20 + i), searchText: '', topicText: Value(konu)));
      }
    });
    addTearDown(() => db.close());
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 27, 18)),
      kocSohbetBakimiProvider.overrideWithValue(null),
    ]);
    Future<void> bekle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }

    c.read(kocKesifProvider.notifier).goster(const GosterilenSorular(idler: ['q0', 'q1', 'q2'], baslik: 'Kimya yanlışların'));
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: KocKesifScreen())));
    await bekle();
    expect(find.text('Kimya yanlışların'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.textContaining('Gazlar', findRichText: true), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // Öğrenci dokununca koça "bu soru" o soru olur.
    await t.tap(find.byKey(const Key('kesif-kucuk-q2')));
    await bekle();
    expect(c.read(kocKesifProvider)!.sec, 'q2');
    expect(find.text('3 / 3'), findsOneWidget);
    // Elle kaydırınca da.
    await t.drag(find.byKey(const Key('kesif-sayfalar')), const Offset(350, 0));
    await bekle();
    expect(c.read(kocKesifProvider)!.sec, 'q1');
    // Koç listeyi daraltıp bir soruyu öne çıkarınca ekran ona geçer.
    c.read(kocKesifProvider.notifier).goster(const GosterilenSorular(idler: ['q1', 'q0'], sec: 'q0'));
    await bekle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.textContaining('Gazlar', findRichText: true), findsOneWidget);
    // Hazır soru yazı alanına düşer, kendiliğinden gönderilmez.
    await t.tap(find.text('Bu soruda nerede yanlış yaptım?'));
    await bekle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Bu soruda nerede yanlış yaptım?');
    expect(await t.runAsync(() => db.select(db.kocSohbet).get()), isEmpty);

    await t.pumpWidget(const SizedBox());
    await bekle();
    expect(c.read(kocKesifProvider), isNull);
    c.dispose();
    await bekle();
  });
}
