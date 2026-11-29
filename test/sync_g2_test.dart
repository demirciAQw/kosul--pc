import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/app_version.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/features/sync/data/ledger_exchange.dart';
import 'package:kocum/features/sync/data/ledger_sync.dart';
import 'package:kocum/features/sync/data/local_media.dart';
import 'package:kocum/features/sync/data/phone_sync_store.dart';
import 'package:kocum/features/sync/data/server_sync_store.dart';
import 'package:kocum/features/sync/data/sync_client.dart';
import 'package:kocum/features/sync/data/sync_server.dart';
import 'package:kocum/features/sync/domain/ledger_protocol.dart';
import 'package:kocum/features/sync/domain/media_rules.dart';
import 'package:kocum/features/sync/domain/sync_cipher.dart';
import 'package:kocum/features/sync/domain/sync_crypto.dart';
import 'package:kocum/features/sync/domain/sync_protocol.dart';
import 'package:kocum/features/sync/domain/sync_session.dart';

/// G2 (v9.24): eşler arası eşitleme sağlamlığı. Üç gerçek veritabanı, gerçek sunucular 127.0.0.1'de.
/// Sürüm/şema denetimi, farklı eşitleme sıraları, bağlantı kopması, fotoğraf SHA-256 tekilleştirme,
/// tek oturumlu Android alıcı ve `bitti` ucu.
class _Node {
  _Node(this.name, this.clientId, this.media, {String source = 'telefon'})
      : db = AppDatabase(NativeDatabase.memory(), source) {
    ledger = LedgerService(db);
  }

  final String name;
  final String clientId;
  final Directory media;
  final AppDatabase db;
  late final LedgerService ledger;
}

/// Kopma benzetimi: istenen sayıda çağrı, ağ hatasıyla yarıda kesilir.
class _FlakyClient extends SyncClient {
  _FlakyClient() : super(allowLoopback: true);

  /// Defter isteği alıcıya hiç gitmeden kopar.
  int failBeforeLedger = 0;

  /// Alıcı isteği UYGULAR ama yanıt istemciye ulaşmaz (en kötü durum).
  int failAfterLedgerApplied = 0;

  /// Fotoğraf yüklemesi yarıda kopar.
  int failPhotoUploads = 0;

  int photoUploads = 0;

  @override
  Future<LedgerResponse> exchangeLedger(SyncConnection connection, LedgerRequest request) async {
    if (failBeforeLedger > 0) {
      failBeforeLedger--;
      throw const SocketException('bağlantı koptu (istek gitmedi)');
    }
    final response = await super.exchangeLedger(connection, request);
    if (failAfterLedgerApplied > 0) {
      failAfterLedgerApplied--;
      throw const SocketException('bağlantı koptu (yanıt gelmedi)');
    }
    return response;
  }

  @override
  Future<void> sendPhoto(SyncConnection connection, MediaEntry entry, File file) async {
    photoUploads++;
    if (failPhotoUploads > 0) {
      failPhotoUploads--;
      throw const SocketException('bağlantı koptu (fotoğraf)');
    }
    return super.sendPhoto(connection, entry, file);
  }
}

class _CountingClient extends SyncClient {
  _CountingClient() : super(allowLoopback: true);

  final sentPaths = <String>[];

  @override
  Future<void> sendPhoto(SyncConnection connection, MediaEntry entry, File file) {
    sentPaths.add(entry.path);
    return super.sendPhoto(connection, entry, file);
  }
}

/// Başka bir uygulama sürümü bildiren (ya da hiç bildirmeyen) sahte alıcı: gelen istekleri kaydeder.
class _FakePeer {
  _FakePeer._(this._http, this.requests);

  final HttpServer _http;
  final List<String> requests;

  int get port => _http.port;

  static Future<_FakePeer> start({String? appVersion, int? schema}) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <String>[];
    http.listen((r) async {
      requests.add('${r.method} ${r.uri.path}');
      if (r.method == 'GET' && r.uri.path == SyncPaths.hello) {
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'uygulama': 'kocum',
            'surum': syncProtocolVersion,
            'id': 'sahtealici0001',
            'ad': 'Sahte',
            'platform': 'linux',
            'eslesmeAcik': true,
            'eslesmis': false,
            'meydanOkuma': 'abc',
            'dh': 'ff',
            if (appVersion != null) 'uygulamaSurumu': appVersion,
            if (schema != null) 'sema': schema,
          }));
      } else {
        r.response.statusCode = 500;
      }
      await r.response.close();
    });
    return _FakePeer._(http, requests);
  }

  PairedComputer asPeer() => PairedComputer(
        id: 'sahtealici0001',
        name: 'Sahte',
        host: '127.0.0.1',
        port: port,
        key: List<int>.filled(32, 7),
        pairedAt: DateTime(2026, 11, 2),
      );

  Future<void> close() => _http.close(force: true);
}

