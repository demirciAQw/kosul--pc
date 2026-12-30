// Örnek bir okul günü: koça giden BÜTÜN istekler saatleriyle build/gun'e yazılır; önbellekli tutar
// ayrıca hesaplanır (gerçek Claude çağrısı YOK, öğrenci uydurmadır). Oturumlar arasında
// uygulama kapanmış sayılır: telefon arkadaki uygulamayı öldürür.
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/core/media/media_storage.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart' show yeniGenelKanal;
import 'package:kocum/features/koc/koc_providers.dart';

import 'ornek_ogrenci.dart';

const _key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');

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

String _arac(String ad, Map<String, Object?> g) => _sse([
      _bas,
      {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'tool_use', 'id': 'toolu_$ad', 'name': ad, 'input': <String, Object?>{}}},
      {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'input_json_delta', 'partial_json': jsonEncode(g)}},
      {'type': 'content_block_stop', 'index': 0},
      {'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}, 'usage': {'output_tokens': 1}},
      {'type': 'message_stop'},
    ]);

class _Tasiyici implements ClaudeTransport {
  final kuyruk = <(String, String)>[];
  final istekler = <Map<String, Object?>>[];
  DateTime simdi = olcumSimdi;
  String ad = '';

  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    final j = jsonDecode(request.body) as Map<String, dynamic>;
    // Haiku'nun kısa işleri (özet, sohbet adı); küçük modelin koç cevabı buraya girmez.
    final haiku = '${j['model']}'.contains('haiku') && (j['max_tokens'] as int) < 4000;
    final isit = j['max_tokens'] == 0;
    final (yazi, govde) = isit ? ('', '') : haiku ? ('- öğrenci türev testini bitirdiğini söyledi', _metin('- öğrenci türev testini bitirdiğini söyledi')) : kuyruk.isEmpty ? ('Tamam.', _metin('Tamam.')) : kuyruk.removeAt(0);
    istekler.add({'ad': isit ? 'isit' : haiku ? 'haiku' : ad, 'zaman': simdi.toIso8601String(), 'istek': j, 'cikti': yazi});
    if (isit) {
      return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(jsonEncode({'type': 'message', 'content': <Object>[], 'stop_reason': 'max_tokens', 'usage': {'input_tokens': 1, 'output_tokens': 0, 'cache_read_input_tokens': 9000, 'cache_creation_input_tokens': 0}}))));
    }
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(govde)));
  }
}

class _Medya implements MediaStorage {
  _Medya(this.kok);
  final Directory kok;
  var _n = 0;
  @override
  File resolve(String r) => File('${kok.path}/$r');
  @override
  Future<String> importFile(String s, {required String bucket}) async {
    final r = '$bucket/k${_n++}.jpg';
    await resolve(r).parent.create(recursive: true);
    await File(s).copy(resolve(r).path);
    return r;
  }

  @override
  Future<void> delete(String r) async {}
  @override
  Future<void> discardTemp(String? a) async {}
}

/// Günün mesajları: saat, yazı, koçun cevapları (araç adımı ya da son yazı).
typedef _M = ({int s, int d, String yaz, String? foto, List<(String, String)> cevap});

(String, String) _y(String m) => (m, _metin(m));
(String, String) _a(String ad, Map<String, Object?> g) => (jsonEncode(g), _arac(ad, g));

