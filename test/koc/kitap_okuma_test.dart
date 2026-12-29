// MEB kitaplarının okunması: para sınırı, aynı sayfanın iki kez ödenmemesi, kaldığı yerden sürme,
// indirici ve eksik tahmini. Gerçek API'ye ve siteye HİÇ çıkılmaz.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/toplu_api.dart';
import 'package:kocum/features/claude_api/domain/claude_error.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/kitap_deposu.dart';
import 'package:kocum/features/koc/data/kitap_indirici.dart';
import 'package:kocum/features/koc/domain/kitap_okuma.dart';
import 'package:kocum/features/koc/domain/konu_durumu.dart';
import 'package:kocum/features/koc/domain/meb_kitap.dart';
import 'package:kocum/features/koc/kitap_okuma_servisi.dart';
import 'package:kocum/features/koc/presentation/meb_kitaplari_screen.dart';

final _t = DateTime(2026, 12, 29, 12);

String _sonuc(String ad, {String tur = 'succeeded', String dur = 'end_turn', String? metin, int girdi = 54000, int cikti = 4000}) => jsonEncode({
      'custom_id': ad,
      'result': {
        'type': tur,
        if (tur == 'succeeded')
          'message': {
            'stop_reason': dur,
            'usage': {'input_tokens': girdi, 'output_tokens': cikti},
            'content': [
              {'type': 'thinking', 'thinking': '', 'signature': 'x'},
              {
                'type': 'text',
                'text': metin ??
                    jsonEncode({
                      'konular': [
                        {'konu': 'Türev', 'sayfa': 120, 'ozet': 'Anlık değişim oranını bulur.', 'onkosul': ['Limit'], 'hata': ['Zincir kuralını unutmak'], 'kavram': ['teğet']},
                      ],
                    }),
              },
            ],
          },
      },
    });

/// Sahte Claude: gönderilen toplu işlemleri bellekte tutar.
class _Api implements TopluApi {
  bool anahtar = true;
  @override
  Future<bool> anahtarVar() async => anahtar;
  final paketler = <String, List<String>>{};
  final zamanlar = <String, DateTime>{};
  int sayim = 0;
  bool bitti = true;

  /// Bir sonraki gönderimde atılacak hata; [ulasti] ise Claude isteği yine de almıştır.
  ClaudeApiException? hata;
  bool ulasti = false;

  /// Claude gönderilen işlemi bulamıyor (süresi geçti ya da anahtar başka hesabın).
  bool kayip = false;
  String Function(String ad) cevap = _sonuc;

  List<String> get butunIstekler => [for (final l in paketler.values) ...l];

  @override
  Future<int> say(Map<String, Object?> istek) async {
    sayim++;
    expect(istek.containsKey('max_tokens'), isFalse);
    return 20 * 2600 + 1200;
  }

  @override
  Future<String> gonder(File govde, {void Function(int, int)? ilerleme}) async {
    final j = jsonDecode(await govde.readAsString()) as Map;
    final id = 'msgbatch_${paketler.length + 1}';
    final h = hata;
    hata = null;
    if (h == null || ulasti) {
      paketler[id] = [for (final r in j['requests'] as List) r['custom_id'] as String];
      zamanlar[id] = _t.toUtc();
    }
    if (h != null) throw h;
    return id;
  }

  TopluIs _p(String id) => TopluIs(id: id, bitti: bitti, olusturuldu: zamanlar[id], istek: paketler[id]!.length);
  @override
  Future<TopluIs> durum(String paket) async => kayip ? throw ClaudeApiException.fromStatus(404) : _p(paket);
  @override
  Future<List<TopluIs>> liste() async => [for (final id in paketler.keys) _p(id)];
  @override
  Future<List<String>> sonuc(String paket) async => [for (final ad in paketler[paket]!) cevap(ad)];
}

