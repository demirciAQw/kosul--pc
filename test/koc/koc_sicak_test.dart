// Önbelleğin sıcak tutulması: kurallar (saf), istek düzeni ve akış (sahte Claude, sahte saat). Gerçek
// Claude çağrısı YOK.
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/app_version.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/claude_coach_model.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/koc/domain/koc_kullanim.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_sicak.dart';
import 'package:kocum/features/koc/domain/koc_v10_baglam.dart';
import 'package:kocum/features/koc/koc_kontrol_koprusu.dart';
import 'package:kocum/features/koc/koc_kontrol_servisi.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

const _key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');
DateTime _t(int s, [int d = 0]) => DateTime(2026, 11, 30, s, d);

class _Claude implements ClaudeTransport {
  final istekler = <Map<String, dynamic>>[];
  int okunan = 15000;
  int tazelemeDurumu = 200;
  bool ag = true;
  List<Map<String, dynamic>> get tazelemeler => [for (final j in istekler) if (j['max_tokens'] == 0) j];
  List<Map<String, dynamic>> get sohbetler => [for (final j in istekler) if (j['max_tokens'] != 0 && !'${j['model']}'.contains('haiku')) j];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    if (!ag) throw const SocketException('ağ yok');
    final j = jsonDecode(request.body) as Map<String, dynamic>;
    istekler.add(j);
    if (j['max_tokens'] == 0) {
      return ClaudeHttpResponse(
        status: tazelemeDurumu,
        headers: const {},
        body: Stream.value(utf8.encode(jsonEncode({
          'content': <Object>[],
          'stop_reason': 'max_tokens',
          'usage': {'input_tokens': 0, 'output_tokens': 0, 'cache_read_input_tokens': okunan, 'cache_creation_input_tokens': 0},
        }))),
      );
    }
    String ev(Map<String, Object?> e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n';
    return ClaudeHttpResponse(
      status: 200,
      headers: const {},
      body: Stream.value(utf8.encode(ev({
            'type': 'message_start',
            'message': {
              'model': 'claude-sonnet-5-5',
              'usage': {
                'input_tokens': 100,
                'output_tokens': 1,
                'cache_creation_input_tokens': 1000,
                'cache_creation': {'ephemeral_5m_input_tokens': 400, 'ephemeral_1h_input_tokens': 600},
              },
            },
          }) +
          ev({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Tamam, ${istekler.length}.'}}) +
          ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 10}}))),
    );
  }
}

class _Kopru extends KontrolKoprusu {
  DateTime? sonraki;
  @override
  Future<void> kur(DateTime? t) async => sonraki = t;
}

/// İstek gövdesinin önbellek işaretine kadar olan başı.
String _bas(Map<String, dynamic> j) {
  Object sade(Object? v) => switch (v) {
        final Map m => {for (final e in m.entries) if (e.key != 'cache_control') '${e.key}': sade(e.value)},
        final List l => [for (final x in l) sade(x)],
        _ => v ?? '',
      };
  final mesajlar = (j['messages'] as List).cast<Map<String, dynamic>>();
  var son = -1;
  for (final (i, m) in mesajlar.indexed) {
    if (jsonEncode(m).contains('"ttl":"1h"')) son = i;
  }
  return jsonEncode([sade(j['model']), sade(j['output_config']), sade(j['tools']), sade(j['system']), for (final m in mesajlar.take(son + 1)) [m['role'], m['content'] is String ? [{'type': 'text', 'text': m['content']}] : sade(m['content'])]]);
}

