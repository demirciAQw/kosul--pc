import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/dashboard/presentation/topic_type_section.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/domain/koc_gizli.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/question_bank/question_bank_providers.dart';
import 'dart:async';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kocum/features/question_bank/data/solved_question_repository.dart';
import 'package:kocum/features/question_bank/domain/learning_progress.dart';

final _t = DateTime(2026, 11, 1, 10);

AppDatabase? _db;

/// Drift akış zamanlayıcıları bitsin diye ağacı test bitmeden söker.
Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(milliseconds: 10));
}

Future<void> _pump(WidgetTester t, Future<void> Function(AppDatabase db) seed, {List<Override> overrides = const []}) async {
  t.view.physicalSize = const Size(900, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  late AppDatabase db;
  await t.runAsync(() async {
    db = AppDatabase(NativeDatabase.memory());
    _db = db;
    await db.customSelect('SELECT 1').get();
    await seed(db);
  });
  await t.pumpWidget(ProviderScope(
    overrides: [appDatabaseProvider.overrideWithValue(db), ...overrides],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TopicTypeSection()))),
  ));
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _add(AppDatabase db, int i, bool ok, String? topic, {String? qid, String? type = 'paragraf'}) =>
    SolvedQuestionRepository(db).add(
      pdfDocumentId: 'd',
      pdfPage: i,
      result: ok ? AttemptResult.correct : AttemptResult.wrong,
      solvedAt: _t.add(Duration(days: i)),
      topicKey: topic,
      types: {if (type != null) type},
      questionId: qid,
    );

void main() {
  tearDown(() async => _db?.close());

  testWidgets('boşken açıklama; tablo yok', (t) async {
    await _pump(t, (_) async {});
    expect(find.text('Konu × soru türü'), findsOneWidget);
    expect(find.textContaining('Henüz konulu çözülmüş soru yok'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    await _done(t);
  });

  testWidgets('hücre yüzde + yön; az veri hücresinde yorum yok; "Nasıl hesaplanıyor?" açılır', (t) async {
    await _pump(t, (db) async {
      for (var i = 0; i < 3; i++) {
        await _add(db, i, false, 'txt:Matematik:türev');
      }
      for (var i = 3; i < 6; i++) {
        await _add(db, i, true, 'txt:Matematik:türev');
      }
      await _add(db, 7, true, 'txt:Matematik:limit', type: 'şekil');
    });
    expect(find.text('Türev'), findsOneWidget);
    expect(find.text('%50 ↑'), findsOneWidget);
    expect(find.text('Limit'), findsOneWidget);
    expect(find.text('az veri'), findsWidgets);
    expect(find.textContaining('%100'), findsNothing);
    await t.tap(find.byTooltip('Nasıl hesaplanıyor?'));
    await t.pumpAndSettle();
    expect(find.textContaining('ilk yarısı ile son yarısının'), findsOneWidget);
    await t.tap(find.text('Tamam'));
    await t.pumpAndSettle();
    await _done(t);
  });

  testWidgets('gizli karta ait satır tabloda hiçbir yerde görünmez (konu, sütun, toplam)', (t) async {
    await _pump(t, (db) async {
      for (var i = 0; i < 4; i++) {
        await _add(db, i, true, 'txt:Matematik:türev');
      }
      for (var i = 0; i < 5; i++) {
        await _add(db, 10 + i, false, 'txt:Fizik:gizlikonu', qid: 'gizli-kart', type: 'gizlitür');
      }
      // gizli kartın bir satırı görünür konuya da yazılmış: toplam 4 kalmalı
      await _add(db, 20, false, 'txt:Matematik:türev', qid: 'gizli-kart');
      await KocGizliDeposu(db).ekle('question_cards', 'gizli-kart');
    });
    expect(find.text('Türev'), findsOneWidget);
    expect(find.textContaining('Gizlikonu', findRichText: true), findsNothing);
    expect(find.text('gizlitür'), findsNothing);
    expect(find.text('%100 · 4'), findsOneWidget);
    expect(find.text('6 gizli soru bu tabloda yok.'), findsOneWidget);
    await _done(t);
  });

  testWidgets('tablo görünürken yeni işaretleme hücreyi günceller', (t) async {
    await _pump(t, (db) async {
      for (var i = 0; i < 3; i++) {
        await _add(db, i, true, 'txt:Matematik:türev');
      }
    });
    expect(find.text('%100'), findsOneWidget);
    await t.runAsync(() => _add(_db!, 10, false, 'txt:Matematik:türev'));
    await _settle(t);
    expect(find.text('%100'), findsNothing);
    expect(find.text('%75'), findsOneWidget);
    await _done(t);
  });

  testWidgets('gizli akış değer yaymazsa tablo kurulmaz (fail-closed), not yok', (t) async {
    await _pump(
      t,
      (db) async {
        for (var i = 0; i < 4; i++) {
          await _add(db, i, true, 'txt:Matematik:türev');
        }
      },
      overrides: [kocGizliProvider.overrideWith((ref) => Completer<GizliKume>().future.asStream())],
    );
    expect(find.byType(DataTable), findsNothing);
    expect(find.text('Türev'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('gizli soru'), findsNothing);
    await _done(t);
  });

  testWidgets('isolate yolu (eşik 0) aynı tabloyu kurar', (t) async {
    await _pump(
      t,
      (db) async {
        for (var i = 0; i < 4; i++) {
          await _add(db, i, true, 'txt:Matematik:türev');
        }
        await _add(db, 9, false, null);
      },
      overrides: [progressIsolateThresholdProvider.overrideWithValue(0)],
    );
    expect(find.text('Türev'), findsOneWidget);
    expect(find.text('%100 · 4'), findsOneWidget);
    expect(find.text('1 soru konusu olmadığı için tabloda yok.'), findsOneWidget);
    await _done(t);
  });

  testWidgets('tür yoksa bölüm "Konu doğruluğu"; 30 satır sınırı ve "Tümünü göster"', (t) async {
    await _pump(t, (db) async {
      for (var k = 0; k < 32; k++) {
        for (var i = 0; i < 3; i++) {
          await _add(db, k * 3 + i, true, 'txt:Matematik:konu${k.toString().padLeft(2, '0')}', type: null);
        }
      }
    });
    expect(find.text('Konu doğruluğu'), findsOneWidget);
    expect(find.text('Konu × soru türü'), findsNothing);
    expect(find.text('Tür belirtilmemiş'), findsOneWidget);
    expect(find.textContaining('Tümünü göster'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && RegExp(r'^Konu\d\d$').hasMatch(w.data ?? '')), findsNWidgets(30));
    await t.ensureVisible(find.textContaining('Tümünü göster'));
    await t.pump();
    await t.tap(find.textContaining('Tümünü göster'));
    await t.pump();
    expect(find.byWidgetPredicate((w) => w is Text && RegExp(r'^Konu\d\d$').hasMatch(w.data ?? '')), findsNWidgets(32));
    await _done(t);
  });
}