final _gun = <List<_M>>[
  [
    (s: 6, d: 58, yaz: 'günaydın 23 30 da yattım 6 45 te kalktım', foto: null, cevap: [_y('Günaydın, 7 saat 15 dakika fena değil. Çantanda kimya föyü var mı? Yarına 30 soru duruyor.\n<kayit>\n{"a":"uyku_stres_yaz","gun":"2026-12-23","uyku":"07:15","yatti":"23:30","kalkti":"06:45"}\n</kayit>')]),
  ],
  [
    (s: 12, d: 25, yaz: 'matematikte türev uygulamaları devam etti fizikte itme bitti', foto: null, cevap: [_y('İtme bitti demek, o zaman föydeki son 8 soru bu akşam gider. Türevde maksimum minimuma geçtiniz mi?\n<kayit>\n{"a":"okulda_islenen_yaz","tarih":"2026-12-23","ders":"AYT Matematik","konu":"Türev uygulamaları"}\n{"a":"okulda_islenen_yaz","tarih":"2026-12-23","ders":"AYT Fizik","konu":"İtme ve momentum"}\n</kayit>')]),
    (s: 12, d: 28, yaz: 'geçmedik daha. cumaya 40 soru verdi hoca', foto: null, cevap: [_y('Cuma için yazdım. Bugün 15, yarın 25 diye bölersek rahat biter.\n<kayit>\n{"a":"yapilacak_ekle","baslik":"Matematik türev 40 soru","tur":"odev","ders":"AYT Matematik","son_tarih":"2026-12-25"}\n</kayit>')]),
  ],
  [
    (s: 16, d: 5, yaz: 'geldim eve. bugün ne yapayım', foto: null, cevap: [
      _a('konu_durumu', {'ders': 'AYT Kimya'}),
      _y('Önce kimya: yarına 30 soru var, 18:30\'a kadar 45 dakikada biter. Etütte momentum föyünün son 8 sorusu, ikinci etütte türevden 15. Edebiyatı 21:00\'e bırak, on dakika yeter.\n<kayit>\n{"a":"calisma_yaz","gun":"2026-12-23","baslangic":"16:20","bitis":"17:05","ne":"Kimya çözünürlük 30 soru","ders":"AYT Kimya"}\n</kayit>'),
    ]),
    (s: 16, d: 9, yaz: 'tamam kimyaya başlıyorum', foto: null, cevap: [_y('Hadi kolay gelsin. Takıldığını atarsın.')]),
  ],
  [
    (s: 17, d: 12, yaz: 'bunu yapamadım', foto: 'foto1.jpg', cevap: [_y('Çözünürlük çarpımı sorusu bu.\nÖnce denge: PbI₂ ⇌ Pb²⁺ + 2I⁻\nÇözünürlük s ise Pb²⁺ = s, I⁻ = 2s\nKçç = s·(2s)² = 4s³\n4s³ = 3,2·10⁻⁸ → s³ = 8·10⁻⁹\n**s = 2·10⁻³ M, cevap C**\nAkılda kalsın: iyonun katsayısı hem çarpan hem üs olur. Sen nerede takıldın, dengeyi yazarken mi üssü alırken mi?\n<kayit>\n{"a":"soru_kaydet","ek":"koc/foto1.jpg","kutu":[60,120,940,520],"ders":"AYT Kimya","durum":"yanlis","konu":"Çözünürlük dengesi","beceri":"Kçç bağıntısı kurma","hata":"üs unutma","ozet":"PbI2 Kçç verilmiş, çözünürlük soruluyor"}\n</kayit>')]),
    (s: 17, d: 16, yaz: 'üssü almamışım 2s yazıp geçmişim', foto: null, cevap: [_y('Tam da o. Bir dahakine katsayıyı görünce yanına küçük üs yaz, sonra çarp. Kalan kaç soru?\n<kayit>\n{"a":"gunluk_yaz","gun":"2026-12-23","ders":"AYT Kimya","konu":"Çözünürlük dengesi","tur":"zorlandi","metin":"katsayının üssünü unutuyor","kaynak":"ogrenci_dedi"}\n</kayit>')]),
    (s: 17, d: 21, yaz: 'bi de bu', foto: 'foto2.jpg', cevap: [_y('Ortak iyon var burada.\nCa²⁺ zaten 0,1 M, tuzdan gelen yanında ihmal edilir\nKçç = 0,1·(2s)²\n4·10⁻¹¹ = 0,4·s² → s² = 10⁻¹⁰\n**s = 10⁻⁵ M, cevap B**\nOrtak iyon çözünürlüğü düşürür, bunu görünce önce ortamdaki derişimi yaz.\n<kayit>\n{"a":"soru_kaydet","ek":"koc/foto2.jpg","kutu":[50,100,950,480],"ders":"AYT Kimya","durum":"bos","konu":"Ortak iyon etkisi","beceri":"ortak iyonla Kçç","ozet":"CaF2 0,1 M Ca çözeltisinde çözünürlük"}\n</kayit>')]),
  ],
  [
    (s: 19, d: 25, yaz: 'etüt arası. edebiyatta ne yapayım', foto: null, cevap: [_y('Bugün Tanzimat birinci dönem: üç isim, birer eser. Üçünü bana bakmadan yaz, eserleri ben sorarım.')]),
    (s: 19, d: 28, yaz: 'şinasi ziya paşa namık kemal', foto: null, cevap: [_y('Üçü de doğru. Şimdi eserleri: Şinasi\'den başla, ilk yerli tiyatro hangisiydi?')]),
    (s: 19, d: 31, yaz: 'şair evlenmesi. akşam 22 10 a alarm kurar mısın kitap okuycam', foto: null, cevap: [_y('Doğru. 22:10 kuruldu.\n<kayit>\n{"a":"alarm_kur","tur":"diger","zaman":"2026-12-23T22:10","metin":"Kitap oku","istendi":true}\n{"a":"gunluk_yaz","gun":"2026-12-23","ders":"AYT Edebiyat","konu":"Tanzimat birinci dönem","tur":"yapildi","metin":"üç isim ve Şair Evlenmesi doğru","kaynak":"ogrenci_dedi"}\n</kayit>')]),
  ],
  [
    (s: 21, d: 20, yaz: 'biraz sıkıldım ya', foto: null, cevap: [_y('Olur öyle, uzun gündü. Kimya bitti mi, yoksa sıkıntı o mu?')]),
    (s: 21, d: 22, yaz: 'bitti 26 doğru 4 yanlış', foto: null, cevap: [_y('30\'da 26, geçen haftakinden 5 fazla. Yanlış dördünü yarın atarsın, bu gece dinlen.\n<kayit>\n{"a":"gunluk_yaz","gun":"2026-12-23","ders":"AYT Kimya","konu":"Çözünürlük dengesi","tur":"yapildi","metin":"30 soru: 26 doğru 4 yanlış","kaynak":"ogrenci_dedi"}\n</kayit>')]),
    (s: 21, d: 26, yaz: 'haftasonu için plan yapar mısın', foto: null, cevap: [
      _a('kayit_oku', {'bolum': 'denemeler'}),
      _y('Cumartesi:\n- 13:00 türev 25 soru\n- 15:00 biyoloji hormonlar tekrar, 20 soru\n- akşam boş\nPazar:\n- 11:00 paragraf 20 soru, edebiyat Servetifünun\n- 14:00 fizik enerji 25 soru\n- 18:30 etütte haftanın yanlışları\nBadminton cumartesi 16:00\'da duruyor. Uyar mı, yoksa pazarı hafifletelim mi?'),
    ]),
    (s: 21, d: 33, yaz: 'uyar. yarın hangi dersler vardı', foto: null, cevap: [_y('Yarın sırayla Tarih, Matematik, Biyoloji, Fizik, Edebiyat. Kimya föyünü çantaya şimdi koy.\n<kayit>\n{"a":"calisma_yaz","gun":"2026-12-26","baslangic":"13:00","bitis":"13:50","ne":"Türev 25 soru","ders":"AYT Matematik"}\n{"a":"calisma_yaz","gun":"2026-12-27","baslangic":"14:00","bitis":"14:50","ne":"Fizik enerji 25 soru","ders":"AYT Fizik"}\n</kayit>')]),
  ],
  [
    (s: 22, d: 45, yaz: 'bugünlük bu kadar yatıyorum', foto: null, cevap: [_y('İyi iş çıkardın bugün. İyi uykular, yarın dört yanlışa bakarız.\n<kayit>\n{"a":"gunluk_yaz","gun":"2026-12-23","tur":"gun","metin":"kimya ödevi bitti, edebiyat üç isim, hafta sonu planı yapıldı","kaynak":"cikarim"}\n</kayit>')]),
  ],
];

