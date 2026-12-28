import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/nobet/presentation/el_sikisma.dart';

const _kanal = MethodChannel('kocum/nobet');

void main() {
  late List<MethodCall> cagrilar;
  var titresim = 'acik';

  Future<void> kur(WidgetTester t, VoidCallback kabul) async {
    cagrilar = [];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_kanal, (c) async {
      cagrilar.add(c);
      if (c.method == 'titresim') return titresim;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_kanal, null));
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: Center(child: ElSikisma(metin: 'Haftada 200 soru', kabul: kabul))))));
    await t.pump();
  }

  ElSikismaCizimi cizim(WidgetTester t) => t.widget<CustomPaint>(find.byKey(const Key('el-sikisma-cizim'))).painter! as ElSikismaCizimi;

  Future<void> hareket(WidgetTester t, double g, double oran) =>
      t.binding.defaultBinaryMessenger.handlePlatformMessage('kocum/nobet', const StandardMethodCodec().encodeMethodCall(MethodCall('hareket', {'g': g, 'oran': oran})), (_) {});

  testWidgets('telefon sallandıkça eller aynı yöne gider, durunca ortaya döner', (t) async {
    var n = 0;
    await kur(t, () => n++);
    expect(cizim(t).yer.value, 0);
    await hareket(t, 1.6, 0.2);
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(cizim(t).yer.value, greaterThan(0.1));
    expect(cizim(t).oran.value, 0.2);
    for (var i = 0; i < 4; i++) {
      await hareket(t, -1.8, 0.4);
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(cizim(t).yer.value, lessThan(-0.1));
    // Hareket bitince saat durur (pumpAndSettle takılmaz).
    await t.pumpAndSettle();
    expect(cizim(t).yer.value, 0);
    expect(n, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('basılı tutunca titrer ve anlaşılır; erken bırakınca baştan', (t) async {
    var n = 0;
    await kur(t, () => n++);
    final yer = t.getCenter(find.byKey(const Key('el-sikisma-cizim')));
    var g = await t.startGesture(yer);
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    expect(cagrilar.where((c) => c.method == 'titret').last.arguments, {'acik': true, 'son': false});
    await g.up();
    await t.pumpAndSettle();
    expect((n, cizim(t).oran.value), (0, 0));
    expect(cagrilar.where((c) => c.method == 'titret').last.arguments, {'acik': false, 'son': false});

    g = await t.startGesture(yer);
    await t.pump();
    for (var i = 0; i < 110; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(n, 1);
    expect(find.text('Anlaştık.'), findsOneWidget);
    expect(cagrilar.where((c) => c.method == 'titret').last.arguments, {'acik': false, 'son': true});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('telefonun titreşimi kapalıysa söylenir, onay yine çalışır', (t) async {
    titresim = 'kapali';
    addTearDown(() => titresim = 'acik');
    var n = 0;
    await kur(t, () => n++);
    await t.pump();
    expect(find.textContaining('titreşimi ayarlardan kapalı'), findsOneWidget);
    await t.tap(find.byKey(const Key('el-sikisma-dokun')));
    await t.pumpAndSettle();
    expect(n, 1);
    await t.pumpWidget(const SizedBox());
  });
}
