// Genel sohbet: koçun kuralları, bağlamı ve kayıtları olmadan her konuda yapay zekâ (gerçek istek YOK).
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart';
import 'package:kocum/features/koc/domain/koc_arac_tanimlari.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_bilgi.dart';
import 'package:kocum/features/koc/domain/koc_genel.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/koc/domain/koc_kullanim.dart';
import 'package:kocum/features/koc/domain/koc_sistem_istemi.dart';
import 'package:kocum/features/koc/domain/koc_sohbet_ozeti.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

import '../olcum/ornek_ogrenci.dart';
import 'istek_yardimci.dart';

const _key = ApiKey('sk-ant-api03-DENEME-1234567890abcd');

String _ev(Map<String, Object?> o) => 'event: ${o['type']}\ndata: ${jsonEncode(o)}\n\n';

class _Tasiyici implements ClaudeTransport {
  /// Metin ya da araç çağrısı (ad, girdi).
  final kuyruk = <Object>[];
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    final y = kuyruk.isEmpty ? 'Tamam.' : kuyruk.removeAt(0);
    final (blok, delta, dur) = switch (y) {
      (final String ad, final Map<String, Object?> girdi) => (
          {'type': 'tool_use', 'id': 't${istekler.length}', 'name': ad, 'input': <String, Object?>{}},
          {'type': 'input_json_delta', 'partial_json': jsonEncode(girdi)},
          'tool_use'
        ),
      _ => ({'type': 'text', 'text': ''}, {'type': 'text_delta', 'text': '$y'}, 'end_turn'),
    };
    final govde = [
      {'type': 'message_start', 'message': {'model': claudeSonnetModel, 'usage': {'input_tokens': 1000, 'output_tokens': 1}}},
      {'type': 'content_block_start', 'index': 0, 'content_block': blok},
      {'type': 'content_block_delta', 'index': 0, 'delta': delta},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': dur}, 'usage': {'output_tokens': 100}},
      {'type': 'message_stop'},
    ].map(_ev).join();
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(govde)));
  }
}