/// Genel sohbetin örnek günü.
final genelGun = <List<_M>>[
  [
    (s: 8, d: 5, yaz: 'roma imparatorluğu neden yıkıldı', foto: null, cevap: [_y('Tek bir neden yok, birkaçı üst üste bindi:\n\n- **Siyaset:** 3. yüzyılda elli yılda yirmiden çok imparator değişti, ordu kimi isterse onu başa geçirdi.\n- **Ekonomi:** Para basarken gümüş oranı düşürüldü, fiyatlar fırladı, vergiler ağırlaştı.\n- **Sınırlar:** Hunların baskısıyla Gotlar ve Vandallar içeri girdi; Roma 410 ve 455 yıllarında yağmalandı.\n- **Bölünme:** 395 yılında ikiye ayrıldı, zengin olan doğu kendi başının çaresine baktı.\n\nBatı 476 yılında son imparator tahttan indirilince bitti. Doğu ise 1453 yılına kadar yaşadı.')]),
    (s: 8, d: 8, yaz: 'hunlar nerden gelmiş', foto: null, cevap: [_y('Orta Asya bozkırlarından. 370 civarında Volga ırmağını geçip Karadeniz kıyısındaki Gotları batıya sürdüler. Asya Hunlarıyla (Xiongnu) aynı halk olup olmadıkları hâlâ tartışılıyor.')]),
  ],
  [
    (s: 13, d: 10, yaz: '3 tane bilim kurgu filmi öner', foto: null, cevap: [_y('- **Arrival:** Uzaylılarla konuşmayı çözmeye çalışan bir dilbilimci; sakin ve zekice.\n- **Interstellar:** Uzay, zaman ve bir baba kız hikâyesi; biraz uzun.\n- **Ex Machina:** Bir yapay zekâyı sınayan genç yazılımcı; tek mekânda, gergin.')]),
    (s: 13, d: 13, yaz: 'ikincisi kaç saat', foto: null, cevap: [_y('2 saat 49 dakika.')]),
  ],
  [
    (s: 20, d: 40, yaz: 'telefonum çok çabuk şarj bitiriyor ne yapayım', foto: null, cevap: [_y('Önce Ayarlar > Pil bölümünde en çok harcayan uygulamaya bak; genelde suçlu tek bir uygulamadır. Sonra sırayla: ekran parlaklığını otomatiğe al, konumu yalnız kullanırken aç, arka planda çalışmasına gerek olmayanları kısıtla. Telefon üç yaşından büyükse pilin kendisi yaşlanmış olabilir, pil sağlığı %80 altındaysa değişim en kalıcı çözüm.')]),
    (s: 20, d: 44, yaz: 'şunu ingilizceye çevir yarın okula biraz geç geleceğim', foto: null, cevap: [_y('I\'ll be a little late to school tomorrow.')]),
    (s: 20, d: 52, yaz: 'python da bir listeyi tersine çeviren kod yaz', foto: null, cevap: [_y('```python\nliste = [1, 2, 3]\nters = liste[::-1]\nprint(ters)  # [3, 2, 1]\n```\nListenin kendisini değiştirmek istersen `liste.reverse()` yeter; o yeni liste döndürmez.')]),
    (s: 20, d: 54, yaz: 'sağ ol çok iyi oldu', foto: null, cevap: [_y('Ne demek, kolay gelsin.')]),
  ],
];

