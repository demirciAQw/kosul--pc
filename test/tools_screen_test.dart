import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/question_bank/data/question_card_repository_impl.dart';
import 'package:kocum/features/question_bank/data/solved_question_repository.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';
import 'package:kocum/features/question_bank/domain/pdf_box.dart';
import 'package:kocum/features/tools/presentation/tools_screen.dart';

final _t0 = DateTime(2026, 11, 1, 10);
const _key = 'txt:TYT Matematik:turev';

/// Araçlar ekranı: "Tüm veriyi gönder" paketinde "öğrenme" bölümü bulunur.
void main() {
  testWidgets('Claude paketinde öğrenilmiş / hâlâ sorunlu bölümü var', (t) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tmp = (await t.runAsync(() => Directory.systemTemp.createTemp('kocum_tools')))!;
    addTearDown(() => tmp.deleteSync(recursive: true));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'), (call) async => 'dev.fluttercommunity.plus/share/success');
    addTearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
      messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), null);
    });

    late AppDatabase db;
    await t.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      await DriftQuestionCardRepository(db).insert(QuestionCard(
        id: 'tb',
        status: QuestionStatus.wrong,
        origin: QuestionOrigin.independent,
        sourceName: 'kaynak',
        subject: 'TYT Matematik',
        topicText: 'Türev',
        difficulty: 5,
        createdAt: _t0,
        pdfDocumentId: 'd1',
        pdfPage: 0,
        pdfBox: const PdfBox(10, 20, 300, 400),
      ));
      final rows = SolvedQuestionRepository(db);
      Future<void> add(String res, int day, {String? qid}) => rows.add(
            pdfDocumentId: 'd1',
            pdfPage: 0,
            result: AttemptResult.values.byName(res),
            solvedAt: _t0.add(Duration(days: day)),
            topicKey: _key,
            questionId: qid,
          );
      await add('wrong', 0, qid: 'tb');
      for (var i = 1; i <= 3; i++) {
        await add('correct', i);
      }
    });
    addTearDown(() => t.runAsync(db.close));

    await t.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ToolsScreen()),
    ));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Tüm veriyi gönder'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 100));
    }
    final files = tmp.listSync().whereType<File>().where((f) => f.path.contains('Kocum_Claude_Paket')).toList();
    expect(files, hasLength(1));
    final md = await t.runAsync(() => files.single.readAsString());
    expect(md, contains('## Öğrenilmiş / hâlâ sorunlu'));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