void main() {
  KocSicak kayit({DateTime? zaman, DateTime? sohbet, bool birSaat = true}) => KocSicak(
        surum: 's', model: 'sonnet', effort: 'medium', anahtar: 'a', kanal: 'ana', mesajId: 'm', kurallar: 'K', yavas: 'Y', turlar: const [KocTur('user', 'x')], //
        zaman: zaman ?? _t(10), sohbet: sohbet ?? _t(10), birSaat: birSaat,
      );

  group('kurallar', () {
    test('50 dakikada bir, önbellek ölmeden; son sohbetten 16 saat sonra biter', () {
      expect(sonrakiTazeleme(kayit(), _t(10, 5)), _t(10, 50));
      expect(sonrakiTazeleme(kayit(), _t(10, 52)), _t(10, 53), reason: 'gecikti ama önbellek duruyor');
      expect(sonrakiTazeleme(kayit(), _t(10, 57)), isNull);
      expect(sonrakiTazeleme(kayit(), _t(12)), isNull);
      expect(sonrakiTazeleme(kayit(sohbet: _t(10).subtract(const Duration(hours: 16))), _t(10, 5)), isNull);
      expect(sonrakiTazeleme(kayit(birSaat: false), _t(10, 1)), isNull);
      expect(sonrakiTazeleme(null, _t(10)), isNull);
      expect(kayit(birSaat: false).sicak(_t(10, 4)), isTrue);
      expect(kayit(birSaat: false).sicak(_t(10, 6)), isFalse);
      expect(kayit().sicak(_t(9)), isFalse, reason: 'telefonun saati geri alındı');
    });

    test('kayıt JSON gidiş dönüşü', () {
      final s = KocSicak.fromJson(jsonDecode(jsonEncode(kayit().toJson())) as Map<String, Object?>);
      expect((s.zaman, s.sohbet, s.yavas, s.turlar.single.metin, s.birSaat, s.pencereIlk), (_t(10), _t(10), 'Y', 'x', true, null));
    });

    test('telefon üç kez kaçırırsa üç gün denenmez; Claude reddederse bu sürümde denenmez', () {
      var d = const SicakDurum();
      for (var i = 0; i < 3; i++) {
        expect(d.calisir(_t(10 + i), 's'), isTrue);
        d = d.kacti(_t(10 + i));
      }
      d = SicakDurum.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, Object?>);
      expect(d.calisir(_t(13), 's'), isFalse);
      expect(d.calisir(_t(12).add(const Duration(days: 3)), 's'), isTrue);
      expect(d.kacti(_t(12).add(const Duration(days: 3))).calisir(_t(13).add(const Duration(days: 3)), 's'), isFalse, reason: 'moladan sonra tek hak');
      expect(d.tuttu().calisir(_t(13), 's'), isTrue);
      expect(const SicakDurum().reddedildi('s').calisir(_t(13), 's'), isFalse);
      expect(const SicakDurum().reddedildi('s').calisir(_t(13), 's2'), isTrue);
    });

    test('pencere sıcakken kaymaz; çok uzayınca ya da başı değişince kayar', () {
      List<KocMesaj> l(int n, {int boy = 10}) => [for (var i = 0; i < n; i++) KocMesaj(id: 'm$i', rol: i.isEven ? 'ogrenci' : 'koc', metin: 'x' * boy, zaman: _t(8).add(Duration(minutes: i)))];
      expect(sicakPencere(l(45), 'm0', adim: 10), 0);
      expect(sicakPencere(l(45), 'm10', adim: 10), 10);
      expect(sicakPencere(l(61), 'm0', adim: 10), isNull);
      expect(sicakPencere(l(45, boy: 1000), 'm0', adim: 10), isNull);
      expect(sicakPencere(l(45).skip(1).toList(), 'm10', adim: 10), isNull, reason: 'araya silme girdi');
      expect(sicakPencere(l(45), 'yok', adim: 10), isNull);
      expect(sicakPencere(l(45), null, adim: 10), isNull);
    });

    test('değişen bölüm güncel hâliyle söylenir; bilgi silinirse baştan yazılır', () {
      const e = '## Hedef\n- a\n\n## Yapılacaklar\n- kimya\n- fizik\n\n## Konu durumu\n- x';
      expect(yavasGuncelle(e, e), '');
      final g = yavasGuncelle(e, '## Hedef\n- a\n- b\n\n## Yapılacaklar\n- fizik\n\n## Konu durumu\n- x\n\n## Uzun vadeli görevler\n- kitap')!;
      expect(g, 'Yeni, Hedef\n- b\n\n(GÜNCEL yazan bölümün yukarıdaki eski hâli geçersizdir.)\n\n## Yapılacaklar · GÜNCEL\n- fizik\n\n## Uzun vadeli görevler\n- kitap');
      expect(yavasGuncelle(e, '## Hedef\n- a\n\n## Konu durumu\n- x'), contains('## Yapılacaklar · GÜNCEL\n(artık boş)'));
      expect(yavasGuncelle(e, e.replaceFirst('- a', '- c')), isNull);
      expect(yavasGuncelle(e, '$e\n- ${'z' * 7000}'), isNull);
      expect(yavasGuncelle('## Bu sohbetin eskisi\n(özeti yok; bak)', '## Bu sohbetin eskisi\n- olgu'), contains('- olgu'));
    });

    test('tutar: bir saatlik ve beş dakikalık yazma ayrı; işlerin adı', () {
      const t = KocToken(cacheCreation: 1000, cacheSaat: 600);
      expect(kocTutar(t, model: claudeSonnetModel, birSaat: true), 600 * 4 + 400 * 2.5);
      expect(tutarMetni(2345), '0,2 sent');
      expect(tutarMetni(1240000), '1,24 \$');
    });
  });

  group('istek', () {
    final m = ClaudeCoachModel(client: ClaudeClient(), anahtar: () async => _key);
    const arac = ClaudeToolDef(name: 'a', description: 'd', inputSchema: {'type': 'object'});
    KocIstek kur(List<KocTur> t) => KocIstek(kurallar: 'K', degisken: 'saat', yavas: 'Y', birSaat: true, mesajlar: t, araclar: const [arac]);
    Map<String, dynamic> j(ClaudeRequest r) => jsonDecode(r.body) as Map<String, dynamic>;

    test('tazeleme sohbet isteğinin başıyla aynı, cevapsız ve akışsız', () {
      const t = [KocTur('user', 'a'), KocTur('assistant', 'b'), KocTur('user', 'c')];
      final s = j(m.istekKur(_key, kur(t))), z = j(m.tazeleKur(_key, kur(t)));
      expect(_bas(z), _bas(s));
      expect(z['tools'], s['tools']);
      expect((z['max_tokens'], z['stream'], z.containsKey('fallbacks'), z.containsKey('cache_control')), (0, false, false, false));
      expect(jsonEncode(z), isNot(contains('saat')));
    });

    test('fotoğraflı mesaj uzun önbelleğe yazılmaz; en çok 4 işaret', () {
      const g = KocGorsel(mediaType: 'image/jpeg', base64: 'AAA');
      final t = [const KocTur('user', 'a'), const KocTur('assistant', 'b'), const KocTur('user', 'c').gorselli(const [g])];
      final s = j(m.istekKur(_key, kur(t)));
      final ms = (s['messages'] as List).cast<Map<String, dynamic>>();
      expect(((ms[1]['content'] as List).single as Map)['cache_control'], {'type': 'ephemeral', 'ttl': '1h'});
      expect(((ms[2]['content'] as List).last as Map)['cache_control'], {'type': 'ephemeral'});
      expect(RegExp('cache_control').allMatches(jsonEncode(s)).length, 4);
      final adim = j(m.istekKur(_key, kur(t), ekMesajlar: const [ClaudeChatMessage('assistant', 'x'), ClaudeChatMessage('user', 'y')]));
      expect(RegExp('cache_control').allMatches(jsonEncode(adim)).length, 4);
      final z = j(m.tazeleKur(_key, kur(ClaudeCoachModel.sicakTurlar(t))));
      expect(_bas(z), _bas(s));
      expect((z['messages'] as List).last, {'role': 'user', 'content': '.'}, reason: 'konuşma koçun sözüyle bitemez');
      expect(jsonEncode(z), isNot(contains('AAA')));
    });
  });

  group('akış', () {
    late AppDatabase db;
    late _Claude claude;
    late _Kopru kopru;
    late File dosya;
    var simdi = _t(10);

    /// Her çağrı uygulamanın yeniden açılması gibidir: bellek boş, dosya ve veritabanı durur.
    ProviderContainer ac({bool android = true}) {
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: claude)),
        clockProvider.overrideWithValue(() => simdi),
        kocBildirimAktifProvider.overrideWithValue(android),
        kocMesajVarsayilanAcikProvider.overrideWithValue(true),
        kocSicakDosyaProvider.overrideWithValue(dosya),
        kontrolKoprusuProvider.overrideWithValue(kopru),
      ]);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      addTearDown(c.dispose);
      return c;
    }

    Future<void> yaz(ProviderContainer c, String m) async {
      await c.read(kocAyarlarProvider.future);
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m);
      expect(c.read(kocSohbetDenetleyiciProvider).hata, isNull);
    }

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      claude = _Claude();
      kopru = _Kopru();
      simdi = _t(10);
      final d = Directory.systemTemp.createTempSync('sicak');
      dosya = File('${d.path}/koc_sicak.json');
      await KocMesajAyarYaz(db).kapat();
      addTearDown(() async {
        await db.close();
        d.deleteSync(recursive: true);
      });
    });

    test('ara verince önbellek tazelenir; uygulama yeniden açılsa da istek aynı başla sürer', () async {
      await YapilacakDeposu(db, clock: () => simdi).ekle(baslik: 'Kimya testi', tur: YapilacakTuru.odev);
      final a = ac();
      await yaz(a, 'selam');
      await a.read(kontroluKurProvider)();
      expect(kopru.sonraki, _t(10, 50));
      simdi = _t(10, 50);
      final b = ac();
      expect(await b.read(kocVakitProvider)(), (ne: 'hazır tutuldu', planla: false));
      expect(_bas(claude.tazelemeler.single), _bas(claude.sohbetler.single));
      await b.read(kocVakitSonrasiProvider)(planla: false);
      expect(kopru.sonraki, _t(11, 40));
      final d = await b.read(kocHarcamaDokumuProvider.future);
      expect({for (final x in d) x.isi: x.bugun}, {KocIsi.sohbet: 100 * 2 + 10 * 10 + 600 * 4 + 1000, KocIsi.hazir: 1500});

      // Arada yapılacak bitti: seyrek bağlam aynı kalır, güncel hâli sonda söylenir.
      final y = (await YapilacakDeposu(db).hepsi()).single;
      await YapilacakDeposu(db, clock: () => simdi).isaretle(y, true);
      simdi = _t(11, 30);
      await yaz(ac(), 'yeniden geldim');
      final iki = claude.sohbetler.last;
      expect(iki['system'], claude.sohbetler.first['system']);
      expect(jsonEncode((iki['messages'] as List).last), contains('Yapılacaklar · GÜNCEL'));
    });

    test('ders saatinde yalnız tazeleme; öğrenciye bir şey gitmez', () async {
      await TakvimDeposu(db).ekle(tur: TakvimTuru.ders, baslik: 'Ders', gunler: haftaIci, baslangicDk: 540, bitisDk: 900);
      final a = ac();
      await a.read(kocAyarDeposuProvider).mesajYaz(const KocMesajAyarlari());
      await yaz(a, 'selam');
      await a.read(kontroluKurProvider)();
      expect(kopru.sonraki, _t(10, 50));
      simdi = _t(10, 50);
      final n = (await a.read(kocSohbetDeposuProvider).hepsi()).length;
      expect(await ac().read(kocVakitProvider)(), (ne: 'hazır tutuldu', planla: false));
      expect((await a.read(kocSohbetDeposuProvider).hepsi()).length, n);
    });

    test('geç kalan, gizlenen, silinen, sınırı dolan ve ayarı değişen istek bir daha gitmez', () async {
      Future<String?> dene(Future<void> Function(ProviderContainer c) once, {DateTime? an}) async {
        simdi = _t(10);
        final c = ac();
        await yaz(c, 'selam');
        await once(c);
        simdi = an ?? _t(10, 50);
        final n = claude.tazelemeler.length;
        final r = await c.read(kocTazeleProvider)();
        expect(claude.tazelemeler, hasLength(n), reason: r);
        expect(await c.read(kocSicakDeposuProvider).oku(), isNull, reason: r);
        return r;
      }

      expect(await dene((_) async {}, an: _t(11, 5)), contains('geç kaldı'));
      expect(await dene((c) async => c.read(kocGizliDeposuProvider).ekle('koc_hakkimda', 'x')), contains('gizlenenler'));
      expect(await dene((c) async => c.read(kocSohbetDeposuProvider).hepsiniSil({(await c.read(kocSohbetDeposuProvider).hepsi()).lastWhere((m) => m.rol == 'ogrenci').id})), contains('sohbet değişti'));
      expect(await dene((c) => c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(model: KocModelSecimi.opus))), contains('ayar değişti'));
      expect(await dene((c) => c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(hazir: false))), contains('kapalı'));
      expect(
          await dene((c) async {
            await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari());
            await c.read(kocKullanimDeposuProvider).ekle(const KocToken(output: 60000), model: claudeSonnetModel);
          }),
          contains('sınır'));
    });

    test('ağ yoksa önbellek ölene kadar yeniden denenir', () async {
      final c = ac();
      await yaz(c, 'selam');
      simdi = _t(10, 50);
      claude.ag = false;
      expect(await c.read(kocTazeleProvider)(), 'hazır tutulamadı');
      expect(await c.read(kocTazelemeAniProvider)(), _t(10, 51));
      claude.ag = true;
      simdi = _t(10, 51);
      expect(await c.read(kocTazeleProvider)(), 'hazır tutuldu');
    });

    for (final (ad, kur) in [
      ('Claude kabul etmezse', (_Claude x) => x.tazelemeDurumu = 400),
      ('önbellek tutmazsa', (_Claude x) => x.okunan = 0),
    ]) {
      test('$ad bir daha denenmez, eski düzen sürer', () async {
        kur(claude);
        final c = ac();
        await yaz(c, 'selam');
        simdi = _t(10, 50);
        await c.read(kocTazeleProvider)();
        expect(claude.tazelemeler, hasLength(1));
        expect((await c.read(kocSicakDeposuProvider).durum()).calisir(simdi, kocumAppVersion), isFalse);
        simdi = _t(15);
        await yaz(c, 'yine ben');
        expect(await c.read(kocTazelemeAniProvider)(), isNull);
        simdi = _t(15, 50);
        await c.read(kocTazeleProvider)();
        expect(claude.tazelemeler, hasLength(1));
      });
    }

    test('telefon vaktinde uyandırmadıysa sohbet bunu sayar; üçüncüden sonra beş dakikalık önbellek seçilebilir', () async {
      final c = ac();
      for (var i = 0; i < 4; i++) {
        simdi = _t(8 + i * 3);
        await yaz(c, 'mesaj $i');
      }
      expect((await c.read(kocSicakDeposuProvider).durum()).kacan, 3);
      expect(await c.read(kocTazelemeAniProvider)(), isNull);
    });

    test('Android dışında hazır tutulmaz', () async {
      final c = ac(android: false);
      await yaz(c, 'selam');
      simdi = _t(12);
      await yaz(c, 'yine');
      expect((await c.read(kocSicakDeposuProvider).durum()).kacan, 0);
    });
  });
}

/// Kontrol mesajları kapalı başlar: bu testler yalnız hazır tutmaya bakar.
class KocMesajAyarYaz {
  KocMesajAyarYaz(this.db);
  final AppDatabase db;
  Future<void> kapat() => db.into(db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocMesajAnahtari, metaValue: const KocMesajAyarlari(kontrol: false).toJson()));
}
