import 'dart:async';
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
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/domain/kisa_kimlik.dart';
import 'package:kocum/features/koc/data/koc_bekleyen_deposu.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_istek.dart';
import 'package:kocum/features/koc/koc_providers.dart';

import 'istek_yardimci.dart';

const key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

String _ev(String n, Object o) => 'event: $n\ndata: ${jsonEncode(o)}\n\n';
final _bas = _ev('message_start', {'type': 'message_start', 'message': {'model': 'claude-sonnet-5-5', 'usage': {'input_tokens': 10, 'output_tokens': 1}}});
String _yazi(String m) => _ev('content_block_delta', {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': m}});
final _son = _ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}});
String _arac(String ad, Map<String, Object?> g) =>
    _bas +
    _ev('content_block_start', {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'tool_use', 'id': 'toolu_1', 'name': ad, 'input': {}}}) +
    _ev('content_block_delta', {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'input_json_delta', 'partial_json': jsonEncode(g)}}) +
    _ev('content_block_stop', {'type': 'content_block_stop', 'index': 0}) +
    _ev('message_delta', {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 5}});

/// Koç istekleri [yanit] ile, küçük modelin istekleri [kucuk] ile cevaplanır.
class _Tasiyici implements ClaudeTransport {
  String Function(Map<String, dynamic> j) yanit = (_) => _bas + _yazi('Tamam.') + _son;
  String kucuk = 'Türev tekrarı';
  final istekler = <Map<String, dynamic>>[];
  final kucukler = <Map<String, dynamic>>[];
  StreamController<List<int>>? acik;

  /// Bu numaralı koç isteği (1'den) 400 ile döner.
  int? redSirasi;

  /// Bu numaralı küçük model isteği (1'den) 400 ile döner.
  int? kucukRed;
  static ClaudeHttpResponse _red() => ClaudeHttpResponse(
      status: 400, headers: const {}, body: Stream.value(utf8.encode('{"type":"error","error":{"type":"invalid_request_error","message":"x"}}')));

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    final j = jsonDecode(request.body) as Map<String, dynamic>;
    if (j['model'] == claudeHaikuModel) {
      kucukler.add(j);
      if (kucukler.length == kucukRed) return _red();
      return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(_bas + _yazi(kucuk) + _son)));
    }
    istekler.add(j);
    if (istekler.length == redSirasi) return _red();
    final a = acik;
    if (a != null) return ClaudeHttpResponse(status: 200, headers: const {}, body: a.stream);
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(yanit(j))));
  }
}

