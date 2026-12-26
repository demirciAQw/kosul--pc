// Koç ekranının görüntülerini çizer (test değildir; elle çalıştırılır):
//   flutter test --update-goldens test/ekran/koc_ekran_goruntusu.dart
// Görüntüler `test/ekran/cikti/` altına yazılır, depoya girmez. Bütün veriler örnektir.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kocum/app/app_shell.dart';
import 'package:kocum/app/theme.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_dosya_deposu.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart';
import 'package:kocum/features/koc/data/koc_proje_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/presentation/koc_proje_screen.dart';
import 'package:kocum/features/koc/presentation/koc_screen.dart';
import 'package:kocum/features/question_bank/question_bank_providers.dart';

import '../koc/yazi_tipi.dart';

class _Tasiyici implements ClaudeTransport {
  final akis = StreamController<List<int>>();
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async =>
      ClaudeHttpResponse(status: 200, headers: const {}, body: akis.stream);
}

class _Medya implements MediaStorage {
  @override
  File resolve(String relativePath) => File('/yok/$relativePath');
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

final simdi = DateTime(2026, 12, 26, 21, 45);

void main() {
  setUpAll(yaziTipiYukle);

  Future<void> cek(String ad, {Size boyut = const Size(360, 760), bool koyu = false, String yol = '/koc', required Future<void> Function(WidgetTester t, ProviderContainer c, _Tasiyici tr) sahne}) async {
    testWidgets(ad, (t) async {
      final db = AppDatabase(NativeDatabase.memory());
      final tr = _Tasiyici();
      late ProviderContainer kap;
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
          await t.pump(const Duration(milliseconds: 400));
        }
      }

      await t.runAsync(() => _ornek(db));
      t.view.physicalSize = boyut * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final r = GoRouter(initialLocation: yol, routes: [
        StatefulShellRoute.indexedStack(builder: (_, _, s) => AppShell(shell: s), branches: [
          for (final p in ['/', '/koc', '/notebook', '/books', '/mock'])
            StatefulShellBranch(routes: [GoRoute(path: p, builder: (_, _) => p == '/koc' ? const KocScreen() : const SizedBox())]),
        ]),
        GoRoute(path: '/koc/proje/:id', builder: (_, s) => KocProjeScreen(id: s.pathParameters['id']!)),
      ]);
      await t.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-x'))),
          claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
          mediaStorageProvider.overrideWithValue(_Medya()),
          clockProvider.overrideWithValue(() => simdi),
          dueCountProvider.overrideWith((ref) => Stream.value(0)),
          kocSohbetBakimiProvider.overrideWithValue(null),
        ],
        child: Consumer(builder: (c, _, _) {
          kap = ProviderScope.containerOf(c);
          return MaterialApp.router(debugShowCheckedModeBanner: false, routerConfig: r, theme: koyu ? AppTheme.dark : AppTheme.light);
        }),
      ));
      await settle();
      await sahne(t, kap, tr);
      await settle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('cikti/$ad.png'));
      unawaited(tr.akis.close()); // dinlenmeyen akış kapanışını bitirmez: beklenmez
      await settle();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
      await t.runAsync(db.close);
    });
  }

  cek('1_sohbet_acik', sahne: (t, c, _) async {});
  cek('2_sohbet_koyu', koyu: true, sahne: (t, c, _) async => c.read(kocAktifKanalProvider.notifier).sec('k1'));
  cek('3_liste_acik', sahne: (t, c, _) async => t.tap(find.byKey(const Key('koc-kanal-sec'))));
  cek('4_bos_koyu', koyu: true, sahne: (t, c, _) async => c.read(kocAktifKanalProvider.notifier).sec(yeniKanal));
  cek('5_proje_acik', yol: '/koc/proje/p1', sahne: (t, c, _) async {});
  cek('6_ekle_koyu', koyu: true, sahne: (t, c, _) async => t.tap(find.byKey(const Key('koc-ek'))));
  cek('7_yaziyor_kucuk', boyut: const Size(320, 568), sahne: (t, c, tr) async {
    await t.enterText(find.byKey(const Key('koc-input')), 'Peki yarın hangi konudan başlasam?');
    await t.pump();
    await t.tap(find.byKey(const Key('koc-gonder')));
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    String ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';
    tr.akis.add(utf8.encode(ev('message_start', {'type': 'message_start', 'message': {'model': 'm'}}) +
        ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Yarın **elektrik** ile başla, çünkü son iki denemede en çok'}})));
  });
  cek('8_liste_koyu_kucuk', koyu: true, boyut: const Size(320, 568), sahne: (t, c, _) async => t.tap(find.byKey(const Key('koc-kanal-sec'))));
}

Future<void> _ornek(AppDatabase db) async {
  await KocAyarDeposu(db).bilgiGorulduYaz();
  await KocProjeDeposu(db, clock: () => simdi).ekle(ad: 'x');
  await db.delete(db.kocProjeler).go();
  await db.into(db.kocProjeler).insert(KocProjelerCompanion.insert(
      id: 'p1', ad: 'AYT Fizik', yonerge: const Value('Önce ipucu ver, çözümü ben isteyince yaz. Formülü nereden bulduğunu da söyle.'),
      dosyalar: const Value('["koc/a.docx","koc/b.xlsx","koc/c.pdf"]'), renk: const Value(1), createdAt: simdi, updatedAt: simdi));
  await db.into(db.kocProjeler).insert(KocProjelerCompanion.insert(id: 'p2', ad: 'Paragraf hızlandırma', renk: const Value(4), createdAt: simdi, updatedAt: simdi.subtract(const Duration(days: 1))));
  final dosya = KocDosyaDeposu(db, clock: () => simdi);
  await dosya.ekle(yol: 'koc/a.docx', ad: 'Elektrik formülleri.docx', boyut: 48000);
  await dosya.ekle(yol: 'koc/b.xlsx', ad: 'Deneme netleri.xlsx', boyut: 18000);
  await dosya.ekle(yol: 'koc/c.pdf', ad: 'Çıkmış sorular.pdf', boyut: 2400000);
  Future<void> kanal(String id, String ad, DateTime t, {String? proje, bool sabit = false}) => db.into(db.kocKanallar).insert(
      KocKanallarCompanion.insert(id: id, baslik: ad, createdAt: t, updatedAt: t, projeId: Value(proje), sabit: Value(sabit)));
  await kanal('k1', 'Zincir kuralı', DateTime(2026, 12, 26, 20, 14), sabit: true);
  await kanal('k2', 'Deneme analizi', DateTime(2026, 12, 26, 18, 2));
  await kanal('k3', 'Paragraf taktikleri', DateTime(2026, 12, 25, 22));
  await kanal('k4', 'Kimya: mol kavramı', DateTime(2026, 12, 22, 17));
  await kanal('k5', 'Coulomb soruları', DateTime(2026, 12, 24, 17), proje: 'p1');
  final s = KocSohbetDeposu(db);
  await s.ekle(rol: 'ogrenci', metin: 'Yarın denemem var, bugün hafif çalışacağım', zaman: DateTime(2026, 12, 25, 21, 10));
  await s.ekle(rol: 'koc', metin: 'Tamam, bu akşam yalnız formül tekrarı yeter. **23:30 gibi yat**, yarın sabah dinç ol.', kaynak: 'claude', zaman: DateTime(2026, 12, 25, 21, 11));
  await s.ekle(rol: 'koc', metin: 'Deneme nasıl geçti? Netlerini yazarsan birlikte bakalım.', kaynak: 'bildirim', zaman: DateTime(2026, 12, 26, 18));
  await s.ekle(rol: 'ogrenci', metin: 'Fena değildi, fizik kötü ama', zaman: DateTime(2026, 12, 26, 21, 40));
  await s.ekle(rol: 'koc', kaynak: 'claude', zaman: DateTime(2026, 12, 26, 21, 41), metin: 'Fiziğe birlikte bakalım. Son üç denemede:\n\n| Deneme | Net |\n|---|---|\n| 12 Aralık | 6,25 |\n| 19 Aralık | 7,5 |\n| 26 Aralık | **5** |\n\n'
      'Düşüş *elektrik* sorularından geliyor. Bu hafta:\n\n1. Pazar: elektrik alan konusu, 40 dk\n2. Salı: 20 soru, süre tutarak');
  await s.ekle(rol: 'koc', metin: '• Takvime Pazar 10:00 Fizik ekledim', kaynak: kocIslemKaynagi, zaman: DateTime(2026, 12, 26, 21, 42));
  await s.ekle(rol: 'ogrenci', metin: 'Bu dosyadaki 3. soruyu anlamadım', kanal: 'k1', ekler: ['koc/a.docx'], zaman: DateTime(2026, 12, 26, 20, 12));
  await s.ekle(rol: 'koc', kaynak: 'claude', kanal: 'k1', zaman: DateTime(2026, 12, 26, 20, 14), metin: '## 3. soru\nf(x) = (3x² + 1)⁵ fonksiyonunun türevi soruluyor.\n\n'
      '- Dıştaki fonksiyon: u⁵, türevi 5u⁴\n- İçteki fonksiyon: 3x² + 1, türevi 6x\n\n**f\'(x) = 30x(3x² + 1)⁴**\n\n> İpucu: önce dışı, sonra içi türet ve çarp.\n\nBenzerini sen dener misin: `(x³ + 2)⁴`');
  await s.ekle(rol: 'ogrenci', metin: 'Netlerim düşüyor mu?', kanal: 'k2', zaman: DateTime(2026, 12, 26, 18, 2));
  await s.ekle(rol: 'koc', metin: 'Önce soruyu oku, sonra paragrafı.', kaynak: 'claude', kanal: 'k3', zaman: DateTime(2026, 12, 25, 22));
  await s.ekle(rol: 'koc', metin: '1 mol, 6,02 · 10²³ tanedir.', kaynak: 'claude', kanal: 'k4', zaman: DateTime(2026, 12, 22, 17));
  await s.ekle(rol: 'ogrenci', metin: 'Yükler arası uzaklık iki katına çıkarsa?', kanal: 'k5', zaman: DateTime(2026, 12, 24, 17));
}