class _Sayfaci implements KitapSayfaci {
  @override
  Future<int> sayfaSayisi(File pdf) async => 90;
  @override
  Future<List<File>> ciz(File pdf, int bas, int son, Directory klasor) async =>
      [for (var i = bas; i <= son; i++) await File('${klasor.path}/s$i.webp').writeAsBytes([i])];
  @override
  Future<void> ekraniAcikTut(bool acik) async {}
}

class _Indirici extends KitapIndirici {
  final inen = <int>[];

  /// MEB'den inmeyen kitaplar.
  final inmeyen = <int>{};
  @override
  Future<File> indir(MebKitap k, Directory klasor, {void Function(int, int?)? ilerleme, bool Function()? dur}) async {
    if (dur?.call() ?? false) throw const KitapInmedi('Durduruldu', kod: 'dur');
    if (inmeyen.contains(k.no)) throw const KitapInmedi('MEB kitabı vermedi', kod: '404');
    inen.add(k.no);
    await klasor.create(recursive: true);
    return File('${klasor.path}/meb_${k.no}.pdf').writeAsString('%PDF-');
  }
}

// --- İndirici için sahte HTTP ---
class _Istemci implements HttpClient {
  _Istemci(this.cevapla);
  final _Yanit Function(Uri u, String? aralik) cevapla;
  final istenen = <(Uri, String?)>[];
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Soru(this, url);
  @override
  set connectionTimeout(Duration? d) {}
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Baslik implements HttpHeaders {
  final m = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) => m[name.toLowerCase()] = '$value';
  @override
  String? value(String name) => m[name.toLowerCase()];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Soru implements HttpClientRequest {
  _Soru(this.c, this.u);
  final _Istemci c;
  final Uri u;
  @override
  final HttpHeaders headers = _Baslik();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async {
    final a = headers.value('range');
    c.istenen.add((u, a));
    return c.cevapla(u, a);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Yanit extends Stream<List<int>> implements HttpClientResponse {
  _Yanit(this.statusCode, this.govde, {Map<String, String> baslik = const {}, this.kop = false}) {
    baslik.forEach(headers.set);
  }
  @override
  final int statusCode;
  final List<int> govde;
  final bool kop;
  @override
  final HttpHeaders headers = _Baslik();
  @override
  int get contentLength => kop ? govde.length + 100 : govde.length;
  @override
  bool get isRedirect => statusCode >= 300 && statusCode < 400;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(govde).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('hesap', () {
    test('sayfa resmi, parça ve sınır', () {
      expect(sayfaJetonu, 43 * 61);
      final l = kitabiBol(41, 204);
      expect((l.length, l.first.bas, l.first.son, l.last.bas, l.last.son), (11, 1, 20, 201, 204));
      expect(l.fold(0, (t, p) => t + p.sayfa), 204);
      for (final p in l) {
        expect(p.sayfa * sayfaJetonu + yonergePayi, lessThan(ucuzIstemSiniri), reason: 'beş kat pahalı fiyata geçilmez');
        expect(KitapParcasi.coz(p.ozelAd)!.ozelAd, p.ozelAd);
        expect(RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(p.ozelAd), isTrue);
      }
    });

    test('28 kitap, 7.552 sayfa; en kötü hâl 6 dolarlık sınırın altında', () {
      expect(mebKitaplari, hasLength(28));
      expect({for (final k in mebKitaplari) k.no}, hasLength(28));
      expect(mebKitaplari.fold(0, (t, k) => t + k.sayfa), 7552);
      final enCok = mebKitaplari.fold(0, (t, k) => t + kitabiBol(k.no, k.sayfa).fold(0, (a, p) => a + p.enCok));
      expect(enCok, lessThan(3 * dolar));
      final tutar = okumaTutari(7552);
      expect(tutar.yaklasik, lessThan(tutar.enCok));
      // İki denemenin ikisi de boşa gitse bile sınır aşılmaz.
      expect(enCok * 2, lessThanOrEqualTo(okumaSiniri));
      printOnFailure('$enCok');
      expect(dolarYaz(1640000000), r'1,64 $');
    });

    test('istek: öğrenci bilgisi yok, sıcaklık yok, resimler sırayla', () {
      final i = kitapIstegi(mebKitaplari.first, const KitapParcasi(41, 1, 2), ['QQ==', 'Qg==']);
      expect(i.keys, unorderedEquals(['model', 'max_tokens', 'output_config', 'system', 'messages']));
      expect(i['model'], claudeHaikuModel);
      final c = ((i['messages'] as List).single as Map)['content'] as List;
      expect([for (final x in c) (x as Map)['type']], ['image', 'image', 'text']);
      expect(sayimIstegi(i).containsKey('max_tokens'), isFalse);
      expect(i.containsKey('max_tokens'), isTrue);
    });
  });

  test('MEB adresi yalnız kendi sunucusundaki kitap dosyasıdır', () {
    expect('${mebPdfAdresi('<a href="https://tymm.meb.gov.tr/upload/brosur/ortak_metin.pdf">x</a><a href="https://tymm.meb.gov.tr/assets/pdf/fizik_2026.pdf">PDF</a>')}', 'https://tymm.meb.gov.tr/assets/pdf/fizik_2026.pdf');
    expect('${mebPdfAdresi('<a href="/assets/pdf/a-b.pdf">')}', 'https://tymm.meb.gov.tr/assets/pdf/a-b.pdf');
    expect(mebPdfAdresi('<a href="/assets/pdf/../x.pdf">'), isNull);
    expect(mebPdfAdresi('yok'), isNull);
  });

  group('indirici', () {
    late Directory d;
    setUp(() async => d = await Directory.systemTemp.createTemp('kitap'));
    tearDown(() => d.delete(recursive: true));
    final k = mebKitaplari.first;
    final pdf = [...ascii.encode('%PDF-1.7'), ...List.filled(500, 7)];
    _Yanit sayfa() => _Yanit(200, utf8.encode('<a href="/assets/pdf/k.pdf">PDF</a>'));

    test('yarıda kopan dosya kaldığı bayttan sürer', () async {
      var kop = true;
      final c = _Istemci((u, a) {
        if (!u.path.endsWith('.pdf')) return sayfa();
        if (kop) return _Yanit(200, pdf.sublist(0, 200), kop: true);
        final b = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(a!)![1]!);
        return _Yanit(206, pdf.sublist(b), baslik: {'content-range': 'bytes $b-${pdf.length - 1}/${pdf.length}'});
      });
      final i = KitapIndirici(istemci: () => c);
      await expectLater(i.indir(k, d), throwsA(isA<KitapInmedi>().having((e) => e.kod, 'kod', 'eksik')));
      kop = false;
      expect(await (await i.indir(k, d)).readAsBytes(), pdf);
      expect(c.istenen.last.$2, 'bytes=200-');
      final n = c.istenen.length;
      await i.indir(k, d);
      expect(c.istenen.length, n, reason: 'inen kitap bir daha inmez');
      expect(d.listSync(), hasLength(1));
    });

    test('başka siteye yönlendirme ve PDF olmayan dosya reddedilir', () async {
      final y = _Istemci((u, a) => _Yanit(302, const [], baslik: {'location': 'https://ornek.com/x.pdf'}));
      await expectLater(KitapIndirici(istemci: () => y).indir(k, d), throwsA(isA<KitapInmedi>().having((e) => e.kod, 'kod', 'yonlendirme')));
      expect(y.istenen, hasLength(1));
      final h = _Istemci((u, a) => u.path.endsWith('.pdf') ? _Yanit(200, utf8.encode('<html>bakım</html>')) : sayfa());
      await expectLater(KitapIndirici(istemci: () => h).indir(k, d), throwsA(isA<KitapInmedi>().having((e) => e.kod, 'kod', 'pdf-degil')));
    });
  });

  group('okuma', () {
    late AppDatabase db;
    late Directory d;
    late _Api api;
    late _Indirici indirici;
    late DateTime simdi;

    ProviderContainer kap() {
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => simdi),
        topluApiProvider.overrideWithValue(api),
        kitapIndiriciProvider.overrideWithValue(indirici),
        kitapSayfaciProvider.overrideWithValue(_Sayfaci()),
        kitapKlasoruProvider.overrideWithValue(() async => d),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      d = await Directory.systemTemp.createTemp('kitap_oku');
      api = _Api();
      indirici = _Indirici();
      simdi = _t;
    });
    tearDown(() async {
      await db.close();
      await d.delete(recursive: true);
    });

    test('tutar ücretsiz hesaplanır; Oku basılmadan hiçbir ücretli istek gitmez', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, 'Önce tutarı hesapla');
      await o.hesapla();
      expect(api.sayim, 1);
      expect(c.read(kitapOkuyucuProvider).olculen, closeTo(2660, 1));
      await o.topla();
      expect(api.paketler, isEmpty);
      expect((await KitapDeposu(db).para()).ayrilan, 0);
    });

