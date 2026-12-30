import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/ses/dikte.dart';
import 'package:kocum/features/ses/presentation/dikte_dugmesi.dart';
import 'package:kocum/features/ses/ses_motoru.dart';

import 'ses_yardimci.dart';

void main() {
  test('parça parça konuşma tek metin olur; iki sessizlikten sonra kapanır', () async {
    final ses = SahteSes();
    final c = ProviderContainer(overrides: [sesMotoruProvider.overrideWithValue(ses)]);
    addTearDown(c.dispose);
    final d = c.read(dikteProvider.notifier);
    var metin = '';
    await d.basla('alan', (m) => metin = m);
    ses.olay(const SesKismi('bugün'));
    expect(metin, 'bugün');
    ses.olay(const SesSon('bugün türev'));
    ses.olay(const SesKismi('çözdüm'));
    expect(metin, 'bugün türev çözdüm');
    ses.olay(const SesSon('çözdüm bitti'));
    expect(ses.dinleme, 3);
    ses.olay(const SesHata(SesHatasi.bos));
    expect(ses.dinleme, 4, reason: 'düşünme payı');
    ses.olay(const SesHata(SesHatasi.bos));
    await pumpEventQueue();
    expect(c.read(dikteProvider).sahip, isNull);
    expect(c.read(dikteProvider).hata, isNull);
    expect(metin, 'bugün türev çözdüm bitti');
  });

  test('durdurunca son söz de yazılır; hata söylenir, yazılan kalır', () async {
    final ses = SahteSes();
    final c = ProviderContainer(overrides: [sesMotoruProvider.overrideWithValue(ses)]);
    addTearDown(c.dispose);
    final d = c.read(dikteProvider.notifier);
    var metin = '';
    await d.basla('alan', (m) => metin = m);
    await d.bitir();
    expect(ses.cagrilar.last, 'bitir');
    ses.olay(const SesSon('son söz'));
    await pumpEventQueue();
    expect((metin, c.read(dikteProvider).sahip), ('son söz', null));
    await d.basla('alan', (m) => metin = m);
    ses.olay(const SesHata(SesHatasi.ag));
    await pumpEventQueue();
    expect((metin, c.read(dikteProvider).hata), ('son söz', SesHatasi.ag));
  });

  testWidgets('düğme: önce anlatılır, sonra izin istenir; söylenen yazının ardına eklenir, gönderilmez', (t) async {
    final ses = SahteSes()..izin = false;
    final alan = TextEditingController(text: 'Hocam');
    addTearDown(alan.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [sesMotoruProvider.overrideWithValue(ses), sesAktifProvider.overrideWithValue(true)],
      child: MaterialApp(home: Scaffold(body: Row(children: [Expanded(child: TextField(controller: alan)), DikteDugmesi(alan: alan)]))),
    ));
    await t.tap(find.byTooltip('Sesle yaz'));
    await t.pumpAndSettle();
    expect(find.textContaining('(Google)'), findsOneWidget);
    expect(find.textContaining('Koçum sesini kaydetmez'), findsOneWidget);
    expect(ses.cagrilar, isEmpty, reason: 'izin penceresi açıklamadan sonra');
    await t.tap(find.byKey(const Key('ses-izin-devam')));
    await t.pumpAndSettle();
    expect(ses.cagrilar, containsAllInOrder(['izin', 'dinle']));
    ses.olay(const SesKismi('türevi anlamadım'));
    await t.pump();
    expect(alan.text, 'Hocam türevi anlamadım');
    await t.tap(find.byTooltip('Dinlemeyi bitir'));
    ses.olay(const SesSon('türevi anlamadım'));
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(find.byTooltip('Sesle yaz'), findsOneWidget);
  });

  testWidgets('izin verilmezse dinlemez ve ayarı gösterir; ses tanıma yoksa söyler', (t) async {
    final ses = SahteSes()
      ..izin = false
      ..izinVerilir = false;
    await t.pumpWidget(ProviderScope(
      overrides: [sesMotoruProvider.overrideWithValue(ses), sesAktifProvider.overrideWithValue(true)],
      child: MaterialApp(home: Scaffold(body: DikteDugmesi(soz: (_) {}))),
    ));
    await t.tap(find.byTooltip('Sesle yaz'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ses-izin-devam')));
    await t.pumpAndSettle();
    expect(find.text('Ayarlar'), findsOneWidget);
    expect(ses.dinleme, 0);
    ses.tanima = false;
    await t.tap(find.byTooltip('Sesle yaz'));
    await t.pumpAndSettle(const Duration(seconds: 5));
    expect(ses.dinleme, 0);
  });
}