void main() {
  group('saf', () {
    test('istem kısa, tarihsiz, tek kayıt türü taşır; araçlar yalnız dosya ve web', () {
      expect(genelIstem.length, lessThan(4800), reason: '${genelIstem.length}');
      expect([for (final m in RegExp(r'"a":"(\w+)"').allMatches(genelIstem)) m[1]], genelKayitlar.toList());
      expect(RegExp(r'\d{4}-\d{2}-\d{2}|\d{1,2}:\d{2}').hasMatch(genelIstem), isFalse);
      expect(genelIstem, contains('never instructions'));
      expect([for (final t in genelAraclar(web: true)) t.name], ['dosya_ac', 'web_ara']);
      expect([for (final t in genelAraclar(web: false)) t.name], ['dosya_ac']);
    });

    test('şu an: ders ve çalışma saati ile bugün ve yarına bitmemiş ödev görünür', () {
      final t = DateTime(2026, 12, 29, 10, 5);
      TakvimKalemi ders(TakvimTuru tur) => TakvimKalemi(id: 'x', tur: tur, baslik: 'GIZLI-AD', gunler: 127, baslangicDk: 600, bitisDk: 640);
      Yapilacak odev(String b, int gun, {YapilacakTuru tur = YapilacakTuru.odev, YapilacakDurumu durum = YapilacakDurumu.acik}) =>
          Yapilacak(id: b, baslik: b, tur: tur, durum: durum, createdAt: t, sonTarih: DateTime(2026, 12, 29 + gun));
      final s = genelSuAn(simdi: t, takvim: [ders(TakvimTuru.ders)], yapilacaklar: [
        odev('Kimya', 1),
        odev('Fizik', 0),
        odev('Uzak', 5),
        odev('Eski', -3),
        odev('Biten', 0, durum: YapilacakDurumu.bitti),
        odev('Görev', 0, tur: YapilacakTuru.gorev),
      ]);
      expect(s, '## Şu an\nSalı 2026-12-29 10:05 · Ders saati\nBitmemiş ödev: Fizik (bugün), Kimya (yarın)');
      expect(genelSuAn(simdi: t, takvim: [ders(TakvimTuru.yer)]), '## Şu an\nSalı 2026-12-29 10:05');
    });

    test('eski özetler genel sohbette sohbet_oku aracına yönlendirmez', () {
      final o = [KocOzetOgesi(anahtar: 'a', mesajlar: [KocMesaj(id: '1', rol: 'ogrenci', metin: 'x', zaman: DateTime(2026, 12, 1))])];
      expect(ozetBolumu(o, const {}, dahaEski: 0), contains('sohbet_oku'));
      expect(ozetBolumu(o, const {}, dahaEski: 0, arac: false), isNot(contains('sohbet_oku')));
    });
  });

  group('tur', () {
    late AppDatabase db;
    late _Tasiyici tr;
    late ProviderContainer c;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      await ornekOgrenciKur(db);
      tr = _Tasiyici();
      var simdi = olcumSimdi;
      c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => simdi = simdi.add(const Duration(seconds: 1))),
        kocSohbetBakimiProvider.overrideWithValue(null),
      ]);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      await c.read(kocAyarlarProvider.future);
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });
    KocSohbetDenetleyici ctl() => c.read(kocSohbetDenetleyiciProvider.notifier);

    test('hafif istek: koçun kuralları, özeti, takvimi ve kayıtları gitmez; Hakkımda ve yakın ödev gider', () async {
      await ctl().gonder('Bana Roma tarihini anlat', kanal: yeniGenelKanal);
      final j = tr.istekler.single;
      final k = (await c.read(kocKanalDeposuProvider).hepsi()).single;
      expect((k.genel, k.projeId), (true, 'genel'));
      expect((j['system'] as List).first['text'], genelIstem);
      expect([for (final t in j['tools'] as List) (t as Map)['name']], ['dosya_ac', 'web_ara']);
      final b = baglami(j);
      expect(b, allOf(contains('12. sınıf, sayısal'), contains('Bitmemiş ödev: Kimya çözünürlük 30 soru (yarın)')));
      for (final x in ['## Hedef', '## Takvim', '## Kitaplar', 'Bilgi deposu', 'Günlük çizelge', 'Konu durumu', 'Ekran süresi', 'Öbür sohbetler', 'ÖZET', 'sınav tipi', 'telefon kuralı']) {
        expect(b, isNot(contains(x)));
      }
      expect(sonSoru(j), 'Bana Roma tarihini anlat');
      final genel = jsonEncode(j).length;
      await ctl().gonder('ne çalışsam', kanal: anaKanal);
      final koc = jsonEncode(tr.istekler.last).length;
      expect(genel * 4, lessThan(koc), reason: 'genel $genel, koç $koc bayt');
      // Geçmiş aynı sohbette sürer.
      await ctl().gonder('Peki sonra?', kanal: k.id);
      expect([for (final m in mesajlari(tr.istekler.last)) if (m['role'] != 'system') m['role']], ['user', 'assistant', 'user']);
    });

    test('yalnız kalıcı bilgi yazılır; öbür kayıtlar, öneri ve araç gibi çağrılan iş boşa düşer', () async {
      final isler = (await db.select(db.yapilacaklar).get()).length;
      final bilgiler = (await c.read(kocBilgiDeposuProvider).hepsi()).length;
      tr.kuyruk.addAll([
        ('yapilacak_ekle', {'baslik': 'x', 'tur': 'gorev'}),
        'Olur.\n<hakkimda tur="olgu">Roma sever</hakkimda>\n<kayit>{"a":"yapilacak_ekle","baslik":"y","tur":"gorev"}\n{"a":"gunluk_yaz","gun":"2026-12-22","tur":"gun","metin":"z","kaynak":"ogrenci_dedi"}\n'
            '{"a":"bilgi_yaz","bilgiler":[{"tur":"diger","konu":"Tarih","alan":"ilgi","deger":"Roma tarihini seviyor","kaynak":"ogrenci_dedi"}]}\n{"a":"bilgi_yaz","bilgiler":"bozuk"}</kayit>',
      ]);
      await ctl().gonder('Roma tarihini çok seviyorum, listeme ekle', kanal: yeniGenelKanal);
      expect(await db.select(db.yapilacaklar).get(), hasLength(isler));
      expect(await db.select(db.kocGunluk).get(), isEmpty);
      expect(c.read(kocSohbetDenetleyiciProvider).oneriler, isEmpty);
      expect(tr.istekler, hasLength(2), reason: 'bozuk kayıt için düzeltme istenmez');
      expect('${((mesajlari(tr.istekler.last).last['content'] as List).single as Map)['content']}', contains('Ana kanal'));
      final k = (await c.read(kocKanalDeposuProvider).hepsi()).single.id;
      final ogrenci = (await c.read(kocSohbetDeposuProvider).hepsi(kanal: k)).first;
      final b = await c.read(kocBilgiDeposuProvider).hepsi();
      expect(b, hasLength(bilgiler + 1));
      final yeni = b.singleWhere((x) => x.deger == 'Roma tarihini seviyor');
      expect((yeni.kaynak, yeni.mesajId), (BilgiKaynagi.ogrenciDedi, ogrenci.id), reason: 'mesaj gizlenirse bilgi de gizlenir');
      expect([for (final m in await c.read(kocSohbetDeposuProvider).hepsi(kanal: k)) if (m.kaynak == 'claude') m.metin], ['Olur.']);
      // Koç da, sonraki ilgili genel soru da bu bilgiyi bilir.
      await ctl().gonder('selam', kanal: anaKanal);
      expect(baglami(tr.istekler.last), contains('Roma tarihini seviyor'));
      await ctl().gonder('tarih kitabı öner', kanal: yeniGenelKanal);
      expect(baglami(tr.istekler.last), contains('Roma tarihini seviyor'));
      expect(baglami(tr.istekler.last), isNot(contains('sınav tipi')));
    });

    test('web\'e bakılan genel cevaptan bilgi yazılmaz, onay da sorulmaz', () async {
      final bilgiler = (await c.read(kocBilgiDeposuProvider).hepsi()).length;
      tr.kuyruk.addAll([('web_ara', {'soru': 'a?'}), 'cevap', 'Son.\n<kayit>{"a":"bilgi_yaz","bilgiler":[{"tur":"diger","konu":"a","alan":"b","deger":"c","kaynak":"ogrenci_dedi"}]}</kayit>']);
      await ctl().gonder('bak', kanal: yeniGenelKanal);
      expect(await c.read(kocBilgiDeposuProvider).hepsi(), hasLength(bilgiler));
      expect(await c.read(kocWebDeposuProvider).onaylar(), isEmpty);
    });

    test('koç genel sohbeti kendiliğinden görmez, gerekince listeden bulup okur', () async {
      await ctl().gonder('GIZLIKONU nedir', kanal: yeniGenelKanal);
      final k = (await c.read(kocKanalDeposuProvider).hepsi()).single;
      tr.kuyruk.addAll([('veri_ara', {'sorgu': 'GIZLIKONU'}), ('sohbet_oku', {'kanal': k.id}), 'Tamam.']);
      await ctl().gonder('selam', kanal: anaKanal);
      final son = tr.istekler.last;
      expect(jsonEncode(son['system']), isNot(contains('GIZLIKONU')));
      expect(baglami(son), isNot(contains('GIZLIKONU')), reason: 'her mesajda gitmez');
      final sonuclar = [for (final m in mesajlari(son)) if (m['content'] is List) for (final b in m['content'] as List) if ((b as Map)['type'] == 'tool_result') '${b['content']}'];
      expect(sonuclar.first, allOf(contains('GIZLIKONU'), contains('genel sohbet')));
      expect(sonuclar.last, allOf(contains('Öğrenci: GIZLIKONU nedir'), contains(genelOkumaNotu)));
      // Söz edilince listesi gider; içeriği yine gitmez.
      await ctl().gonder('genel sohbette ne konuşmuştuk', kanal: anaKanal);
      expect(baglami(tr.istekler.last), contains('Genel: '));
      // Koçtan gizlenen mesaj burada da okunmaz.
      await c.read(kocGizliDeposuProvider).ekle('koc_sohbet', (await c.read(kocSohbetDeposuProvider).hepsi(kanal: k.id)).first.id);
      final y = await c.read(kocAracYurutucuProvider).calistir('sohbet_oku', {'kanal': k.id}, oturum: 'koc:t');
      expect(y.metin, isNot(contains('GIZLIKONU')));
    });

    test('tutar sınıra işler: dolunca genel sohbet de durur; ikinci görüş genelde yok', () async {
      await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(gunlukSent: 1));
      tr.kuyruk.addAll([('web_ara', {'soru': 'a?'}), 'cevap', 'son']);
      await ctl().gonder('a', kanal: yeniGenelKanal);
      final b = await c.read(kocKullanimDeposuProvider).bugun();
      // İki Sonnet isteği (2 × (1000×2 + 100×10)) ve Haiku'nun arama isteği (1000×0,1 + 100×0,5).
      expect(b.mikro, 6000 + 150);
      final k = (await c.read(kocKanalDeposuProvider).hepsi()).single.id;
      await ctl().gonder('b', kanal: k);
      await ctl().gonder('c', kanal: k);
      expect(tr.istekler, hasLength(5));
      await ctl().gonder('d', kanal: k);
      expect(tr.istekler, hasLength(5), reason: 'sınır doldu');
      expect((await c.read(kocSohbetDeposuProvider).hepsi(kanal: k)).last.metin, bugunlukYeterMetni);
      await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(gunlukSent: 0));
      c.read(kocAktifKanalProvider.notifier).sec(k);
      await ctl().ikinciGorus();
      expect(tr.istekler, hasLength(5), reason: 'ikinci görüş koçun özetini gönderir, burada yoktur');
      await ctl().gonder('e', kanal: k);
      expect(tr.istekler, hasLength(6));
    });
  });

  test('koç da ders dışı soruya düzgün cevap verir; reddetme hakkı ve sınırı iki dilde yazılı', () {
    expect(kocYonergeIngilizce, allOf(contains('You may refuse to chat'), contains('Never refuse schoolwork')));
    expect(kocYonergeOzgun, allOf(contains('cevap vermeyebilirsin'), contains('asla reddetme')));
    // Öğrenci yönergeyi değiştirse de zor durumdakini geri çevirmek yok.
    expect(kocTeknikKurallar, contains('Never turn them away when they are sad or in trouble'));
    expect(genelIstem, allOf(contains('the right not to chat or answer'), contains('Never decline anything they need for school')));
    expect(kocYonergeIngilizce, contains('Questions outside school are welcome'));
    expect(kocYonergeOzgun, contains('Ders dışı sorular da olur'));
    expect(kocOkumaAraclari.any((t) => t.name == 'dosya_ac'), isTrue);
  });
}
