// Koça ne gittiğini telefonun seçmesi, telefonun kendi cevapladıkları ve eksik parçanın sonradan
// alınması. Gerçek Claude çağrısı YOK.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/alarm/alarm_providers.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_rehber.dart';
import 'package:kocum/features/koc/domain/koc_secim.dart';
import 'package:kocum/features/koc/domain/koc_yerel_cevap.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/takvim/takvim_providers.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';
import 'package:kocum/features/yapilacaklar/yapilacak_providers.dart';

import 'istek_yardimci.dart';

const _key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');
// 2026-12-23 Çarşamba.
final _simdi = DateTime(2026, 12, 23, 17);

String _sse(List<Map<String, Object?>> l) => [for (final e in l) 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n'].join();
Map<String, Object?> get _bas => {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 1, 'output_tokens': 1}}};
String _metin(String m) => _sse([
      _bas,
      {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
      {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': m}},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 1}},
      {'type': 'message_stop'},
    ]);
String _oku(String ad, Map<String, Object?> g) => _sse([
      _bas,
      {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'tool_use', 'id': 'toolu_$ad', 'name': 'oku', 'input': <String, Object?>{}}},
      {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'input_json_delta', 'partial_json': jsonEncode({'ad': ad, 'girdi': g})}},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 1}},
      {'type': 'message_stop'},
    ]);

class _Tasiyici implements ClaudeTransport {
  final kuyruk = <String>[];
  final istekler = <Map<String, dynamic>>[];
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(jsonDecode(request.body) as Map<String, dynamic>);
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(kuyruk.isEmpty ? _metin('Tamam.') : kuyruk.removeAt(0))));
  }
}

String _aracSonucu(Map<String, dynamic> j) => jsonEncode(mesajlari(j).last['content']);