    test('hepsi okunur, para gerçek kullanımla yazılır, ikinci Oku yeniden ödemez', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, isNull);
      await o.topla();
      final h = await KitapDeposu(db).hal();
      expect((h.bitenKitap, h.hepsiBitti, h.ayrilan), (28, true, 0));
      expect(api.butunIstekler, hasLength(28 * 5));
      expect(api.butunIstekler.toSet(), hasLength(28 * 5));
      expect(h.harcanan, 28 * 5 * gercekTutar(54000, 4000));
      final once = api.paketler.length;
      await o.oku();
      expect(api.paketler.length, once);
      final n = await KitapDeposu(db).notlar();
      expect(n.first.yer, 'MEB Biyoloji 10 s. 120'.replaceFirst('Biyoloji 10', '${n.first.ders} ${n.first.sinif}'));
      expect(d.listSync().whereType<File>(), isEmpty, reason: 'kitap ve paket dosyası telefonda kalmaz');
    });

    test('durdurunca kalan kitaplar gitmez, devam edince aynı sayfa yeniden gitmez', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      api.cevap = (ad) {
        o.dur();
        return _sonuc(ad);
      };
      await o.oku();
      expect(api.paketler, hasLength(2));
      api.cevap = _sonuc;
      await o.oku();
      expect(api.butunIstekler.toSet().length, api.butunIstekler.length);
      expect(api.butunIstekler, hasLength(28 * 5));
    });

    test('bir kitap inmezse gerisi sürer, sonra yalnız o kitap gider', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      final l = [for (final k in mebKitaplari) k.no];
      indirici.inmeyen.add(l[3]);
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, startsWith('${mebKitabi(l[3])!.ad} alınamadı'));
      expect(api.butunIstekler, hasLength(27 * 5));
      indirici.inmeyen.clear();
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, isNull);
      expect(api.butunIstekler.toSet(), hasLength(28 * 5));
      expect(api.butunIstekler, hasLength(28 * 5));
    });

    test('ard arda iki kitap inmezse okuma durur', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      indirici.inmeyen.addAll([for (final k in mebKitaplari) k.no]);
      indirici.inen.clear();
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, contains('MEB kitabı vermedi'));
      expect(api.paketler, isEmpty);
    });

    test('bulunamayan işlem 29 günden önce yeniden ödenmez; sonra ayrılan para harcanmış sayılıp sıraya girer', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      api.kayip = true;
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, contains('bu anahtarın hesabında bulunamadı'));
      final once = api.paketler.length;
      final p = await KitapDeposu(db).para();
      expect(p.ayrilan, greaterThan(0));
      await o.oku();
      expect(api.paketler, hasLength(once));
      simdi = _t.add(const Duration(days: 30));
      await o.topla();
      final q = await KitapDeposu(db).para();
      expect((q.ayrilan, q.harcanan), (0, p.ayrilan));
      expect((await KitapDeposu(db).hal()).yoldaVar, isFalse);
    });

    test('sınır: en kötü hâl sığmıyorsa istek gitmez', () async {
      final depo = KitapDeposu(db, clock: () => simdi);
      await depo.kur(41, 90);
      final l = await depo.bekleyenler(41);
      final sinir = l.take(3).fold(0, (t, p) => t + p.enCok);
      expect(await depo.ayir(l.sublist(0, 3), sinir: sinir), isTrue);
      expect(await depo.ayir(l.sublist(3, 4), sinir: sinir), isFalse);
      expect(await depo.bekleyenler(41), hasLength(2));
      await depo.gonderildi(l.sublist(0, 3), 'p1');
      await depo.sonucYaz('p1', [for (final p in l.take(3)) PaketSonucu.coz(_sonuc(p.ozelAd))!]);
      final p = await depo.para();
      expect((p.ayrilan, p.harcanan), (0, 3 * gercekTutar(54000, 4000)));
      // Aynı sonuç ikinci kez gelirse para iki kez yazılmaz.
      await depo.sonucYaz('p1', [for (final p in l.take(3)) PaketSonucu.coz(_sonuc(p.ozelAd))!]);
      expect((await depo.para()).harcanan, 3 * gercekTutar(54000, 4000));
      await expectLater(depo.ayir(l.sublist(0, 1)), throwsStateError);
    });

    test('yanıt beklerken kopan istek Claude\'da başladıysa ikinci kez ödenmez', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      api
        ..hata = const ClaudeApiException(ClaudeErrorKind.network, kod: 'yanit-bekleme')
        ..ulasti = true;
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, contains('bağlanılamadı'));
      expect((await KitapDeposu(db).para()).ayrilan, greaterThan(0), reason: 'gitmiş olabilir: para ayrılmış kalır');
      await o.oku();
      expect(api.butunIstekler.toSet().length, api.butunIstekler.length);
      expect(api.butunIstekler, hasLength(28 * 5));
    });

    test('kopan istek Claude\'a ulaşmadıysa üç dakika beklenir, sonra yeniden gider', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      api.hata = const ClaudeApiException(ClaudeErrorKind.timeout, kod: 'yanit-bekleme');
      await o.oku();
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, contains('Üç dakika'));
      expect(api.paketler, isEmpty);
      simdi = _t.add(const Duration(minutes: 4));
      await o.oku();
      expect(api.butunIstekler, hasLength(28 * 5));
    });

    test('Claude reddederse (kredi yok) para ayrılmaz', () async {
      final c = kap();
      final o = c.read(kitapOkuyucuProvider.notifier);
      await o.hesapla();
      api.hata = const ClaudeApiException(ClaudeErrorKind.badRequest, status: 400, kod: 'kredi');
      await o.oku();
      expect(c.read(kitapOkuyucuProvider).hata, contains('kredin bitmiş'));
      final p = await KitapDeposu(db).para();
      expect((p.ayrilan, p.harcanan), (0, 0));
    });

    test('bozuk cevap bir kez daha denenir, sonra bırakılır; harcanan para sayılır', () async {
      final depo = KitapDeposu(db);
      await depo.kur(41, 20);
      for (final (i, tur) in ['succeeded', 'expired'].indexed) {
        final l = await depo.bekleyenler(41);
        expect(l.single.deneme, i);
        await depo.ayir(l);
        await depo.gonderildi(l, 'p$i');
        await depo.sonucYaz('p$i', [PaketSonucu.coz(_sonuc(l.single.ozelAd, tur: tur, dur: 'max_tokens'))!]);
      }
      expect(await depo.bekleyenler(41), isEmpty);
      final h = (await depo.hal()).kitaplar.first;
      expect((h.olmayan, h.bitti), (1, true));
      expect((await depo.para()).harcanan, gercekTutar(54000, 4000), reason: 'süresi geçen istek ücretsizdir');
      await depo.olmayanlariSirala();
      expect(await depo.bekleyenler(41), hasLength(1));
    });

    testWidgets('ekran: önce tutar, sonra Oku', (t) async {
      api.anahtar = false;
      await t.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          topluApiProvider.overrideWithValue(api),
          kitapSayfaciProvider.overrideWithValue(_Sayfaci()),
        ],
        child: const MaterialApp(home: MebKitaplariScreen()),
      ));
      Future<void> otur() async {
        for (var i = 0; i < 5; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      await otur();
      expect(find.text('0/28 kitap, 0/7552 sayfa okundu'), findsOneWidget);
      expect(find.byKey(const Key('kitap-oku')), findsNothing);
      await t.tap(find.byKey(const Key('kitap-hesapla')));
      await otur();
      expect(find.textContaining('Claude API anahtarını gir'), findsOneWidget);
      await t.runAsync(() => KitapDeposu(db).olculenYaz(2660));
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db), topluApiProvider.overrideWithValue(api), kitapSayfaciProvider.overrideWithValue(_Sayfaci())],
        child: const MaterialApp(home: MebKitaplariScreen()),
      ));
      await otur();
      final o = okumaTutari(7552, olculen: 2660);
      expect(find.text('7552 sayfa için yaklaşık ${dolarYaz(o.yaklasik)}, en çok ${dolarYaz(o.enCok)}.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Oku'), findsOneWidget);
      expect(api.paketler, isEmpty);
      await t.pumpWidget(const SizedBox());
      await otur();
    });
  });

  group('eksik tahmini', () {
    KitapNotu n(String konu, {List<String> onkosul = const [], String ders = 'Matematik', int sinif = 11, int sayfa = 1}) =>
        KitapNotu(kitap: 418, ders: ders, sinif: sinif, konu: konu, ozet: 'x', onkosul: onkosul, sayfa: sayfa);
    KonuOlayi o(String konu, KonuOlayTuru tur, {String ders = 'AYT Matematik', int adet = 3}) => KonuOlayi(ders: ders, konu: konu, tur: tur, zaman: _t, adet: adet);

    test('yanlış yapılan konunun önkoşulu: kendisinde de yanlış varsa öne geçer, iyi olan söylenmez', () {
      final d = konuDurumlari([
        o('Türev', KonuOlayTuru.yanlis),
        o('Limit', KonuOlayTuru.yanlis),
        o('Fonksiyonlar', KonuOlayTuru.dogru),
      ], const [], _t);
      final l = eksikTahminleri(d, [n('Türev', onkosul: ['Polinomlar', 'Limit', 'Fonksiyonlar']), n('Limit', sayfa: 90), n('Polinomlar', sinif: 10, sayfa: 40)]);
      expect([for (final e in l) (e.eksik, e.guclu, e.yer)], [('Limit', true, 'MEB Matematik 11 s. 90'), ('Polinomlar', false, 'MEB Matematik 10 s. 40')]);
      expect(l.first.satir, contains('olabilir'));
      expect(eksikTahminleri(d, const []), isEmpty);
    });

    test('ders adları: AYT Edebiyat ile Türk Dili ve Edebiyatı aynı sayılır, başka ders karışmaz', () {
      final notlar = [n('Şiir', ders: 'Türk Dili ve Edebiyatı'), n('Şiir', ders: 'Tarih')];
      expect(uyanNotlar(notlar, ders: 'AYT Edebiyat', konu: 'Şiir').single.ders, 'Türk Dili ve Edebiyatı');
    });

    test('cevap denetimi: uzun metin kısalır, bozuk JSON reddedilir', () {
      final k = mebKitaplari.first;
      expect(kitapNotlariCoz(k, 'olmaz'), isNull);
      expect(kitapNotlariCoz(k, '{"x":1}'), isNull);
      final l = kitapNotlariCoz(k, jsonEncode({'konular': [{'konu': 'Üslü  sayılar', 'sayfa': 0, 'ozet': 'a' * 900, 'onkosul': ['', 'Bölünebilme'], 'hata': [], 'kavram': []}, {'konu': ''}]}))!;
      expect((l.single.konu, l.single.sayfa, l.single.ozet.length), ('Üslü sayılar', null, 400));
      expect(l.single.onkosul, ['Bölünebilme']);
    });
  });
}
