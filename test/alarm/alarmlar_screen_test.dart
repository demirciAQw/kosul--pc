import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/alarm/alarm_providers.dart';
import 'package:kocum/features/alarm/alarm_servisi.dart';
import 'package:kocum/features/alarm/data/alarm_deposu.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';
import 'package:kocum/features/alarm/presentation/alarmlar_screen.dart';

final _simdi = DateTime(2026, 11, 30, 8);

class _Servis extends AlarmServisi {
  List<AlarmCalisi> kurulan = const [];
  @override
  Future<int> kur(List<AlarmCalisi> calislar, AlarmAyarlari a) async {
    kurulan = calislar;
    return calislar.length;
  }
}

void main() {
  testWidgets('baştan iki alarm: Ders ve Uyanma, sesleri yok; uyanma açılınca sessizliği söylenir; yenisi eklenir', (t) async {
    t.view.physicalSize = const Size(1080, 3200);
    t.view.padding = t.view.viewPadding = const FakeViewPadding(bottom: 144); // üç düğmeli gezinme çubuğu
    addTearDown(t.view.reset);
    late AppDatabase db;
    await t.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });
    addTearDown(db.close);
    final servis = _Servis();
    Future<void> otur() async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    await t.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _simdi),
        alarmAktifProvider.overrideWithValue(true),
        alarmServisiProvider.overrideWithValue(servis),
      ],
      child: const MaterialApp(home: AlarmlarScreen()),
    ));
    await otur();
    expect(find.text('Ders alarmı'), findsOneWidget);
    expect(find.text('Uyanma alarmı'), findsOneWidget);
    expect(find.textContaining('Ses yok: titrer, flaş yakar'), findsNWidgets(2));
    expect(find.byKey(const Key('sessiz-uyari')), findsNothing);

    await t.tap(find.descendant(of: find.byKey(const ValueKey('alarm-$uyanmaAlarmId')), matching: find.byType(Switch)));
    await otur();
    expect(find.byKey(const Key('sessiz-uyari')), findsOneWidget);
    expect(servis.kurulan.first.zaman, DateTime(2026, 12, 1, 7));

    await t.tap(find.byKey(const Key('alarm-ekle')));
    await otur();
    expect(t.getBottomLeft(find.byKey(const Key('alarm-kaydet'))).dy, lessThanOrEqualTo((3200 - 144) / t.view.devicePixelRatio), reason: 'düğme gezinme çubuğunun altında kalmaz');
    await t.tap(find.text('Diğer'));
    await t.enterText(find.byType(TextField), 'İlaç');
    await t.tap(find.byKey(const Key('alarm-kaydet')));
    await otur();
    expect(find.text('İlaç'), findsOneWidget);
    late List<Alarm> l;
    await t.runAsync(() async => l = await AlarmDeposu(db).hepsi());
    expect([for (final a in l) (a.tur, a.durum)], containsAll([(AlarmTuru.uyanma, AlarmDurumu.acik), (AlarmTuru.diger, AlarmDurumu.acik)]));
    await t.pumpWidget(const SizedBox());
    await otur(); // sorgu akışları sahte saatte kapanır; beklenmezse veritabanı kapanamaz
  });
}