/// Sesli sohbetin örneği: akşam on turluk, yaklaşık beş dakikalık konuşma.
final sesliGun = <List<_M>>[
  [
    (s: 21, d: 10, yaz: 'bugün etütte kimya çözdüm ama biraz zorlandım', foto: null, cevap: [_y('Hangi konuda zorlandın? Çözünürlükse oradan iki soru konuşalım.')]),
    (s: 21, d: 10, yaz: 'çözünürlük evet ortak iyon kısmı', foto: null, cevap: [_y('Ortak iyon, çözeltide zaten bulunan iyondur. Bulunması çözünürlüğü artırır mı azaltır mı sence?')]),
    (s: 21, d: 11, yaz: 'azaltır galiba', foto: null, cevap: [_y('Doğru, denge geri kayar. Peki sıcaklık aynıyken çözünürlük çarpımı değişir mi?')]),
    (s: 21, d: 11, yaz: 'değişmez', foto: null, cevap: [_y('Aynen, o yalnız sıcaklıkla değişir. Bugünkü yanlışların hangisi bundandı?')]),
    (s: 21, d: 12, yaz: 'iki tanesi bundan', foto: null, cevap: [_y('İkisini yarın etütte ilk on dakikada yeniden çöz. Fiziğe geçelim mi?')]),
    (s: 21, d: 12, yaz: 'olur momentumda ne sorarlar genelde', foto: null, cevap: [_y('Çoğunlukla çarpışma ve itme grafiği. Kuvvet zaman grafiğinin altındaki alan neyi verirdi?')]),
    (s: 21, d: 13, yaz: 'itmeyi', foto: null, cevap: [_y('Evet, o da momentum değişimine eşittir. Esnek olmayan çarpışmada ne korunur?')]),
    (s: 21, d: 13, yaz: 'momentum korunur enerji korunmaz', foto: null, cevap: [_y('Güzel, kinetik enerji korunmaz demek daha doğru. Bu konuyu kaç soruyla kapatmıştın?')]),
    (s: 21, d: 14, yaz: 'yirmi soru falan', foto: null, cevap: [_y('On beş soru daha çözersen sağlam olur. Cumartesi öğleden sonra uygun mu?')]),
    (s: 21, d: 14, yaz: 'uygun', foto: null, cevap: [_y('Tamam, cumartesi momentumdan on beş soru. Başka aklına takılan var mı?')]),
  ],
];