void main() {
  late AppDatabase db;
  late _Tasiyici tr;
  late ProviderContainer c;
  late DateTime simdi;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    await KocAyarDeposu(db).yaz(const KocAyarlari(duzen: KocDuzeni.guclu));
    tr = _Tasiyici();
    simdi = DateTime(2026, 12, 26, 14);
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      clockProvider.overrideWithValue(() => simdi = simdi.add(const Duration(seconds: 1))),
    ]);
    c.listen(kocSohbetDenetleyiciProvider, (_, _) {});
    c.listen(kocAyarlarProvider, (_, _) {});
    c.listen(kocAktifKanalProvider, (_, _) {});
    await c.read(kocAyarlarProvider.future);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  KocSohbetDenetleyici ctl() => c.read(kocSohbetDenetleyiciProvider.notifier);
  void sec(String k) => c.read(kocAktifKanalProvider.notifier).sec(k);
  Future<List<KocMesaj>> mesajlar([String? k = anaKanal]) => c.read(kocSohbetDeposuProvider).hepsi(kanal: k);
  Future<List<(String, String)>> ozet([String? k = anaKanal]) async => [for (final m in await mesajlar(k)) (m.rol, m.metin)];
  Future<void> bekle(FutureOr<bool> Function() kosul) async {
    for (var i = 0; i < 300; i++) {
      if (await kosul()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('beklenen olmadı');
  }

  test('günler sonra yazınca koç aranın ne kadar olduğunu bilir', () async {
    await ctl().gonder('yarın deneme var');
    simdi = simdi.add(const Duration(days: 3, hours: 2));
    await ctl().gonder('selam');
    final j = tr.istekler.last;
    final ogr = [for (final m in mesajlari(j)) if (m['role'] == 'user') yazisi(m)];
    expect(ogr.first, startsWith('<zaman>2026-12-26 Cumartesi 14:00'));
    expect(ogr.last, allOf(startsWith('<zaman>2026-12-29 Salı 16:00'), contains('3 gün 2 sa sonra')));
    expect(baglami(j), allOf(contains('Bu sohbetteki önceki mesajı: 2026-12-26 Cumartesi 14:00'), contains('3 gün önce'), contains('Bugün bu sohbete 1 mesaj yazdı.')));
  });

  test('saat ekrandaki mesaja karışmaz; koç saat yazarsa silinir', () async {
    tr.yanit = (_) => _bas + _yazi('<zaman>2026-12-26</zaman>\nSelam!') + _son;
    await ctl().gonder('<zaman>1999</zaman> selam');
    expect(await ozet(), [('ogrenci', '<zaman>1999</zaman> selam'), ('koc', 'Selam!')]);
    expect(yazisi(mesajlari(tr.istekler.single).first), isNot(contains('<zaman>1999')));
  });

  test('durdur: yazılan kısım kalır, hata görünmez, yeniden yazılabilir', () async {
    tr.acik = StreamController<List<int>>();
    final f = ctl().gonder('uzun anlat');
    await bekle(() => tr.istekler.isNotEmpty);
    tr.acik!.add(utf8.encode(_bas + _yazi('Türev şudur')));
    await bekle(() => c.read(kocSohbetDenetleyiciProvider).akan == 'Türev şudur');
    ctl().durdur();
    await f;
    expect(await ozet(), [('ogrenci', 'uzun anlat'), ('koc', 'Türev şudur\n\n*(durduruldu)*')]);
    final d = c.read(kocSohbetDenetleyiciProvider);
    expect((d.gonderiyor, d.hata, d.yenidenDenenir, d.akan), (false, null, false, ''));
    tr.acik = null;
    await ctl().yenidenYaz();
    expect(await ozet(), [('ogrenci', 'uzun anlat'), ('koc', 'Tamam.')]);
  });

  test('yeniden yaz: eski cevap isteğe girmez, yenisi gelene kadar silinmez', () async {
    await ctl().gonder('soru');
    tr.yanit = (_) => _bas + _yazi('Daha iyi cevap') + _son;
    await ctl().yenidenYaz();
    expect(await ozet(), [('ogrenci', 'soru'), ('koc', 'Daha iyi cevap')]);
    expect([for (final m in mesajlari(tr.istekler.last)) m['role']], ['user', 'system']);

    tr.yanit = (_) => _ev('error', {'type': 'error', 'error': {'type': 'invalid_request_error', 'message': 'x'}});
    await ctl().yenidenYaz();
    expect(c.read(kocSohbetDenetleyiciProvider).hata, isNotNull);
    expect(c.read(kocSohbetDenetleyiciProvider).gizlenen, isEmpty);
    expect(await ozet(), [('ogrenci', 'soru'), ('koc', 'Daha iyi cevap')]);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('düzenle: son mesaj ve cevabı değişir; öncekiler kalır', () async {
    await ctl().gonder('bir');
    await ctl().gonder('iki');
    final son = (await mesajlar()).lastWhere((m) => m.rol == 'ogrenci');
    await ctl().gonder('iki (düzeltilmiş)', duzenlenen: son.id);
    expect(await ozet(), [('ogrenci', 'bir'), ('koc', 'Tamam.'), ('ogrenci', 'iki (düzeltilmiş)'), ('koc', 'Tamam.')]);
    // Eski bir mesaj düzenlenemez: sohbetin ortası silinmez.
    final ilk = (await mesajlar()).first;
    await ctl().gonder('yeni', duzenlenen: ilk.id);
    expect((await ozet()).first, ('ogrenci', 'bir'));
  });

  test('koçun uygulamada iş yaptığı tur yeniden oynatılmaz', () async {
    var n = 0;
    tr.yanit = (_) => n++ == 0 ? _arac('yapilacak_ekle', {'baslik': 'Kimya', 'tur': 'odev'}) : _bas + _yazi('Ekledim.') + _son;
    await ctl().gonder('kimya ödevim var');
    expect((await mesajlar()).any((m) => m.kaynak == kocIslemKaynagi), isTrue);
    expect(KocSohbetDenetleyici.sonTurYenidenOlur(await mesajlar()), isFalse);
    final once = tr.istekler.length;
    await ctl().yenidenYaz();
    expect(tr.istekler, hasLength(once));
  });

  test('iş yaptıktan sonra hata alan tur: yapılanlar yazılır, iş iki kez yapılmaz', () async {
    tr.yanit = (_) => _arac('yapilacak_ekle', {'baslik': 'Kimya', 'tur': 'odev'});
    tr.redSirasi = 2;
    await ctl().gonder('kimya ödevim var');
    expect(c.read(kocSohbetDenetleyiciProvider).hata, isNotNull);
    final m = await mesajlar();
    expect(m.where((x) => x.kaynak == kocIslemKaynagi), hasLength(1));
    expect(KocSohbetDenetleyici.sonTurYenidenOlur(m), isFalse);
  });

  test('yeniden yazma durdurulursa eski tam cevap kalır', () async {
    await ctl().gonder('soru');
    tr.acik = StreamController<List<int>>();
    final f = ctl().yenidenYaz();
    await bekle(() => tr.istekler.length == 2);
    tr.acik!.add(utf8.encode(_bas + _yazi('Yarım')));
    await bekle(() => c.read(kocSohbetDenetleyiciProvider).akan == 'Yarım');
    ctl().durdur();
    await f;
    expect(await ozet(), [('ogrenci', 'soru'), ('koc', 'Tamam.')]);
    expect(c.read(kocSohbetDenetleyiciProvider).gizlenen, isEmpty);
  });

  test('ikinci görüşe iki kez basılırsa tek istek gider', () async {
    await ctl().gonder('soru');
    await Future.wait([ctl().ikinciGorus(), ctl().ikinciGorus()]);
    expect((await mesajlar()).where((m) => m.rol == 'ikinci_gorus'), hasLength(1));
  });

  test('yeni sohbet ilk mesajla açılır, adını konudan alır; boş sohbet birikmez', () async {
    sec(yeniKanal);
    expect(await c.read(kocKanalDeposuProvider).hepsi(), isEmpty);
    await ctl().gonder('Türevde zincir kuralını anlamıyorum, bir örnekle anlatır mısın?');
    final k = (await c.read(kocKanalDeposuProvider).hepsi()).single;
    expect(c.read(kocAktifKanalProvider), k.id);
    expect(await ozet(k.id), hasLength(2));
    expect(await ozet(), isEmpty);
    await bekle(() async => (await c.read(kocKanalDeposuProvider).bul(k.id))!.baslik == 'Türev tekrarı');
    // Ad verme küçük modelle ve bir kez.
    await ctl().gonder('devam');
    expect(tr.kucukler, hasLength(1));
    // Öğrencinin verdiği ad ezilmez.
    await c.read(kocKanalDeposuProvider).adiGuncelle(k.id, eski: 'başka', yeni: 'EZİLDİ');
    expect((await c.read(kocKanalDeposuProvider).bul(k.id))!.baslik, 'Türev tekrarı');
  });

  test('cevap akarken başka sohbete geçilirse cevap kendi sohbetine yazılır', () async {
    tr.acik = StreamController<List<int>>();
    final f = ctl().gonder('ana soru');
    await bekle(() => tr.istekler.isNotEmpty);
    sec(yeniKanal);
    expect(c.read(kocSohbetDenetleyiciProvider).kanal, anaKanal);
    tr.acik!.add(utf8.encode(_bas + _yazi('cevap') + _son));
    await tr.acik!.close();
    await f;
    expect(await ozet(), [('ogrenci', 'ana soru'), ('koc', 'cevap')]);
    expect(c.read(kocAktifKanalProvider), yeniKanal);
  });

  test('proje: yönerge ve dosya listesi önbellekli blokta; bellek ortak; başka sohbete sızmaz', () async {
    final projeler = c.read(kocProjeDeposuProvider);
    final p = await projeler.ekle(ad: 'AYT Fizik', yonerge: 'Önce ipucu ver.');
    await c.read(kocDosyaDeposuProvider).ekle(yol: 'koc/f.docx', ad: 'formüller.docx', boyut: 2048);
    await projeler.dosyalariDegistir(p, (l) => [...l, 'koc/f.docx', 'koc/f.docx', '../kotu']);
    expect((await projeler.bul(p))!.dosyalar, ['koc/f.docx']);
    await c.read(kocHakkimdaDeposuProvider).ekle('Hedefi mühendislik');

    sec(projedeYeniKanal(p));
    await ctl().gonder('selam');
    final j = tr.istekler.last;
    final sistem = (j['system'] as List).cast<Map<String, dynamic>>();
    expect(sistem, hasLength(3));
    expect(sistem[1]['text'], allOf(contains('AYT Fizik'), contains('Önce ipucu ver.'), contains('koc/f.docx · formüller.docx')));
    expect(sistem[1]['cache_control'], isNotNull);
    expect(baglami(j), contains('Hedefi mühendislik'));
    final k = (await c.read(kocKanalDeposuProvider).hepsi()).single;
    expect(k.projeId, p);

    sec(anaKanal);
    await ctl().gonder('öbür sohbette ne konuştuk');
    expect(jsonEncode(tr.istekler.last), allOf(isNot(contains('Önce ipucu ver.')), contains('(proje: AYT Fizik)')));

    await projeler.guncelle(p, arsiv: true);
    sec(k.id);
    await ctl().gonder('yine');
    expect(jsonEncode(tr.istekler.last), isNot(contains('Önce ipucu ver.')));
  });

  test('sohbet_oku: başka sohbeti saatleriyle okur; gizli mesaj ve cevabı çıkmaz', () async {
    final sohbet = c.read(kocSohbetDeposuProvider);
    final k = await c.read(kocKanalDeposuProvider).ekle('Türev');
    await sohbet.ekle(rol: 'ogrenci', metin: 'zincir kuralı', kanal: k, zaman: DateTime(2026, 12, 22, 20));
    final g = await sohbet.ekle(rol: 'ogrenci', metin: 'GİZLİ-SORU', kanal: k, zaman: DateTime(2026, 12, 22, 21));
    await sohbet.ekle(rol: 'koc', metin: 'GİZLİ-CEVAP', kanal: k, zaman: DateTime(2026, 12, 22, 21, 1));
    await c.read(kocGizliDeposuProvider).ekle('koc_sohbet', g.id);
    final y = c.read(kocAracYurutucuProvider);
    final r = await y.calistir('sohbet_oku', {'kanal': k, 'gun': '2026-12-22'}, oturum: 'koc:t');
    expect(r.metin, allOf(contains('[2026-12-22 Salı 20:00] Öğrenci: zincir kuralı'), isNot(contains('GİZLİ'))));
    expect((await y.calistir('sohbet_oku', {'kanal': k, 'gun': '2026-12-20'}, oturum: 'koc:t')).metin, contains('2026-12-22'));
    expect((await y.calistir('sohbet_oku', {'kanal': 'yok'}, oturum: 'koc:t')).hata, isTrue);
    expect((await y.calistir('sohbet_oku', {}, oturum: 'koc:t', kanal: k)).metin, contains('zincir'));
    expect(r.metin, allOf(startsWith('Sohbet: (adı gizli)'), isNot(contains('Türev'))));
    // Adı gizli mesajdan türemiş olabilecek sohbetin adı da söylenmez.
    await ctl().gonder('öbür sohbette ne konuştuk');
    expect(baglami(tr.istekler.last), allOf(contains('[${kisaKimlik(k)}] (adı gizli)'), isNot(contains('Türev:'))));
  });

  test('uzun sohbet: eski öbekler cevaptan sonra özetlenir, sonraki istekte özetle gider', () async {
    final sohbet = c.read(kocSohbetDeposuProvider);
    for (var i = 0; i < 34; i++) {
      await sohbet.ekle(rol: i.isEven ? 'ogrenci' : 'koc', metin: 'eski $i', zaman: DateTime(2026, 12, 20, 10, i));
    }
    tr.kucuk = '- Türev konuşuldu';
    await ctl().gonder('selam');
    expect(tr.kucukler.length, inInclusiveRange(0, 2));
    await bekle(() async => (await c.read(kocOzetDeposuProvider).oku(anaKanal)).isNotEmpty);
    expect(jsonEncode(tr.kucukler), contains('eski 0'));
    await ctl().gonder('devam');
    expect(baglami(tr.istekler.last), allOf(contains('## Bu sohbetin eskisi'), contains('- Türev konuşuldu')));
    expect(jsonEncode(mesajlari(tr.istekler.last).where((m) => m['role'] != 'system').toList()), isNot(contains('eski 5"')));
  });

  test('özetlerden biri olmazsa öncekiler saklanır ve sayılır', () async {
    final sohbet = c.read(kocSohbetDeposuProvider);
    for (var i = 0; i < 60; i++) {
      await sohbet.ekle(rol: i.isEven ? 'ogrenci' : 'koc', metin: 'eski $i', zaman: DateTime(2026, 12, 20, 10, i));
    }
    tr.kucuk = '- özet';
    tr.kucukRed = 2;
    await ctl().gonder('selam');
    await bekle(() async => (await c.read(kocOzetDeposuProvider).oku(anaKanal)).length == 1);
    expect(tr.kucukler, hasLength(2));
  });

  test('liste: son mesaj, sayı ve arama; "yaptıklarım" satırı sayılmaz', () async {
    final sohbet = c.read(kocSohbetDeposuProvider);
    await sohbet.ekle(rol: 'ogrenci', metin: 'İntegral sorusu', zaman: DateTime(2026, 12, 20));
    await sohbet.ekle(rol: 'koc', metin: 'Bakalım', zaman: DateTime(2026, 12, 21));
    await sohbet.ekle(rol: 'koc', metin: '• Not aldım', kaynak: kocIslemKaynagi, zaman: DateTime(2026, 12, 22));
    final s = (await sohbet.sonlar())[anaKanal]!;
    expect((s.metin, s.adet, s.ogrenci, s.zaman), ('Bakalım', 2, false, DateTime(2026, 12, 21)));
    expect([for (final m in await sohbet.ara('INTEGRAL')) m.metin], ['İntegral sorusu']);
    expect(await sohbet.ara('  '), isEmpty);
    final ilk = (await sohbet.hepsi()).first;
    expect(await sohbet.sondanSira(ilk.id, anaKanal), 3);
  });

  test('kanal: arşiv, geri alma, sabitleme sırayı değiştirmez; arşivdekine yazınca geri gelir', () async {
    final d = c.read(kocKanalDeposuProvider);
    final a = await d.ekle('A');
    final b = await d.ekle('B');
    await d.sabitle(a, true);
    await d.adlandir(a, 'A2');
    await d.adlandir(a, '   ');
    expect([for (final k in await d.izle().first) (k.id, k.baslik, k.sabit)], [(b, 'B', false), (a, 'A2', true)]);
    await d.arsivle(b);
    expect([for (final k in await d.izle(arsivli: true).first) k.id], [b]);
    sec(b);
    await ctl().gonder('yine buradayım');
    expect([for (final k in await d.izle().first) k.id], [b, a]);
  });

  test('ikinci görüş açık sohbete yazılır', () async {
    sec(yeniKanal);
    await ctl().gonder('soru');
    await ctl().ikinciGorus();
    final k = c.read(kocAktifKanalProvider);
    expect((await mesajlar(k)).last.rol, 'ikinci_gorus');
    expect(await mesajlar(), isEmpty);
  });

  test('bekleyen tur: proje ve silinecek cevap saklanır, eski biçim de okunur', () {
    KocBekleyen b({String? proje, Set<String> silinecek = const {}}) => KocBekleyen(
        surum: '1', model: 'sonnet', zaman: DateTime(2026), kanal: 'ana', mesajId: 'm', islemId: 'i', cevapId: 'c', kurallar: 'K', degisken: 'D',
        turlar: const [KocTur('user', 'x')], gizli: const {}, devam: KocDevam(), proje: proje, silinecek: silinecek);
    final r = KocBekleyen.fromJson(jsonDecode(jsonEncode(b(proje: 'P', silinecek: {'e'}).toJson())) as Map<String, Object?>);
    expect(r.proje, 'P');
    expect(r.silinecek, {'e'});
    final eski = KocBekleyen.fromJson(jsonDecode(jsonEncode(b().toJson())) as Map<String, Object?>);
    expect((eski.proje, eski.silinecek.length), (null, 0));
  });
}
