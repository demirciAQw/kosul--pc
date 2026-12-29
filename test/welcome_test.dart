import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/app_shell.dart';
import 'package:kocum/app/router.dart';
import 'package:kocum/app/routes.dart';
import 'package:kocum/app/widgets/home_logo_button.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/nobet/nobet_providers.dart';
import 'package:kocum/features/welcome/welcome_providers.dart';
import 'package:kocum/features/welcome/welcome_screen.dart';

Future<(AppDatabase, ProviderContainer)> _setup(WidgetTester tester, {bool android = false}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final container = ProviderContainer(overrides: [appDatabaseProvider.overrideWithValue(db), if (android) nobetAktifProvider.overrideWithValue(true)]);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.runAsync(db.close);
  });
  return (db, container);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('ilk açılışta hoş geldin ekranı; Geç anlaşma sayfasına gider, cevaptan sonra bir daha çıkmaz', (tester) async {
    final (db, c) = await _setup(tester, android: true);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: WelcomeGate(child: Text('ANA UYGULAMA'))),
    ));
    await _settle(tester);
    expect(find.text('Koçum\'a hoş geldin'), findsOneWidget);
    expect(find.text('ANA UYGULAMA'), findsNothing);

    await tester.tap(find.byKey(const Key('welcome-skip')));
    await _settle(tester);
    expect(find.text('ANA UYGULAMA'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('anlasma-hayir')));
    await tester.tap(find.byKey(const Key('anlasma-hayir')));
    await _settle(tester);
    await _settle(tester);
    expect(find.text('ANA UYGULAMA'), findsOneWidget);
    expect((await tester.runAsync(() => c.read(nobetAyariProvider.future)))!.acik, isFalse);
    final row = await tester.runAsync(
        () => (db.select(db.appMeta)..where((m) => m.metaKey.equals('app.welcome_seen'))).getSingle());
    expect(row!.metaValue, '1');
  });

  testWidgets('İleri ile sayfalar gezilir, son sayfada el sıkışılır ve nöbet açılır', (tester) async {
    final (db, c) = await _setup(tester);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: WelcomeGate(child: Text('ANA UYGULAMA'))),
    ));
    await _settle(tester);
    for (var i = 0; i < 4; i++) {
      expect(find.text('İleri'), findsOneWidget);
      await tester.tap(find.byKey(const Key('welcome-next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Geç'), findsNothing);
    expect(find.text('El sıkışmak için telefonu salla.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('el-sikisma-dokun')));
    await tester.tap(find.byKey(const Key('el-sikisma-dokun')));
    await tester.pump();
    expect(find.text('Anlaştık.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await _settle(tester);
    await _settle(tester);
    expect(find.text('ANA UYGULAMA'), findsOneWidget);
    expect((await tester.runAsync(() => c.read(nobetAyariProvider.future)))!.acik, isTrue);
    final a = await tester.runAsync(() => db.select(db.kocAnlasmalar).getSingle());
    expect((a!.id, a.durum), ('anlasma-ilk', 'gecerli'));
  });

  testWidgets('görüldüyse hoş geldin ekranı çıkmaz; ayardan sıfırlanınca yine çıkar', (tester) async {
    final (db, c) = await _setup(tester);
    await tester.runAsync(() => WelcomeRepository(db).set(true));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: WelcomeGate(child: Text('ANA UYGULAMA'))),
    ));
    await _settle(tester);
    expect(find.text('ANA UYGULAMA'), findsOneWidget);

    await tester.runAsync(() => c.read(welcomeSeenProvider.notifier).reset());
    await _settle(tester);
    expect(find.text('Koçum\'a hoş geldin'), findsOneWidget);
  });

  testWidgets('eski yedekten sonra (hoş geldin görülmüş, anlaşma yok) yalnız anlaşma sorulur', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final c = ProviderContainer(overrides: [appDatabaseProvider.overrideWithValue(db), nobetAktifProvider.overrideWithValue(true)]);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.runAsync(db.close);
    });
    await tester.runAsync(() => WelcomeRepository(db).set(true));
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: WelcomeGate(child: Text('ANA UYGULAMA')))));
    await _settle(tester);
    await _settle(tester);
    expect(find.text('Koçunla anlaş'), findsOneWidget);
    expect(find.text('Koçum\'a hoş geldin'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('anlasma-hayir')));
    await tester.tap(find.byKey(const Key('anlasma-hayir')));
    await _settle(tester);
    expect(find.text('ANA UYGULAMA'), findsOneWidget);
  });

  testWidgets('alt çubukta 5 sekme: Bugün, Koç, Defter, Kitaplar, Deneme; logo Bugün\'e döner', (tester) async {
    final (_, c) = await _setup(tester);
    Widget page(String name) => Scaffold(
          appBar: AppBar(leading: const HomeLogoButton(), leadingWidth: HomeLogoButton.width, title: Text(name)),
          body: Text('sayfa-$name'),
        );
    final router = GoRouter(routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          for (final p in ['/', '/koc', '/notebook', '/books', '/mock'])
            StatefulShellBranch(routes: [GoRoute(path: p, builder: (_, _) => page(p))]),
        ],
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(routerConfig: router),
    ));
    await _settle(tester);

    expect(find.byType(NavigationDestination), findsNWidgets(5));
    for (final l in ['Bugün', 'Koç', 'Defter', 'Kitaplar', 'Deneme']) {
      expect(find.text(l), findsOneWidget);
    }
    for (final l in ['Anlık', 'Analiz', 'Araçlar']) {
      expect(find.text(l), findsNothing);
    }
    expect(find.text('sayfa-/'), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);

    await tester.tap(find.text('Deneme'));
    await _settle(tester);
    expect(find.text('sayfa-/mock'), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 4);

    await tester.tap(find.byKey(const Key('home-logo')));
    await _settle(tester);
    expect(find.text('sayfa-/'), findsOneWidget);
  });

  GoRouter kucukYonlendirici() {
    Widget sayfa(String ad) => Scaffold(appBar: AppBar(title: Text(ad)), body: Text('sayfa-$ad'));
    final r = GoRouter(routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => shell,
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => sayfa('ana'))]),
        ],
      ),
      GoRoute(path: AppRoutes.nobet, builder: (_, _) => sayfa('nobet')),
    ]);
    addTearDown(r.dispose);
    return r;
  }

  testWidgets('ana ekran kurulmadan açılan alt sayfada da geri oku vardır ve ana ekrana döner', (tester) async {
    final router = kucukYonlendirici();
    altSayfaAc(router, AppRoutes.nobet);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('sayfa-nobet'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('sayfa-ana'), findsOneWidget);
    expect(find.text('sayfa-nobet'), findsNothing);

    // Ana ekran kuruluyken de aynı; telefonun geri hareketi de ana ekrana döner.
    altSayfaAc(router, AppRoutes.nobet);
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('sayfa-ana'), findsOneWidget);
  });

  testWidgets('anlaşmadan sonra açılan izin sayfasından ana ekrana dönülür', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final router = kucukYonlendirici();
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      nobetAktifProvider.overrideWithValue(true),
      routerProvider.overrideWithValue(router),
    ]);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.runAsync(db.close);
    });
    await tester.runAsync(() => WelcomeRepository(db).set(true));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(routerConfig: router, builder: (_, child) => WelcomeGate(child: child ?? const SizedBox.shrink())),
    ));
    await _settle(tester);
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const Key('el-sikisma-dokun')));
    await tester.tap(find.byKey(const Key('el-sikisma-dokun')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 4; i++) {
      await _settle(tester);
    }
    expect(find.text('sayfa-nobet'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('sayfa-ana'), findsOneWidget);
  });
}