void main() {
  group('seçim', () {
    test('günlük söz kısa gider; plan, soru, uyku ve telefon kendi rehber ve raporlarını getirir', () {
      for (final m in ['biraz sıkıldım ya', 'geçmedik daha. cumaya 40 soru verdi hoca', 'tamam kimyaya başlıyorum', 'matematikte türev uygulamaları devam etti']) {
        final g = gerekenler(m);
        expect([...g.rehber, ...g.rapor], isEmpty, reason: m);
      }
      final plan = gerekenler('haftasonu için plan yapar mısın');
      expect(plan.rehber, contains(KocRehberi.plan));
      expect(plan.rapor, containsAll({KocRaporu.yapilacaklar, KocRaporu.calisma, KocRaporu.konular, KocRaporu.olcumler, KocRaporu.takvim}));
      expect(gerekenler('Bunu YAPAMADIM', ekler: const ['koc/a.jpg']).rehber, contains(KocRehberi.soru));
      expect(gerekenler('', ekler: const ['koc/a.jpg']).rehber, {KocRehberi.soru});
      expect(gerekenler('', ekler: const ['koc/a.pdf']).rehber, {KocRehberi.dosya});
      expect(gerekenler('23 30 da yattım').rehber, {KocRehberi.uyku});
      expect(gerekenler('bugün çok telefona baktım').rapor, contains(KocRaporu.ekran));
      expect(gerekenler('kimyada hâlâ zayıfım').rapor, containsAll({KocRaporu.konular, KocRaporu.olcumler}));
      expect(gerekenler('22 10 a alarm kurar mısın kitap okuycam').rehber, {KocRehberi.alarm});
      expect(gerekenler('kimya bitti 26 doğru 4 yanlış').rehber, {KocRehberi.plan}, reason: 'çalışma saatinin sonucu');
    });

    test('gündelik sözler doğru rehberi getirir', () {
      for (final (m, r) in [
        ('integral sorusunda takıldım', KocRehberi.soru),
        ('neden b şıkkı', KocRehberi.soru),
        ('dünkü yanlışlarıma bakalım', KocRehberi.soru),
        ('pazar 2 de matematik koy', KocRehberi.plan),
        ('etüdü yapamadım uyuyakaldım', KocRehberi.plan),
        ('hangi derse çalışsam', KocRehberi.plan),
        ('sabah 6 da çalar saat kur', KocRehberi.alarm),
        ('bu dönem paragraf kitabını bitirmek istiyorum', KocRehberi.hedef),
        ('ders programım değişti', KocRehberi.takvim),
        ('okuldan çıkış saatim değişti', KocRehberi.takvim),
        ('ders notu atıyorum', KocRehberi.dosya),
        ('su içmemi takip edelim', KocRehberi.tablo),
        ('bugün saat 3 5 arası kütüphanedeydim', KocRehberi.tablo),
        ('gece 2 de yattım', KocRehberi.uyku),
      ]) {
        expect(gerekenler(m).rehber, contains(r), reason: m);
      }
      for (final m in ['moralim bozuk', 'yarın fizik yazılısı var', 'arkadaşımla tartıştım', 'sık sık başım ağrıyor', 'edebiyattan 20 sayfa okuma verdi hoca']) {
        expect(gerekenler(m).rehber, isEmpty, reason: m);
      }
    });

    test('kısa cevap koçun sorusundan ve önceki turdan anlaşılır', () {
      expect(gerekenler('uyar', sonKoc: 'Pazar 14:00 fizik. Bu plan uyar mı?').rehber, contains(KocRehberi.plan));
      expect(gerekenler('uyar', onceki: const {KocRehberi.plan}).rehber, {KocRehberi.plan});
      expect(gerekenler('17 30 olsun', onceki: const {KocRehberi.plan}).rehber, {KocRehberi.plan});
      expect(gerekenler('şinasi ziya paşa', onceki: const {KocRehberi.plan}).rehber, isEmpty);
      expect(gerekenler('üssü almamışım', sonKoc: 'Nerede takıldın?', onceki: const {KocRehberi.soru}).rehber, contains(KocRehberi.soru));
      expect(gerekenler('uyar').rehber, isEmpty);
      expect(gerekenler('uzun uzun başka bir şey anlatıyorum ki altmış harfi geçsin artık', onceki: const {KocRehberi.soru}).rehber, isNot(contains(KocRehberi.uyku)));
    });

    test('rapor başlıkları: söz söyleyenin ilk satırı, öbürlerinin adı ve satır sayısı', () {
      final m = raporBasliklari({
        KocRaporu.ekran: 'Gün toplamı ve uygulamalar:\n- 22.12: 2 sa\n- 21.12: 3 sa',
        KocRaporu.konular: 'x' * 200,
        KocRaporu.takvim: '- a\n- b',
        KocRaporu.kitaplar: '- k',
        KocRaporu.uyku: 'gizlenen',
        KocRaporu.alarmlar: '',
      }, haric: {KocRaporu.uyku});
      expect(m, '- konular (1): ${'x' * 70}…\n- ekran (3): 22.12: 2 sa\n- takvim (2), kitaplar (1)');
    });

    test('önbellek: vedadan sonra yazılmaz', () {
      expect(vedaMi('bugünlük bu kadar yatıyorum'), isTrue);
      expect(vedaMi('23 30 da yattım'), isFalse);
    });
  });

  group('telefonun cevabı', () {
    YerelIstek? i(String m, {String sonKoc = 'Hadi kolay gelsin.'}) => yerelIstek(m, _simdi, sonKoc: sonKoc);

    test('alarm: saat açıksa kurulur, sabah mı akşam mı belli değilse koça gider', () {
      DateTime? z(String m) => switch (i(m)) { YerelAlarm(:final zaman) => zaman, _ => null };
      expect(z('22.10\'a alarm kur'), DateTime(2026, 12, 23, 22, 10));
      expect(z('Akşam 8 e alarm kurar mısın?'), DateTime(2026, 12, 23, 20));
      expect(z('sabah 6:45 e alarm kur'), DateTime(2026, 12, 24, 6, 45), reason: 'bugünkü geçti');
      expect(z('yarın sabah 7 ye alarm kur'), DateTime(2026, 12, 24, 7));
      expect(z('gece 11 e alarm kur'), DateTime(2026, 12, 23, 23));
      for (final m in ['8 e alarm kur', 'alarm kur', '25 e alarm kur', 'bugün sabah 7 ye alarm kur', 'bitti. akşam 8 e alarm kur', 'akşam 8 e alarm kur kitap okuyacağım', 'alarmı kapat']) {
        expect(i(m), isNull, reason: m);
      }
    });

    test('ders, ödev, çalışma ve telefon soruları; başka söz karışırsa koça gider', () {
      expect((i('yarın hangi dersler var') as YerelDersler).gun, DateTime(2026, 12, 24));
      expect((i('Bugün derslerim ne?') as YerelDersler).gun, DateTime(2026, 12, 23));
      expect((i('pazartesi hangi dersler var') as YerelDersler).gun, DateTime(2026, 12, 28));
      expect(i('ödevlerim neler'), isA<YerelOdevler>());
      expect(i('ödevim var mı?'), isA<YerelOdevler>());
      expect(i('hangi ödevlerim var'), isA<YerelOdevler>());
      expect(i('bugün kaç saat çalıştım'), isA<YerelCalisma>());
      expect(i('bugün telefonda ne kadar kaldım'), isA<YerelEkran>());
      for (final m in ['uyar. yarın hangi dersler var', 'yarın hangi derse çalışayım', 'ödevimi yapamadım', 'bugün ne kadar az çalıştım', 'matematik ödevi var', 'ödevlerim var']) {
        expect(i(m), isNull, reason: m);
      }
    });

    test('uyku: iki saat açıksa yazılır; az uyku ya da başka söz koça gider', () {
      (String, String, int)? u(String m) => switch (i(m)) { final YerelUyku x => (dkSaat(x.yatti), dkSaat(x.kalkti), x.sureDk), _ => null };
      expect(u('günaydın 23 30 da yattım 6 45 te kalktım'), ('23:30', '06:45', 435));
      expect(u('11 de yattım 7 de kalktım'), ('23:00', '07:00', 480));
      expect(u('gece 12:15 te yattım, 7 de uyandım'), ('00:15', '07:00', 405));
      for (final m in ['3 te yattım 6 45 te kalktım', '23 te yattım', '23 te yattım 7 de kalktım ama uyuyamadım', '15 te yattım 7 de kalktım', '25 te yattım 7 de kalktım']) {
        expect(i(m), isNull, reason: m);
      }
      final y = YerelUyku(23 * 60 + 30, 6 * 60 + 45);
      expect(uykuCevabi(y, const [], DateTime(2026, 12, 23, 7)), 'Günaydın, 7 saat 15 dakika uyumuşsun (23:30–06:45).');
    });

    test('teşekkür ve tamam: koç soru sorduysa koça gider', () {
      expect((i('teşekkürler') as YerelSoz).cevap, 'Rica ederim.');
      expect(i('tamam'), isA<YerelSoz>());
      expect(i('tamam', sonKoc: 'Başlayalım mı?'), isNull);
      expect(i('tamam', sonKoc: ''), isNull);
      expect(i('tamam kimyaya başlıyorum'), isNull);
    });

    test('cevap metinleri kayıtlardan', () {
      const d = TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: haftaIci, baslangicDk: 540, bitisDk: 580);
      expect(derslerCevabi(const [d], DateTime(2026, 12, 24), _simdi), 'Yarın 1 ders:\n- 09:00 Fizik');
      expect(derslerCevabi(const [d], DateTime(2026, 12, 26), _simdi), 'Cumartesi ders yok.');
      expect(derslerCevabi(const [], DateTime(2026, 12, 24), _simdi), isNull);
      expect(calismaCevabi([(DateTime(2026, 12, 23, 15), DateTime(2026, 12, 23, 16, 10)), (DateTime(2026, 12, 22, 15), DateTime(2026, 12, 22, 16))], _simdi), 'Bugün 1 oturumda 1 saat 10 dakika çalıştın.');
      expect(calismaCevabi(const [], _simdi), contains('yok'));
    });
  });

  group('akış', () {
    late AppDatabase db;
    late _Tasiyici tr;
    late ProviderContainer c;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      tr = _Tasiyici();
      c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => _simdi),
      ]);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      await c.read(kocAyarlarProvider.future);
      await c.read(yapilacakDeposuProvider).ekle(baslik: 'Kimya föyü', tur: YapilacakTuru.odev, sonTarih: DateTime(2026, 12, 24));
      await c.read(yapilacakDeposuProvider).ekle(baslik: 'Edebiyat performansı', tur: YapilacakTuru.odev, sonTarih: DateTime(2026, 12, 31));
      await c.read(takvimDeposuProvider).ekle(tur: TakvimTuru.ders, baslik: 'Fizik', gunler: haftaIci, baslangicDk: 540, bitisDk: 580);
      addTearDown(() async {
        c.dispose();
        await db.close();
      });
    });
    Future<void> yaz(String m) async {
      await c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m);
      expect(c.read(kocSohbetDenetleyiciProvider).hata, isNull);
    }

    test('günlük mesajda yalnız başlık ve yakın iş gider; planda tamamı ve rehber', () async {
      await KocAyarDeposu(db).yaz(const KocAyarlari(duzen: KocDuzeni.guclu));
      await yaz('biraz sıkıldım ya');
      final kisa = baglami(tr.istekler.last);
      expect(kisa, allOf(contains('## Raporlar'), contains('yapilacaklar (2)'), contains('## Yakın işler\n'), contains('Kimya föyü')));
      expect(kisa, isNot(contains('Edebiyat performansı')));
      expect(kisa, isNot(contains('# Rehber')));
      await yaz('yarın için plan yapalım');
      final uzun = baglami(tr.istekler.last);
      expect(uzun, allOf(contains('# Rehber: plan'), contains('- calisma_yaz {'), contains('## Yapılacaklar\n'), contains('Edebiyat performansı'), contains('## Takvim (haftalık)')));
      expect(jsonEncode(tr.istekler.last['system']), jsonEncode(tr.istekler.first['system']), reason: 'önbellekteki baş değişmez');
    });

    test('telefon yanlış seçtiyse koç rapor ve rehberi kendisi alır; olmayan ad cevap bulur', () async {
      tr.kuyruk.addAll([_oku('rapor', {'ad': 'yapilacaklar'}), _oku('rehber', {'ad': 'plan'}), _oku('rapor', {'ad': 'yok'}), _oku('soru_ac', {}), _metin('Edebiyat 31\'ine.')]);
      await yaz('biraz sıkıldım ya');
      expect(tr.istekler, hasLength(5));
      expect(_aracSonucu(tr.istekler[1]), contains('Edebiyat performansı'));
      expect(_aracSonucu(tr.istekler[2]), contains('- calisma_yaz {'));
      expect(_aracSonucu(tr.istekler[3]), allOf(contains('Böyle bir rapor yok'), contains('konular')));
      expect(_aracSonucu(tr.istekler[4]), allOf(contains('girdi.idler gerekli'), contains('soru_ac {idler*')));
    });

    test('telefonun cevabı Claude\'a gitmez, koç sonra onu görür; ayar kapalıysa koça gider', () async {
      await yaz('yarın hangi dersler var');
      expect(tr.istekler, isEmpty);
      final son = (await c.read(kocSohbetDeposuProvider).hepsi()).last;
      expect((son.kaynak, son.metin), (kocTelefonKaynagi, 'Yarın 1 ders:\n- 09:00 Fizik'));
      expect((await c.read(kocKullanimDeposuProvider).bugun()).istek, 0);
      await yaz('fizikten korkuyorum');
      expect([for (final m in mesajlari(tr.istekler.single)) m['role']], ['user', 'assistant', 'user', 'system']);
      await c.read(kocAyarlarProvider.notifier).guncelle(const KocAyarlari(yerel: false));
      await yaz('yarın hangi dersler var');
      expect(tr.istekler, hasLength(2));
    });

    test('alarmı telefon kurar; sınır doluyken de', () async {
      await c.read(kocKullanimDeposuProvider).ekle(const KocToken(output: 100000), model: claudeSonnetModel);
      await yaz('22:10 a alarm kur');
      expect(tr.istekler, isEmpty);
      final a = [for (final x in await c.read(alarmDeposuProvider).hepsi()) if (x.id != uyanmaAlarmId) x].single;
      expect((a.zaman, a.durum), (DateTime(2026, 12, 23, 22, 10), AlarmDurumu.acik));
      expect((await c.read(kocSohbetDeposuProvider).hepsi()).last.metin, 'Kurdum: bugün 22:10.');
    });

    test('biçimi bilinmeyen kayıt hatasıyla birlikte biçimini de alır', () async {
      tr.kuyruk.add(_metin('Yazdım.\n<kayit>{"a":"calisma_yaz","ne":"x"}</kayit>'));
      await yaz('biraz sıkıldım ya');
      expect(yazisi(mesajlari(tr.istekler.last).last), contains('Biçimi: calisma_yaz {gun*:DATE'));
    });
  });
}
