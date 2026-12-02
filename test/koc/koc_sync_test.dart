import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/desktop/sync/data/desktop_sync_store.dart';
import 'package:kocum/desktop/sync/data/sync_server.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/sync/data/ledger_exchange.dart';
import 'package:kocum/features/sync/data/ledger_sync.dart';
import 'package:kocum/features/sync/data/sync_client.dart';

/// Kablosuz eşitleme: `koc_gizli`, `koc_sohbet`, `koc_hakkimda` taşınır; yerel koç tabloları taşınmaz.
void main() {
  late Directory tmp;
  late SyncServer server;
  late AppDatabase phone, pc;
  late LedgerService phoneLedger, pcLedger;
  final t0 = DateTime(2026, 11, 2, 9);

  setUpAll(() {
    HttpOverrides.global = null;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kocum_koc_sync_');
    final pcMedia = Directory('${tmp.path}/pc/media')..createSync(recursive: true);
    Directory('${tmp.path}/tel/media').createSync(recursive: true);
    phone = AppDatabase(NativeDatabase.memory(), 'telefon');
    pc = AppDatabase(NativeDatabase.memory(), 'pc');
    for (final d in [phone, pc]) {
      await d.customSelect('SELECT 1').get();
    }
    phoneLedger = LedgerService(phone);
    pcLedger = LedgerService(pc);
    server = SyncServer(
      store: DesktopSyncStore(File('${tmp.path}/pc/esitleme.json')),
      mediaRoot: pcMedia,
      workDir: Directory('${tmp.path}/pc'),
      importBackup: (_) async => 'yok',
      platform: 'linux',
      allowLoopback: true,
      ledger: LedgerExchange(ledger: pcLedger, schemaVersion: pc.schemaVersion, mediaFile: (p) => File('${pcMedia.path}/$p')),
    );
    await server.start(port: 0, discoveryPort: 0);
  });

  tearDown(() async {
    await server.dispose();
    await phone.close();
    await pc.close();
    await tmp.delete(recursive: true);
  });

  test('gizli işaret, sohbet ve Hakkımda bilgisayara geçer; sayaç ve okuma günlüğü geçmez', () async {
    await phone.into(phone.anlikNotes).insert(AnlikNotesCompanion.insert(id: 'n1', createdAt: t0, updatedAt: t0, body: 'gizli not'));
    await KocGizliDeposu(phone, clock: () => t0).ekle('anlik_notes', 'n1');
    await phone.into(phone.kocSohbet).insert(KocSohbetCompanion.insert(id: 's1', rol: 'ahmet', metin: 'selam', createdAt: t0));
    await phone.into(phone.kocHakkimda).insert(KocHakkimdaCompanion.insert(id: 'h1', metin: 'olgu', createdAt: t0, updatedAt: t0));
    await phone.into(phone.kocKullanim).insert(KocKullanimCompanion.insert(id: '2026-11-02'));
    await phone.into(phone.kocOkumaGunlugu).insert(KocOkumaGunluguCompanion.insert(id: 'o1', zaman: 1, kanal: 'cli', komut: 'ozet'));

    final client = SyncClient(allowLoopback: true);
    try {
      await server.openPairing();
      final computer = await client.pair(
        host: '127.0.0.1',
        port: server.port!,
        code: server.pairing!.code,
        phoneId: 'telefon0001aa',
        phoneName: 'Android · telefon',
        platform: 'android',
      );
      final connection = await client.connect(computer, phoneId: 'telefon0001aa');
      final r = await LedgerSync(
        ledger: phoneLedger,
        client: client,
        schemaVersion: phone.schemaVersion,
        mediaFile: (p) => File('${tmp.path}/tel/media/$p'),
      ).run(connection);
      expect(r.sent, greaterThan(0));
    } finally {
      client.close();
    }

    expect((await pc.select(pc.kocGizli).get()).map((e) => e.id), ['anlik_notes:n1']);
    expect((await pc.select(pc.kocSohbet).get()).map((e) => e.metin), ['selam']);
    expect((await pc.select(pc.kocHakkimda).get()).map((e) => e.metin), ['olgu']);
    expect(await pc.select(pc.kocKullanim).get(), isEmpty);
    expect(await pc.select(pc.kocOkumaGunlugu).get(), isEmpty);
    expect(await KocGizliDeposu(pc).gizliMi('anlik_notes', 'n1'), isTrue);
  });
}