/// Ölçülen gün; genel sohbet için [genelGun].
var olculen = _gun;
var genelMi = false;
var sesliMi = false;

/// Yeni sürüme özel ölçüm (gun_sicak_test.dart): ek geçersiz kılmalar ve iki oturum arasında telefonun
/// uygulamayı uyandırması.
List<Override> Function() ekAyar = () => const [];
Future<void> Function(ProviderContainer c)? basta;
Future<void> Function(ProviderContainer Function() kap, DateTime son, DateTime sonraki, void Function(DateTime) saat)? arada;

void main() {
  test('örnek okul günü: istekler saatleriyle yazılır', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ornekOgrenciKur(db);
    // Geçmiş sohbet de aynı düzende: günde yedi kısa oturum.
    final eski = await db.customSelect('SELECT id FROM koc_sohbet ORDER BY created_at, rowid').get();
    final anlar = [
      for (var g = 3; g >= 1; g--)
        for (final o in _gun) for (final m in o) ...[DateTime(2026, 12, 23 - g, m.s, m.d), DateTime(2026, 12, 23 - g, m.s, m.d, 40)],
    ];
    for (final (i, r) in eski.indexed) {
      final t = anlar[anlar.length - eski.length + i].millisecondsSinceEpoch ~/ 1000;
      await db.customStatement('UPDATE koc_sohbet SET created_at = ? WHERE id = ?', [t, r.read<String>('id')]);
    }
    final dir = Directory.systemTemp.createTempSync('gun');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final f in ['foto1.jpg', 'foto2.jpg']) {
      File('${dir.path}/koc/$f')
        ..createSync(recursive: true)
        ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
    }
    final tr = _Tasiyici();
    // Aynı gün iki kez: ilki soğuk başlar, ikincisi bir önceki günün ardından gelir.
    final oturumlar = [for (var g = 0; g < 2; g++) for (final (i, o) in olculen.indexed) (gun: 23 + g, i: i, o: o)];
    ProviderContainer kap() => ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => tr.simdi),
        mediaStorageProvider.overrideWithValue(_Medya(dir)),
        ...ekAyar(),
      ]);
    String? genelKanal;
    for (final (n, (:gun, :i, o: oturum)) in oturumlar.indexed) {
      final c = kap();
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      if (n == 0) await basta?.call(c);
      await c.read(kocAyarlarProvider.future);
      for (final m in oturum) {
        tr
          ..simdi = DateTime(2026, 12, gun, m.s, m.d)
          ..ad = 'o${i + 1}'
          ..kuyruk.addAll(m.cevap);
        final once = tr.istekler.length;
        await c.read(kocSohbetDenetleyiciProvider.notifier).gonder(m.yaz, sesli: sesliMi, kanal: genelMi ? (genelKanal ??= yeniGenelKanal) : null, ekler: [if (m.foto != null) 'koc/${m.foto}']);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(c.read(kocSohbetDenetleyiciProvider).hata, isNull);
        if (genelMi) genelKanal = (await c.read(kocKanalDeposuProvider).hepsi()).singleWhere((k) => k.genel).id;
        if (tr.istekler.length == once) {
          // Telefon kendisi cevapladı: beklenen koç cevabı kullanılmaz.
          tr.kuyruk.clear();
          // ignore: avoid_print
          print('TELEFON-CEVABI ${tr.simdi} ${m.yaz}');
        }
        expect(tr.kuyruk, isEmpty, reason: m.yaz);
      }
      c.dispose();
      if (arada != null && n + 1 < oturumlar.length) {
        final s = oturumlar[n + 1];
        await arada!(kap, tr.simdi, DateTime(2026, 12, s.gun, s.o.first.s, s.o.first.d), (t) => tr.simdi = t);
      }
    }
    File('build/gun.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(tr.istekler));
  });
}
