import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/dashboard/presentation/ai_report_sheet.dart';
import 'package:kocum/features/koc/domain/koc_gizli.dart';
import 'package:kocum/features/koc/koc_providers.dart';

void main() {
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    final sec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.customStatement(
      "INSERT INTO question_cards (id, status, origin, source_name, subject, difficulty, is_starred, search_text, created_at, topic_text, note) "
      "VALUES ('q1','wrong','independent','K','TYT Matematik',5,0,'gorunur',?, 'GORUNUR-KONU', 'GORUNUR-NOT'), "
      "('q2','wrong','independent','K','TYT Matematik',5,0,'gizli',?, 'GIZLI-KONU-XYZ', 'GIZLI-NOT-XYZ')",
      [sec, sec],
    );
    await db.customStatement("INSERT INTO koc_gizli (id, tablo, satir_id, created_at) VALUES ('question_cards:q2','question_cards','q2',1)");
  });
  tearDown(() async => db.close());

  Future<void> ac(WidgetTester t, {List<dynamic> ek = const []}) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore()),
        ...ek,
      ],
      child: MaterialApp(
        home: Consumer(builder: (c, ref, _) => Scaffold(body: ElevatedButton(onPressed: () => showAiReportSheet(c), child: const Text('aç')))),
      ),
    ));
    await t.tap(find.text('aç'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> kapat(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('gizli liste yüklenmediyse rapor KURULMAZ: iletisi var, düğmeler kapalı', (t) async {
    final hic = StreamController<GizliKume>();
    addTearDown(hic.close);
    await ac(t, ek: [kocGizliProvider.overrideWith((ref) => hic.stream)]);
    expect(find.textContaining('Gizli liste yükleniyor'), findsOneWidget);
    expect(t.widget<OutlinedButton>(find.byWidgetPredicate((w) => w is OutlinedButton)).onPressed, isNull);
    expect(t.widget<ButtonStyleButton>(find.byKey(const Key('claude-send'))).onPressed, isNull);
    await kapat(t);
  });

  testWidgets('sayfa açılır açılmaz kopyalanan rapor metninde gizli soru YOK', (t) async {
    String? pano;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') pano = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await ac(t);
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await t.pump();
    }
    expect(find.textContaining('Gizli liste yükleniyor'), findsNothing);
    await t.tap(find.text('Metni kopyala'));
    await t.pump();
    expect(pano, isNotNull);
    expect(pano!, contains('GORUNUR-NOT'));
    expect(pano!.toLowerCase(), isNot(contains('gizli-konu-xyz')));
    expect(pano!.toLowerCase(), isNot(contains('gizli-not-xyz')));
    await kapat(t);
  });
}