void main() {
  late Directory tmp;
  late _Node phone, tablet, pc;
  late SyncServer pcServer, tabServer;
  var backupImports = 0;
  late List<SyncEvent> pcEvents, tabEvents;

  final t0 = DateTime(2026, 11, 2, 9);

  String sha(int n) => n.toRadixString(16).padLeft(64, '0');

  setUpAll(() {
    HttpOverrides.global = null;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  SyncServer serverFor(
    _Node n, {
    required String platform,
    String kind = deviceKindComputer,
    bool backup = false,
    String label = 'Bilgisayar',
    int? maxActiveSessions,
  }) {
    return SyncServer(
      store: ServerSyncStore(File('${tmp.path}/${n.name}/alici.json'), label: label),
      mediaRoot: n.media,
      pdfRoot: Directory('${tmp.path}/${n.name}/pdfs'),
      workDir: Directory('${tmp.path}/${n.name}'),
      importBackup: backup
          ? (_) async {
              backupImports++;
              return 'yok';
            }
          : null,
      platform: platform,
      kind: kind,
      allowLoopback: true,
      maxActiveSessions: maxActiveSessions,
      ledger: LedgerExchange(
        ledger: n.ledger,
        schemaVersion: n.db.schemaVersion,
        mediaFile: (p) => File('${n.media.path}/$p'),
      ),
    );
  }

  setUp(() async {
    backupImports = 0;
    tmp = await Directory.systemTemp.createTemp('kocum_g2_');
    Directory media(String n) => Directory('${tmp.path}/$n/media')..createSync(recursive: true);
    phone = _Node('telefon', 'telefon0001aa', media('telefon'));
    tablet = _Node('tablet', 'tablet00002bb', media('tablet'));
    pc = _Node('pc', 'pc00000003cc', media('pc'), source: 'pc');
    for (final d in [phone, tablet, pc]) {
      await d.db.customSelect('SELECT 1').get();
    }
    pcServer = serverFor(pc, platform: 'linux', backup: true);
    tabServer = serverFor(tablet, platform: 'android', kind: deviceKindTablet, label: 'Tablet');
    pcEvents = [];
    tabEvents = [];
    pcServer.events.listen(pcEvents.add);
    tabServer.events.listen(tabEvents.add);
    await pcServer.start(port: 0, discoveryPort: 0);
    await tabServer.start(port: 0, discoveryPort: 0);
  });

  tearDown(() async {
    await pcServer.dispose();
    await tabServer.dispose();
    for (final d in [phone, tablet, pc]) {
      await d.db.close();
    }
    await tmp.delete(recursive: true);
  });

  Future<PairedComputer> pairTo(_Node client, SyncServer server, {SyncClient? with_}) async {
    final c = with_ ?? SyncClient(allowLoopback: true);
    try {
      await server.openPairing();
      final peer = await c.pair(
        host: '127.0.0.1',
        port: server.port!,
        code: server.pairing!.code,
        phoneId: client.clientId,
        phoneName: 'Android · ${client.name}',
        platform: 'android',
      );
      await LedgerSync.markNewPeer(client.ledger, peer.id, push: peer.isAndroid);
      if (!peer.isAndroid) {
        await client.ledger.setIntState('${LedgerService.keySentSeq}:${peer.id}', await client.ledger.maxSeq());
      }
      return peer;
    } finally {
      if (with_ == null) c.close();
    }
  }

  Future<LedgerSyncResult> sync(_Node n, PairedComputer peer, {SyncClient? client}) async {
    final c = client ?? SyncClient(allowLoopback: true);
    try {
      final conn = await c.connect(peer, phoneId: n.clientId);
      return await LedgerSync(
        ledger: n.ledger,
        client: c,
        schemaVersion: n.db.schemaVersion,
        mediaFile: (p) => File('${n.media.path}/$p'),
        scope: peer.id,
      ).run(conn);
    } finally {
      if (client == null) c.close();
    }
  }

  Future<void> pdfDoc(AppDatabase db, String id, String title) => db.into(db.pdfDocuments).insert(
      PdfDocumentsCompanion.insert(id: id, sha256: id, title: title, pageCount: 3, fileName: '$title.pdf', createdAt: t0, updatedAt: t0));

  Future<void> rename(AppDatabase db, String id, String title) =>
      (db.update(db.pdfDocuments)..where((d) => d.id.equals(id))).write(PdfDocumentsCompanion(title: Value(title)));

  Future<void> stroke(AppDatabase db, String id) => db.into(db.inkStrokes).insert(InkStrokesCompanion.insert(
        id: id,
        startedAtMs: 1000,
        points: Uint8List.fromList([1, 2, 3, 250, 255, 0]),
        createdAt: t0,
        updatedAt: t0,
        noteId: const Value('sayfa'),
        notePage: const Value(1),
        pointCount: const Value(3),
      ));

  Future<Map<String, String>> titles(_Node n) async =>
      {for (final d in await n.db.select(n.db.pdfDocuments).get()) d.id: d.title};

  bool quiet(LedgerSyncResult r) => r.sent == 0 && r.received == 0 && r.duplicates == 0 && r.conflicts == 0;

  // ───────────── 1. Sürüm ve şema denetimi ─────────────

  group('sürüm denetimi (saf)', () {
    const ours = PeerVersion(appVersion: '9.24.0', schema: 23);

    test('aynı sürüm ve şema geçer; derleme numarası (+88) yok sayılır', () {
      checkPeerVersion(ours, const PeerVersion(appVersion: '9.24.0', schema: 23));
      checkPeerVersion(ours, const PeerVersion(appVersion: '9.24.0+88', schema: 23));
    });

    test('şema farklıysa SyncVersionMismatch: ileti iki tarafın sürümünü ve "eski olanı güncelleyin" der', () {
      expect(
        () => checkPeerVersion(ours, const PeerVersion(appVersion: '9.23.1', schema: 22)),
        throwsA(isA<SyncVersionMismatch>()
            .having((e) => e.status, 'durum', 409)
            .having(
              (e) => e.message,
              'ileti',
              'Karşı cihaz: Koçum 9.23.1 / şema 22, bu cihaz 9.24.0 / şema 23. Eski olanı güncelleyin.',
            )),
      );
    });

    test('yalnız uygulama sürümü ya da yalnız şema farklıysa da durur', () {
      expect(() => checkPeerVersion(ours, const PeerVersion(appVersion: '9.24.1', schema: 23)), throwsA(isA<SyncVersionMismatch>()));
      expect(() => checkPeerVersion(ours, const PeerVersion(appVersion: '9.24.0', schema: 24)), throwsA(isA<SyncVersionMismatch>()));
    });

    test('karşı alan yoksa (eski sürüm) durur ve nedeni söyler', () {
      for (final theirs in const [PeerVersion(), PeerVersion(appVersion: '9.24.0'), PeerVersion(schema: 23)]) {
        expect(
          () => checkPeerVersion(ours, theirs),
          throwsA(isA<SyncVersionMismatch>().having((e) => e.message, 'ileti', allOf(contains('eski sürüm'), contains('Eski olanı güncelleyin')))),
          reason: '$theirs',
        );
      }
    });

    test('SyncHello, PairRequest ve SessionRequest sürüm alanlarını taşır; alanı olmayan eski mesaj boş okunur', () {
      const v = PeerVersion(appVersion: '9.24.0', schema: 23);
      final hello = SyncHello(
        id: 'abcdefgh1234',
        name: 'x',
        platform: 'linux',
        pairingOpen: false,
        paired: false,
        challenge: 'c',
        version: v,
      );
      final back = SyncHello.fromJson(jsonDecode(jsonEncode(hello.toJson())));
      expect((back.version.appVersion, back.version.schema), ('9.24.0', 23));
      final pair = PairRequest.fromJson(jsonDecode(jsonEncode(const PairRequest(
        challenge: 'c',
        phoneId: 'p',
        name: 'n',
        platform: 'android',
        dhPublic: 'ff',
        proof: 'k',
        version: v,
      ).toJson())));
      expect((pair.version.appVersion, pair.version.schema), ('9.24.0', 23));
      final session = SessionRequest.fromJson(
          jsonDecode(jsonEncode(const SessionRequest(phoneId: 'p', challenge: 'c', proof: 'k', version: v).toJson())));
      expect((session.version.appVersion, session.version.schema), ('9.24.0', 23));
      final old = SessionRequest.fromJson({'telefonId': 'p', 'meydanOkuma': 'c', 'kanit': 'k'});
      expect(old.version.known, isFalse);
    });

    test('kocumAppVersion bu testte de sürüm olarak sabit: x.y.z', () {
      expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(kocumAppVersion), isTrue);
    });

    test('eş kartı: PairedComputer son hatayı kalıcı taşır, başarıda silinir', () {
      final c = PairedComputer(
        id: 'es0000000001',
        name: 'Tablet',
        host: '10.0.0.5',
        port: 1,
        key: List<int>.filled(32, 1),
        pairedAt: t0,
      );
      final bad = c.copyWith(lastError: 'Sürüm uyuşmuyor: …');
      final restored = PairedComputer.tryParse(jsonDecode(jsonEncode(bad.toJson())))!;
      expect(restored.lastError, 'Sürüm uyuşmuyor: …');
      expect(restored.copyWith(lastSentAt: t0).lastError, isNotNull, reason: 'başka alan değişince hata kalır');
      expect(restored.copyWith(clearError: true).lastError, isNull);
    });
  });

  group('sürüm uyuşmazlığı (uçtan uca)', () {
    test('istemci: şema farklıysa merhabadan sonra DURUR; eşleşme, oturum, fotoğraf ve yedek yok', () async {
      final fake = await _FakePeer.start(appVersion: '9.23.1', schema: 22);
      addTearDown(fake.close);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      const expected = 'Karşı cihaz: Koçum 9.23.1 / şema 22, bu cihaz $kocumAppVersion / şema ${AppDatabase.currentSchemaVersion}. '
          'Eski olanı güncelleyin.';
      await expectLater(
        c.connect(fake.asPeer(), phoneId: phone.clientId),
        throwsA(isA<SyncVersionMismatch>().having((e) => e.message, 'ileti', expected)),
      );
      await expectLater(
        c.pair(host: '127.0.0.1', port: fake.port, code: '123456', phoneId: phone.clientId, phoneName: 'T', platform: 'android'),
        throwsA(isA<SyncVersionMismatch>()),
      );
      expect(fake.requests, everyElement('GET ${SyncPaths.hello}'), reason: 'merhaba dışında hiçbir istek gitmedi');
      expect(describeSyncError(const SyncVersionMismatch('a')), 'a');
    });

    test('eski sürüm (alanlar yok): istemci durur', () async {
      final fake = await _FakePeer.start();
      addTearDown(fake.close);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      await expectLater(
        c.connect(fake.asPeer(), phoneId: phone.clientId),
        throwsA(isA<SyncVersionMismatch>().having((e) => e.message, 'ileti', contains('sürüm bilgisi yok'))),
      );
      expect(fake.requests, ['GET ${SyncPaths.hello}']);
    });

    test('istemci farklı şemada: gerçek alıcıda fotoğraf ve yedek GİTMEZ, hiçbir şey yazılmaz', () async {
      final ok = await pairTo(phone, pcServer);
      final old = SyncClient(allowLoopback: true, schemaVersion: 22);
      addTearDown(old.close);
      await pdfDoc(phone.db, sha(1), 'P');
      await expectLater(old.connect(ok, phoneId: phone.clientId), throwsA(isA<SyncVersionMismatch>()));
      expect(backupImports, 0);
      expect(await pc.db.select(pc.db.pdfDocuments).get(), isEmpty);
      expect(pc.media.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('alıcı da eşleşme isteğinde denetler: 409 ve `rejected` olayı nedeni taşır; cihaz kaydedilmez', () async {
      final liar = _LyingClient(good: PeerVersion(appVersion: kocumAppVersion, schema: AppDatabase.currentSchemaVersion));
      addTearDown(liar.close);
      await pcServer.openPairing();
      await expectLater(
        liar.pair(
            host: '127.0.0.1',
            port: pcServer.port!,
            code: pcServer.pairing!.code,
            phoneId: phone.clientId,
            phoneName: 'Eski',
            platform: 'android'),
        throwsA(isA<SyncException>().having((e) => e.status, 'durum', 409).having((e) => e.message, 'ileti', contains('Eski olanı güncelleyin'))),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final rejected = pcEvents.where((e) => e.kind == SyncEventKind.rejected).toList();
      expect(rejected, hasLength(1));
      expect(rejected.single.message, allOf(contains('sürüm uyuşmuyor'), contains('Karşı cihaz: Koçum 9.23.1 / şema 22')));
      expect(pcEvents.where((e) => e.kind == SyncEventKind.paired), isEmpty);
      expect(await pcServer.store.devices(), isEmpty);
    });

    test('alıcı oturum isteğinde de denetler (eşleşmiş cihaz güncellemeden kalmış); fotoğraf/yedek yok', () async {
      final peer = await pairTo(phone, pcServer);
      final liar = _LyingClient(good: PeerVersion(appVersion: kocumAppVersion, schema: AppDatabase.currentSchemaVersion));
      addTearDown(liar.close);
      await expectLater(
        liar.connect(peer, phoneId: phone.clientId),
        throwsA(isA<SyncException>().having((e) => e.status, 'durum', 409)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(pcEvents.where((e) => e.kind == SyncEventKind.rejected && e.message.contains('sürüm uyuşmuyor')), hasLength(1));
      expect(pcEvents.where((e) => e.kind == SyncEventKind.session), isEmpty, reason: 'oturum açılmadı');
      expect(backupImports, 0);
    });

    test('alıcı: sürüm alanı olmayan eski istemci (ham istek) 409 alır, olay yayınlanır', () async {
      final peer = await pairTo(phone, pcServer);
      final http = HttpClient()..userAgent = null;
      addTearDown(() => http.close(force: true));
      final uri = Uri.parse('http://127.0.0.1:${pcServer.port}');
      final h = await http.getUrl(uri.replace(path: SyncPaths.hello));
      final hello = jsonDecode(await utf8.decodeStream(await h.close())) as Map;
      final post = await http.postUrl(uri.replace(path: SyncPaths.session));
      final proof = proofOf(peer.key, ProofLabels.phoneSession, ['${hello['meydanOkuma']}', phone.clientId]);
      final body = utf8.encode(jsonEncode({'telefonId': phone.clientId, 'meydanOkuma': hello['meydanOkuma'], 'kanit': proof}));
      post.headers.contentType = ContentType.json;
      post.contentLength = body.length;
      post.add(body);
      final res = await post.close();
      final text = await utf8.decodeStream(res);
      expect(res.statusCode, 409);
      expect(text, contains('istek yapan: sürüm bilgisi yok'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(pcEvents.where((e) => e.kind == SyncEventKind.rejected), isNotEmpty);
      expect(peer.id, isNotEmpty);
    });

    test('eski istemcinin gördüğü 409 metni bakıştan bağımsız: "Alıcı: …; istek yapan: sürüm bilgisi yok"', () async {
      await pairTo(phone, pcServer);
      final http = HttpClient()..userAgent = null;
      addTearDown(() => http.close(force: true));
      final uri = Uri.parse('http://127.0.0.1:${pcServer.port}');
      final hello = jsonDecode(await utf8.decodeStream(await (await http.getUrl(uri.replace(path: SyncPaths.hello))).close())) as Map;
      // Anahtar kanıtı olmadan (kimliksiz) istek: sahte "uyuşmuyor" olayı ÜRETMEZ.
      final post = await http.postUrl(uri.replace(path: SyncPaths.session));
      final body = utf8.encode(jsonEncode({'telefonId': phone.clientId, 'meydanOkuma': hello['meydanOkuma'], 'kanit': 'x'}));
      post.headers.contentType = ContentType.json;
      post.contentLength = body.length;
      post.add(body);
      final res = await post.close();
      await res.drain<void>();
      expect(res.statusCode, 401);
      expect(pcEvents.where((e) => e.message.contains('sürüm uyuşmuyor')), isEmpty);
      expect(
        receiverMismatchMessage(const PeerVersion(appVersion: '9.24.0', schema: 23), const PeerVersion()),
        'Alıcı: Koçum 9.24.0 / şema 23; istek yapan: sürüm bilgisi yok (9.23 ya da eski). Eski olanı güncelleyin.',
      );
    });

    test('eşleşme isteğinde eski istemci 409 metnini bakıştan bağımsız görür; olay "Bir cihaz" der', () async {
      await pcServer.openPairing();
      final http = HttpClient()..userAgent = null;
      addTearDown(() => http.close(force: true));
      final uri = Uri.parse('http://127.0.0.1:${pcServer.port}');
      final hello = jsonDecode(await utf8.decodeStream(await (await http.getUrl(uri.replace(path: SyncPaths.hello))).close())) as Map;
      final post = await http.postUrl(uri.replace(path: SyncPaths.pair));
      final body = utf8.encode(jsonEncode({
        'meydanOkuma': hello['meydanOkuma'],
        'telefonId': phone.clientId,
        'ad': 'Gizli Ad',
        'platform': 'android',
        'dh': 'ff',
        'kanit': 'x',
      }));
      post.headers.contentType = ContentType.json;
      post.contentLength = body.length;
      post.add(body);
      final res = await post.close();
      final text = await utf8.decodeStream(res);
      expect(res.statusCode, 409);
      expect(text, contains('Alıcı: Koçum $kocumAppVersion / şema ${AppDatabase.currentSchemaVersion}; istek yapan: sürüm bilgisi yok (9.23 ya da eski). Eski olanı güncelleyin.'));
      final ev = pcEvents.where((e) => e.kind == SyncEventKind.rejected).single;
      expect(ev.message, startsWith('Bir cihaz:'));
      expect(ev.message, isNot(contains('Gizli Ad')));
    });

    test('_retryable: sürüm uyuşmazlığı ağ hatası değildir (yeniden denenmez); bulma ile aranmaz', () {
      const e = SyncVersionMismatch('x');
      expect(isUnreachable(e), isFalse);
      expect(e is SocketException || e is HttpException || e is TimeoutException, isFalse);
    });
  });

  // ───────────── 2. Farklı sıralarla üç cihaz ─────────────

  group('tablo güdümlü eşitleme sıraları (P=telefon, T=tablet Android alıcı, PC=bilgisayar)', () {
    late PairedComputer pToPc, pToT, tToPc;

    Future<void> setUpPeers() async {
      pToPc = await pairTo(phone, pcServer);
      pToT = await pairTo(phone, tabServer);
      tToPc = await pairTo(tablet, pcServer);
      for (var i = 0; i < 6; i++) {
        final pass = [await sync(phone, pToPc), await sync(phone, pToT), await sync(tablet, tToPc)];
        if (pass.every(quiet)) break;
      }
    }

    Future<LedgerSyncResult> edge(int i) => switch (i) {
          0 => sync(phone, pToPc),
          1 => sync(phone, pToT),
          _ => sync(tablet, tToPc),
        };

    const names = ['P↔PC', 'P↔T', 'T↔PC'];
    final orders = <List<int>>[
      [0, 1, 2], // A↔B → B↔C → A↔C benzeri
      [0, 2, 1],
      [1, 0, 2],
      [1, 2, 0], // döngüsel
      [2, 0, 1], // döngüsel
      [2, 1, 0], // ters
    ];

    for (final order in orders) {
      test('sıra ${order.map((i) => names[i]).join(' → ')}: yakınsar, çift kayıt yok, son tur sessiz', () async {
        await setUpPeers();
        await pdfDoc(phone.db, sha(1), 'P belgesi');
        await pdfDoc(tablet.db, sha(2), 'T belgesi');
        await pdfDoc(pc.db, sha(3), 'PC belgesi');
        await stroke(phone.db, 'cizgi-p');
        final passes = <List<LedgerSyncResult>>[];
        for (var round = 0; round < 8; round++) {
          final results = <LedgerSyncResult>[];
          for (final i in order) {
            results.add(await edge(i));
          }
          passes.add(results);
          if (results.every(quiet)) break;
        }
        expect(passes.last.every(quiet), isTrue, reason: 'son tur sessiz (${passes.length} tur)');
        expect(passes.length, lessThanOrEqualTo(5));
        final expected = {sha(1): 'P belgesi', sha(2): 'T belgesi', sha(3): 'PC belgesi'};
        for (final n in [phone, tablet, pc]) {
          expect(await titles(n), expected, reason: n.name);
          expect(await n.db.select(n.db.pdfDocuments).get(), hasLength(3), reason: '${n.name}: çift kayıt yok');
          expect(await n.db.select(n.db.inkStrokes).get(), hasLength(1), reason: n.name);
          expect(await n.db.select(n.db.cakismalar).get(), isEmpty, reason: n.name);
        }
        // Defter kimlikleri tekil (id unique): aynı değişiklik iki kez uygulanıp çoğalmadı.
        for (final n in [phone, tablet, pc]) {
          final rows = await n.db.select(n.db.degisiklikler).get();
          expect(rows.map((r) => r.id).toSet(), hasLength(rows.length), reason: n.name);
        }
      });
    }

    test('ikinci dalga: sıra tersine çevrilip yeni yazımlarla yeniden eşitlenir; hepsi yine yakınsar', () async {
      await setUpPeers();
      await pdfDoc(phone.db, sha(1), 'ilk');
      for (var i = 0; i < 4; i++) {
        for (final e in [0, 1, 2]) {
          await edge(e);
        }
      }
      await rename(tablet.db, sha(1), 'tablet adı');
      await pdfDoc(pc.db, sha(3), 'PC');
      var last = <LedgerSyncResult>[];
      for (var round = 0; round < 8; round++) {
        last = [await edge(2), await edge(1), await edge(0)];
        if (last.every(quiet)) break;
      }
      expect(last.every(quiet), isTrue);
      for (final n in [phone, tablet, pc]) {
        expect(await titles(n), {sha(1): 'tablet adı', sha(3): 'PC'}, reason: n.name);
      }
    });
  });

  // ───────────── 3. Bağlantı kopması ─────────────

  group('üç cihazda bağlantı kopması', () {
    late PairedComputer pToPc, pToT, tToPc;

    setUp(() async {
      pToPc = await pairTo(phone, pcServer);
      pToT = await pairTo(phone, tabServer);
      tToPc = await pairTo(tablet, pcServer);
      for (var i = 0; i < 6; i++) {
        final pass = [await sync(phone, pToPc), await sync(phone, pToT), await sync(tablet, tToPc)];
        if (pass.every(quiet)) break;
      }
    });

    Future<int> sentCursor(PairedComputer peer) => phone.ledger.intState('${LedgerService.keySentSeq}:${peer.id}');

    Future<int> rowsFor(_Node n, String id) async => (await n.db.select(n.db.degisiklikler).get()).where((r) => r.satirId == id).length;

    test('istek alıcıya gitmeden kopar: hiçbir şey uygulanmaz, imleç ilerlemez; yeniden denenince gider', () async {
      await pdfDoc(phone.db, sha(1), 'P');
      final before = await sentCursor(pToPc);
      final flaky = _FlakyClient()..failBeforeLedger = 1;
      addTearDown(flaky.close);
      await expectLater(sync(phone, pToPc, client: flaky), throwsA(isA<SocketException>()));
      expect(await sentCursor(pToPc), before);
      expect(await pc.db.select(pc.db.pdfDocuments).get(), isEmpty);
      final retry = await sync(phone, pToPc, client: flaky);
      expect(retry.sent, greaterThan(0));
      expect((await titles(pc))[sha(1)], 'P');
    });

    test('alıcı UYGULADI ama yanıt kayboldu: imleç erken ilerlemez, yeniden gönderim çift kayıt yapmaz', () async {
      await pdfDoc(phone.db, sha(1), 'P');
      await pdfDoc(tablet.db, sha(2), 'T');
      final before = await sentCursor(pToPc);
      final flaky = _FlakyClient()..failAfterLedgerApplied = 1;
      addTearDown(flaky.close);
      await expectLater(sync(phone, pToPc, client: flaky), throwsA(isA<SocketException>()));
      expect(await sentCursor(pToPc), before, reason: 'yanıt alınmadı: imleç oynamaz');
      expect((await titles(pc))[sha(1)], 'P', reason: 'alıcı uygulamıştı');
      final rowsAtPc = await rowsFor(pc, sha(1));
      // Yeniden dene: aynı satırlar yeniden gider; alıcı kimlikten tanır.
      final retry = await sync(phone, pToPc, client: flaky);
      expect(retry.sent, greaterThan(0), reason: 'imleç ilerlemediği için yeniden gönderildi');
      expect(await pc.db.select(pc.db.pdfDocuments).get(), hasLength(1));
      expect(await rowsFor(pc, sha(1)), rowsAtPc, reason: 'alıcının defterinde çift kayıt yok');
      expect(await sentCursor(pToPc), greaterThan(before));
      // Üçgeni tamamla: yakınsar, çift kayıt yok.
      for (var i = 0; i < 6; i++) {
        final pass = [await sync(phone, pToPc), await sync(phone, pToT), await sync(tablet, tToPc)];
        if (pass.every(quiet)) break;
      }
      for (final n in [phone, tablet, pc]) {
        expect(await titles(n), {sha(1): 'P', sha(2): 'T'}, reason: n.name);
        expect(await n.db.select(n.db.pdfDocuments).get(), hasLength(2), reason: n.name);
      }
    });

    test('fotoğraf yüklemesi yarıda kopar: satırlar gitmez, imleç oynamaz; yeniden denenince fotoğraf ve satır birlikte gider', () async {
      final path = 'questions/2026/11/kesinti.webp';
      File('${phone.media.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List<int>.generate(2000, (i) => i % 251));
      await phone.db.into(phone.db.questionCards).insert(_card('soru-1', path));
      final before = await sentCursor(pToPc);
      final flaky = _FlakyClient()..failPhotoUploads = 1;
      addTearDown(flaky.close);
      await expectLater(sync(phone, pToPc, client: flaky), throwsA(isA<SocketException>()));
      expect(await sentCursor(pToPc), before);
      expect(File('${pc.media.path}/$path').existsSync(), isFalse);
      expect(await pc.db.select(pc.db.questionCards).get(), isEmpty, reason: 'fotoğraf gelmeden satır uygulanmadı');
      await sync(phone, pToPc, client: flaky);
      expect(File('${pc.media.path}/$path').lengthSync(), 2000);
      expect(await pc.db.select(pc.db.questionCards).get(), hasLength(1));
      expect(flaky.photoUploads, 2);
    });
  });

  // ───────────── 4. Aynı satırda çakışma (üç cihaz) ve çift gönderim ─────────────

  group('çakışma ve çift gönderim', () {
    late PairedComputer pToPc, pToT, tToPc;

    setUp(() async {
      pToPc = await pairTo(phone, pcServer);
      pToT = await pairTo(phone, tabServer);
      tToPc = await pairTo(tablet, pcServer);
    });

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        final pass = [await sync(phone, pToPc), await sync(phone, pToT), await sync(tablet, tToPc)];
        if (pass.every(quiet)) break;
      }
    }

    test('üç cihaz aynı satırı değiştirir: üçü de en yeni saatli değere yakınsar, kaybedenler Çakışmalar\'da kalır', () async {
      await pdfDoc(phone.db, sha(1), 'ilk');
      await settle();
      await phone.ledger.setTestClock(DateTime(2026, 11, 3, 10).millisecondsSinceEpoch);
      await rename(phone.db, sha(1), 'telefonun');
      await tablet.ledger.setTestClock(DateTime(2026, 11, 3, 11).millisecondsSinceEpoch);
      await rename(tablet.db, sha(1), 'tabletin');
      await pc.ledger.setTestClock(DateTime(2026, 11, 3, 12).millisecondsSinceEpoch);
      await rename(pc.db, sha(1), 'bilgisayarın');
      await settle();
      for (final n in [phone, tablet, pc]) {
        expect((await titles(n))[sha(1)], 'bilgisayarın', reason: n.name);
        expect(await n.db.select(n.db.pdfDocuments).get(), hasLength(1), reason: n.name);
      }
      final conflicts = (await phone.db.select(phone.db.cakismalar).get()).length +
          (await tablet.db.select(tablet.db.cakismalar).get()).length +
          (await pc.db.select(pc.db.cakismalar).get()).length;
      expect(conflicts, greaterThan(0));
    });

    test('çift gönderim: aynı istek iki kez alıcıya gider, ikincisi "zaten vardı" olur, çoğalma yok', () async {
      await pdfDoc(phone.db, sha(1), 'P');
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      final conn = await c.connect(pToPc, phoneId: phone.clientId);
      final changes = await phone.ledger.pendingFor(0, limit: 100);
      expect(changes, isNotEmpty);
      final request = LedgerRequest(
        schema: phone.db.schemaVersion,
        device: await phone.ledger.deviceId(),
        received: 0,
        changes: changes,
        lastSeq: changes.last.seq,
      );
      final first = await c.exchangeLedger(conn, request);
      final second = await c.exchangeLedger(conn, request);
      expect(first.summary, contains('uygulandı'));
      expect(second.summary, contains('zaten vardı'));
      expect(await pc.db.select(pc.db.pdfDocuments).get(), hasLength(1));
      final rows = (await pc.db.select(pc.db.degisiklikler).get()).where((r) => r.satirId == sha(1));
      expect(rows.map((r) => r.id).toSet(), hasLength(rows.length));
    });

    test('üst üste iki tam eşitleme: ikincisi sessiz (çift gönderim yok)', () async {
      await pdfDoc(phone.db, sha(1), 'P');
      await sync(phone, pToPc);
      final again = await sync(phone, pToPc);
      expect(quiet(again), isTrue);
    });
  });

  // ───────────── 5. Fotoğraf SHA-256 tekilleşmesi ─────────────

  group('fotoğraf SHA-256 tekilleştirme', () {
    late PairedComputer peer;
    late SyncClient client;
    late SyncConnection conn;
    late LocalMedia phoneMedia;

    setUp(() async {
      peer = await pairTo(phone, pcServer);
      client = _CountingClient();
      conn = await client.connect(peer, phoneId: phone.clientId);
      phoneMedia = LocalMedia(phone.media);
    });

    tearDown(() => client.close());

    List<int> bytes(int seed, [int n = 3000]) => List<int>.generate(n, (i) => (i * 7 + seed) % 256);

    File put(_Node n, String path, List<int> data) => File('${n.media.path}/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data);

    Future<List<MediaEntry>> offer(List<String> paths) async => [for (final p in paths) (await phoneMedia.entry(p))!];

    test('aynı fotoğraf iki yoldan sunulur: içerik ağdan BİR kez gider, ikinci yol alıcıda yerelde kopyalanır', () async {
      const a = 'questions/2026/11/a.webp', b = 'solutions/2026/11/b.webp', c = 'notes/2026/11/c.webp';
      final same = bytes(1);
      put(phone, a, same);
      put(phone, b, same);
      put(phone, c, bytes(2));
      final entries = await offer([a, b, c]);
      expect(entries[0].sha256, entries[1].sha256);
      expect(entries[0].sha256, isNot(entries[2].sha256));
      final r = await client.uploadPhotos(conn, entries, (p) => File('${phone.media.path}/$p'));
      expect((client as _CountingClient).sentPaths, [a, c], reason: 'b ağdan gitmedi');
      expect((r.sent, r.copied), (2, 1));
      expect(File('${pc.media.path}/$b').readAsBytesSync(), same);
      expect(File('${pc.media.path}/$a').readAsBytesSync(), same, reason: 'ilk yol dokunulmadan duruyor');
    });

    test('alıcıda aynı içerik başka yoldaysa yeni yol ağdan istenmez; var olan dosyalar silinmez/ezilmez', () async {
      const old = 'questions/2026/10/eski.webp', neu = 'questions/2026/11/yeni.webp';
      final data = bytes(3);
      put(pc, old, data);
      put(phone, neu, data);
      final r = await client.missingPhotos(conn, await offer([neu]));
      expect(r.missing, isEmpty);
      expect(r.copied, 1);
      expect(File('${pc.media.path}/$neu').readAsBytesSync(), data);
      expect(File('${pc.media.path}/$old').readAsBytesSync(), data);
      expect((client as _CountingClient).sentPaths, isEmpty);
      // Geçici kopya dosyası kalmadı.
      expect(Directory('${pc.media.path}/questions/2026/11').listSync().map((e) => e.path.split('/').last), ['yeni.webp']);
    });

    test('aynı yol aynı boyut FARKLI içerik: özet farkı yüzünden istenir ve gider (mevcut yazma kuralı: üzerine yazılır)', () async {
      const path = 'questions/2026/11/ayni.webp';
      final oldData = bytes(4), newData = bytes(5);
      expect(oldData.length, newData.length);
      put(pc, path, oldData);
      put(phone, path, newData);
      final r = await client.missingPhotos(conn, await offer([path]));
      expect(r.missing, [path]);
      await client.sendPhoto(conn, MediaEntry(path, newData.length), File('${phone.media.path}/$path'));
      expect(File('${pc.media.path}/$path').readAsBytesSync(), newData);
      // Eski içerik SİLİNMEDİ: aynı klasörde ad.<özet8>.eski.<uzantı> olarak duruyor.
      final oldSha = sha256Hex(oldData);
      final kept = File('${pc.media.path}/questions/2026/11/ayni.${oldSha.substring(0, 8)}.eski.webp');
      expect(kept.existsSync(), isTrue);
      expect(kept.readAsBytesSync(), oldData);
      // `.eski` dosyası yol kuralına uymaz: aktarım listesine ve kopya dizinine girmez.
      expect(isTransferableMediaPath('questions/2026/11/ayni.${oldSha.substring(0, 8)}.eski.webp'), isFalse);
    });

    test('boyut farklıyken de ezilmeden önce eski dosya saklanır; LocalMedia.preserveOld kopya kipi hedefi yerinde bırakır', () async {
      const path = 'questions/2026/11/boyut.webp';
      final oldData = bytes(12, 100), newData = bytes(13, 200);
      put(pc, path, oldData);
      put(phone, path, newData);
      await client.sendPhoto(conn, MediaEntry(path, 200), File('${phone.media.path}/$path'));
      expect(File('${pc.media.path}/$path').readAsBytesSync(), newData);
      final kept = Directory('${pc.media.path}/questions/2026/11').listSync().where((e) => e.path.endsWith('.eski.webp')).toList();
      expect(kept, hasLength(1));
      expect(File(kept.single.path).readAsBytesSync(), oldData);
      // Kopya kipi (istemci indirmesi): hedef yerinde kalır.
      final lm = LocalMedia(phone.media);
      put(phone, 'notes/2026/11/k.jpg', oldData);
      expect(await lm.preserveOld('notes/2026/11/k.jpg', newSha: sha(1), copy: true), isTrue);
      expect(File('${phone.media.path}/notes/2026/11/k.jpg').existsSync(), isTrue);
      expect(Directory('${phone.media.path}/notes/2026/11').listSync(), hasLength(2));
      // Aynı içerik zaten saklıysa ikinci kez dokunulmaz.
      expect(await lm.preserveOld('notes/2026/11/k.jpg', newSha: sha(1), copy: true), isFalse);
    });

    test('symlink\'li üst klasör: kök dışına klasör AÇILMAZ ve fotoğraf yazılmaz', () async {
      final outside = Directory('${tmp.path}/disari')..createSync();
      Directory('${pc.media.path}/questions').createSync(recursive: true);
      Link('${pc.media.path}/questions/2026').createSync(outside.path);
      const path = 'questions/2026/11/kacak.webp';
      put(phone, path, bytes(14));
      await expectLater(
        client.sendPhoto(conn, MediaEntry(path, 3000), File('${phone.media.path}/$path')),
        throwsA(isA<SyncException>().having((e) => e.status, 'durum', 403)),
      );
      expect(outside.listSync(), isEmpty, reason: 'dışarıda klasör/dosya oluşmadı');
      // Yerel kopya yolu da aynı korumaya uyar: kopya yazılmaz, normal yoldan istenir (ve o da reddedilir).
      put(pc, 'notes/2026/11/kaynak.webp', bytes(15));
      put(phone, 'solutions/2026/12/yeni.webp', bytes(15));
      final r = await client.missingPhotos(conn, [(await phoneMedia.entry('solutions/2026/12/yeni.webp'))!]);
      expect(r.copied, 1, reason: 'symlink olmayan klasörde kopya normal çalışır');
      expect(outside.listSync(), isEmpty);
    });

    test('aynı yol aynı boyut AYNI içerik: istenmez', () async {
      const path = 'questions/2026/11/ayni2.webp';
      final data = bytes(6);
      put(pc, path, data);
      put(phone, path, data);
      final r = await client.missingPhotos(conn, await offer([path]));
      expect(r.missing, isEmpty);
      expect(r.copied, 0);
    });

    test('özetsiz (eski) gönderen: bugünkü yol+boyut kuralı sürer', () async {
      const path = 'questions/2026/11/eskigonderen.webp';
      put(pc, path, bytes(7));
      // Aynı boyutta farklı içerik ama özet yok: eski kural "var" der.
      final noSha = MediaEntry(path, 3000);
      expect((await client.missingPhotos(conn, [noSha])).missing, isEmpty);
      // Boyut tutmuyorsa istenir.
      expect((await client.missingPhotos(conn, [MediaEntry(path, 3001)])).missing, [path]);
      // Yolu olmayan, özetsiz giriş: istenir (başka yolda aynı içerik olsa bile özetsiz bilinemez).
      expect((await client.missingPhotos(conn, [const MediaEntry('notes/2026/11/yok.webp', 10)])).missing, ['notes/2026/11/yok.webp']);
    });

    test('hedef yol dolu ve boyut farklıysa kopya ÜZERİNE YAZMAZ: ağdan istenir (mevcut kural)', () async {
      const other = 'notes/2026/11/diger.webp', target = 'questions/2026/11/hedef.webp';
      final data = bytes(8);
      put(pc, other, data);
      put(pc, target, bytes(9, 100)); // farklı boyut: mevcut içerik
      put(phone, target, data);
      final r = await client.missingPhotos(conn, await offer([target]));
      expect(r.missing, [target]);
      expect(r.copied, 0);
      expect(File('${pc.media.path}/$target').lengthSync(), 100, reason: 'kopya yazmadı');
    });

    test('kural dışı yol hâlâ reddedilir (özet olsa bile)', () async {
      final r = await client.missingPhotos(conn, [MediaEntry('../../disari.webp', 5, sha256: sha(1))]);
      expect(r.missing, isEmpty);
      expect(r.rejected, 1);
    });

    test('özet önbelleği: yol+değişme zamanı+boyut aynıysa dosya yeniden okunmaz; içerik değişince yeniden hesaplanır', () async {
      const path = 'questions/2026/11/onbellek.webp';
      put(phone, path, bytes(10));
      final cacheFile = File('${tmp.path}/foto_ozet.json');
      final cache = MediaHashCache(file: cacheFile);
      final media = LocalMedia(phone.media, cache: cache);
      final first = await media.entry(path);
      final second = await media.entry(path);
      expect(cache.computed, 1);
      expect(first!.sha256, second!.sha256);
      await cache.save();
      // Yeni süreç: dosyadan yüklenir, yine okunmaz.
      final cache2 = MediaHashCache(file: cacheFile);
      expect((await LocalMedia(phone.media, cache: cache2).entry(path))!.sha256, first.sha256);
      expect(cache2.computed, 0);
      // Aynı boyut, farklı içerik, yeni değişme zamanı: yeniden hesaplanır.
      final f = File('${phone.media.path}/$path');
      f.writeAsBytesSync(bytes(11));
      f.setLastModifiedSync(DateTime(2030));
      final changed = await LocalMedia(phone.media, cache: cache2).entry(path);
      expect(cache2.computed, 1);
      expect(changed!.sha256, isNot(first.sha256));
    });
  });

  group('fotoğraf kuralları (saf)', () {
    test('selectMissingMedia: özet kararları', () {
      final s1 = sha(1), s2 = sha(2);
      final r = selectMissingMedia(
        [
          MediaEntry('questions/2026/11/a.webp', 10, sha256: s1), // yok, başka yolda var → kopya
          MediaEntry('questions/2026/11/b.webp', 10, sha256: s2), // yok, hiçbir yerde yok → iste
          MediaEntry('questions/2026/11/c.webp', 10, sha256: s1), // yerelde aynı boyut, özet farklı → iste
          MediaEntry('questions/2026/11/d.webp', 10, sha256: s1), // yerelde aynı boyut, aynı özet → tamam
          MediaEntry('questions/2026/11/e.webp', 10), // eski gönderen, aynı boyut → tamam
          MediaEntry('questions/2026/11/a.webp', 10, sha256: s1), // yineleme atlanır
        ],
        {
          'questions/2026/11/c.webp': 10,
          'questions/2026/11/d.webp': 10,
          'questions/2026/11/e.webp': 10,
        },
        localHashes: {'questions/2026/11/c.webp': s2, 'questions/2026/11/d.webp': s1},
        pathsByHash: {s1: 'notes/2026/10/x.webp'},
      );
      expect(r.copies, [(from: 'notes/2026/10/x.webp', to: 'questions/2026/11/a.webp')]);
      expect(r.missing, ['questions/2026/11/b.webp', 'questions/2026/11/c.webp']);
      expect(r.rejected, 0);
    });

    test('MediaEntry JSON: özet gidiş-dönüş; bozuk özet atılır, girdi kalır', () {
      final e = MediaEntry('notes/2026/11/a.jpg', 5, sha256: sha(9));
      expect(MediaEntry.tryParse(jsonDecode(jsonEncode(e.toJson()))), e);
      expect(MediaEntry.tryParse({'yol': 'notes/2026/11/a.jpg', 'boyut': 5, 'ozet': 'ZZ'})!.sha256, isNull);
      expect(MediaEntry.tryParse({'yol': 'notes/2026/11/a.jpg', 'boyut': 5})!.sha256, isNull);
      expect(MediaEntry.tryParse({'yol': 1}), isNull);
    });
  });

  // ───────────── 6. Android alıcı: tek oturum ve bitti ─────────────

  group('Android alıcı: tek oturum ve `bitti`', () {
    test('ikinci cihazın oturum isteği 409 "başka bir cihazla eşitleniyor"; ilki bitirince açılır', () async {
      final peerP = await pairTo(phone, tabServer);
      final pc2 = _Node('pc2', 'pc2000000004dd', Directory('${tmp.path}/pc2/media')..createSync(recursive: true), source: 'pc');
      addTearDown(() => pc2.db.close());
      await pc2.db.customSelect('SELECT 1').get();
      final peerQ = await pairTo(pc2, tabServer);
      final a = SyncClient(allowLoopback: true), b = SyncClient(allowLoopback: true);
      addTearDown(a.close);
      addTearDown(b.close);
      final connA = await a.connect(peerP, phoneId: phone.clientId);
      expect(tabServer.activeSessionCount, 1);
      await expectLater(
        b.connect(peerQ, phoneId: pc2.clientId),
        throwsA(isA<SyncException>().having((e) => e.status, 'durum', 409).having((e) => e.message, 'ileti', contains('başka bir cihazla eşitleniyor'))),
      );
      expect(tabEvents.where((e) => e.kind == SyncEventKind.rejected), isNotEmpty);
      // Birinci bitirir: yuva boşalır.
      await a.sendDone(connA);
      expect(tabServer.activeSessionCount, 0);
      final connB = await b.connect(peerQ, phoneId: pc2.clientId);
      expect(connB.session, isNotEmpty);
      // Aynı cihaz yeniden bağlanabilir (kendi eski oturumunu yerine koyar).
      final again = await a.connect(peerP, phoneId: phone.clientId).then<Object>((c) => c, onError: (Object e) => e);
      expect(again, isA<SyncException>(), reason: 'B açıkken A yine bekler');
    });

    test('aynı cihaz yeniden bağlanırsa kendi yuvasını kullanır (409 yok)', () async {
      final peer = await pairTo(phone, tabServer);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      await c.connect(peer, phoneId: phone.clientId);
      await c.connect(peer, phoneId: phone.clientId);
      expect(tabServer.activeSessionCount, 1);
    });

    test('Linux alıcı sınırsız oturum: iki cihaz aynı anda bağlı kalır', () async {
      final peerP = await pairTo(phone, pcServer);
      final peerT = await pairTo(tablet, pcServer);
      final a = SyncClient(allowLoopback: true), b = SyncClient(allowLoopback: true);
      addTearDown(a.close);
      addTearDown(b.close);
      await a.connect(peerP, phoneId: phone.clientId);
      await b.connect(peerT, phoneId: tablet.clientId);
      expect(pcServer.activeSessionCount, 2);
    });

    test('`bitti` bir kez yanıtlanır, `finished` olayı yanıttan SONRA gelir; Linux dinlemeye devam eder', () async {
      final peer = await pairTo(phone, pcServer);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      final conn = await c.connect(peer, phoneId: phone.clientId);
      await c.sendDone(conn); // hata fırlatmadan döndü: yanıt alındı
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(pcEvents.where((e) => e.kind == SyncEventKind.finished), hasLength(1));
      expect(pcServer.isRunning, isTrue);
      // Oturum kapandı: aynı bağlantıyla yeni istek geçmez.
      await expectLater(c.missingPhotos(conn, const []), throwsA(isA<SyncException>()));
      // Yeni oturum açılabilir.
      await c.connect(peer, phoneId: phone.clientId);
    });

    test('geçerli oturumla ama BOZUK imzalı `bitti` reddedilir; oturum kapanır, `finished` yok', () async {
      final peer = await pairTo(phone, tabServer);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      final conn = await c.connect(peer, phoneId: phone.clientId);
      final http = HttpClient()..userAgent = null;
      addTearDown(() => http.close(force: true));
      const seq = 1;
      final sealed = sealBytes(
        utf8.encode('{}'),
        SealContext(
          pairingKey: peer.key,
          direction: SealDirection.toReceiver,
          session: conn.session,
          sequence: seq,
          path: SyncPaths.done,
        ),
      );
      final req = await http.postUrl(Uri.parse('http://127.0.0.1:${tabServer.port}${SyncPaths.done}'));
      req.headers
        ..set(SyncHeaders.cipher, syncCipherName)
        ..set(SyncHeaders.session, conn.session)
        ..set(SyncHeaders.sequence, '$seq')
        ..set(
          SyncHeaders.signature,
          requestSignature(List<int>.filled(32, 9),
              method: 'POST', path: SyncPaths.done, session: conn.session, sequence: seq, mediaPath: '', bodyHash: sha256Hex(utf8.encode('{}'))),
        );
      req.contentLength = sealed.length;
      req.add(sealed);
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 401);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(tabEvents.where((e) => e.kind == SyncEventKind.finished), isEmpty);
      expect(tabServer.activeSessionCount, 0, reason: 'imza tutmayınca oturum kapatıldı');
    });

    test('`bitti` imzasızsa (oturumsuz) kabul edilmez', () async {
      final http = HttpClient()..userAgent = null;
      addTearDown(() => http.close(force: true));
      final req = await http.postUrl(Uri.parse('http://127.0.0.1:${tabServer.port}${SyncPaths.done}'));
      req.contentLength = 2;
      req.add(utf8.encode('{}'));
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 401);
      expect(tabEvents.where((e) => e.kind == SyncEventKind.finished), isEmpty);
    });

    test('shouldCloseIdle (saf): etkinlik yoksa ya da aktarım sürüyorsa kapanmaz; 3 dk sonra kapanır', () {
      final now = DateTime(2026, 11, 2, 12);
      const idle = Duration(minutes: 3);
      expect(shouldCloseIdle(lastActivity: null, activeRequests: false, now: now, idle: idle), isFalse);
      expect(shouldCloseIdle(lastActivity: now.subtract(const Duration(minutes: 10)), activeRequests: true, now: now, idle: idle), isFalse);
      expect(shouldCloseIdle(lastActivity: now.subtract(const Duration(minutes: 2, seconds: 59)), activeRequests: false, now: now, idle: idle), isFalse);
      expect(shouldCloseIdle(lastActivity: now.subtract(const Duration(minutes: 3)), activeRequests: false, now: now, idle: idle), isTrue);
    });

    test('boşta kalan oturum süresi dolunca yuvası boşalır (sahte saat)', () async {
      var clock = DateTime(2026, 11, 2, 12);
      final server = SyncServer(
        store: ServerSyncStore(File('${tmp.path}/saat/alici.json')),
        mediaRoot: Directory('${tmp.path}/saat/media'),
        workDir: Directory('${tmp.path}/saat'),
        platform: 'android',
        allowLoopback: true,
        now: () => clock,
        sessionIdle: const Duration(minutes: 3),
        ledger: LedgerExchange(ledger: pc.ledger, schemaVersion: pc.db.schemaVersion, mediaFile: (p) => File('${pc.media.path}/$p')),
      );
      await server.start(port: 0, discoveryPort: null);
      addTearDown(server.dispose);
      final peer = await pairTo(phone, server);
      final c = SyncClient(allowLoopback: true);
      addTearDown(c.close);
      await c.connect(peer, phoneId: phone.clientId);
      expect(server.activeSessionCount, 1);
      clock = clock.add(const Duration(minutes: 2));
      expect(server.activeSessionCount, 1);
      clock = clock.add(const Duration(minutes: 2));
      expect(server.activeSessionCount, 0);
    });
  });
}

/// Hello'da doğru sürümü gösterip asıl isteğe ESKİ sürümü yazan istemci (alıcı tarafı denetimi için).
class _LyingClient extends SyncClient {
  _LyingClient({required this.good}) : super(allowLoopback: true);

  final PeerVersion good;
  var _calls = 0;

  @override
  PeerVersion get ourVersion => _calls++ == 0 ? good : const PeerVersion(appVersion: '9.23.1', schema: 22);
}

QuestionCardsCompanion _card(String id, String photo) => QuestionCardsCompanion.insert(
      id: id,
      status: 'wrong',
      origin: 'independent',
      sourceName: 'x',
      subject: 'TYT Matematik',
      difficulty: 3,
      searchText: '',
      createdAt: DateTime(2026, 11, 2, 9),
      questionImage: Value(photo),
    );
