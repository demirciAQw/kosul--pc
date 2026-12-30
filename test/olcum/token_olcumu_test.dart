// Koçun isteklerinin boyunu ölçer: aynı örnek öğrenci, aynı turlar. İstek gövdeleri build/olcum'a
// yazılır; önbellekli token hesabı onlardan yapılır (gerçek Claude çağrısı YOK).
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/alarm/data/alarm_deposu.dart';
import 'package:kocum/features/alarm/domain/alarm.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart' show yeniGenelKanal;
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/uzun/data/uzun_gorev_deposu.dart';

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

class _Tasiyici implements ClaudeTransport {
  final kuyruk = <String>[];
  final istekler = <(String, String)>[];
  String ad = '';
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    final haiku = request.body.contains('"model":"claude-haiku');
    istekler.add((haiku ? 'haiku' : ad, request.body));
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(haiku ? _metin('- öğrenci türev testini bitirdiğini söyledi') : kuyruk.isEmpty ? _metin('Tamam.') : kuyruk.removeAt(0))));
  }
}

void main() {
  _genelOlc();
  // İki ölçüm: yeni veriler (uzun vadeli görevler, günün raporu, uyanma alarmı) yokken ve varken.
  for (final yeni in [false, true]) {
    test('örnek öğrencinin turları${yeni ? ', yeni verilerle' : ''}: istek gövdeleri yazılır', () => _olc(yeni));
  }
}

// Genel sohbetin istek boyu: on turluk gerçekçi bir konuşma.
void _genelOlc() => test('genel sohbet: on tur', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await ornekOgrenciKur(db);
      final tr = _Tasiyici()..ad = 'genel';
      var simdi = olcumSimdi;
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
        claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
        clockProvider.overrideWithValue(() => simdi),
      ]);
      addTearDown(c.dispose);
      c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
      c.listen(kocAyarlarProvider, (_, __) {});
      await c.read(kocAyarlarProvider.future);
      var kanal = yeniGenelKanal;
      for (var i = 0; i < 10; i++) {
        simdi = simdi.add(const Duration(minutes: 2));
        tr.kuyruk.add(_metin('Roma, efsaneye göre MÖ 753 yılında kuruldu. ' * 20)); // ~900 harf
        await c.read(kocSohbetDenetleyiciProvider.notifier).gonder('Peki sonra ne oldu, biraz daha anlatır mısın?', kanal: kanal);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        kanal = (await c.read(kocKanalDeposuProvider).hepsi()).single.id;
      }
      final k = Directory('build/olcum/genel')..createSync(recursive: true);
      for (final (i, (ad, govde)) in tr.istekler.where((x) => x.$1 != 'haiku').indexed) {
        File('${k.path}/${i.toString().padLeft(2, '0')}_$ad.json').writeAsStringSync(govde);
      }
      expect(tr.istekler.where((x) => x.$1 != 'haiku'), hasLength(10));
    });

Future<void> _olc(bool yeni) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ornekOgrenciKur(db);
    if (yeni) {
      DateTime saat() => olcumSimdi.subtract(const Duration(days: 4));
      final uzun = UzunGorevDeposu(db, clock: saat);
      await uzun.ekle(baslik: 'TYT matematiği bitir', ders: 'TYT Matematik', sonTarih: DateTime(2027, 3, 1), adimlar: ['Problemler', 'Fonksiyonlar', 'Sayma ve olasılık', 'Genel tekrar']);
      final id = await uzun.ekle(baslik: 'TÜBİTAK projesi', sonTarih: DateTime(2027, 2, 10), adimlar: ['Konu seç', 'Danışmanla görüş', 'Rapor yaz']);
      await uzun.adimIsaretle(id, 0, true);
      await uzun.gelismeEkle(id, 'konu olarak su arıtmayı seçti');
      await uzun.ekle(baslik: 'Paragraf hızını artır', adimlar: ['Her gün 20 paragraf']);
      await AlarmDeposu(db, clock: () => olcumSimdi).ekle(gunler: 31, dk: 405, tur: AlarmTuru.uyanma);
      await KocSoruServisi(db, sohbet: KocSohbetDeposu(db, clock: () => olcumSimdi), ayarOku: () async => const KocMesajAyarlari(), clock: () => olcumSimdi).raporVer();
    }
    await KocAyarDeposu(db).yaz(const KocAyarlari(duzen: KocDuzeni.guclu));
    final tr = _Tasiyici();
    var simdi = olcumSimdi;
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(_key)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: tr)),
      clockProvider.overrideWithValue(() => simdi),
    ]);
    addTearDown(c.dispose);
    c.listen(kocSohbetDenetleyiciProvider, (_, __) {});
    c.listen(kocAyarlarProvider, (_, __) {});
    await c.read(kocAyarlarProvider.future);
    final ctl = c.read(kocSohbetDenetleyiciProvider.notifier);

    Future<void> tur(String ad, String metin, Duration ara, List<String> yanitlar) async {
      simdi = simdi.add(ara);
      tr
        ..ad = ad
        ..kuyruk.addAll(yanitlar);
      await ctl.gonder(metin);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.read(kocSohbetDenetleyiciProvider).hata, isNull);
    }

    const cevap = 'Etüt 2 birazdan başlıyor: orada momentum föyünün kalanını bitir. 21:00\'den sonra 25 dakika teğet denklemi yeter, bugün başka ders ekleme.';
    await tur('1-ilk-kisa', 'şimdi ne çalışayım', Duration.zero, [_metin(cevap)]);
    await tur('2-kisa-2dk', 'peki föyde takılırsam', const Duration(minutes: 2), [_metin(cevap)]);
    await tur('3-aracli-20dk', 'föyü bitirdim, yarına biyolojiden 25 soru ödev var', const Duration(minutes: 20), [
      // Kayıtlar cevabın içinde gelir: ikinci istek yok.
      _metin("""$cevap
<kayit>
{"a":"cizelge_yaz","baslangic":"2026-12-22T19:40","bitis":"2026-12-22T19:50","tur":"etut","aciklama":"momentum föyü","ders":"AYT Fizik","kaynak":"ogrenci_dedi","guven":2}
{"a":"yapilacak_ekle","baslik":"Biyoloji 25 soru","tur":"odev","ders":"AYT Biyoloji","son_tarih":"2026-12-23"}
</kayit>"""),
    ]);
    await tur('4-kisa-40dk', 'biraz sıkıldım ya', const Duration(minutes: 40), [_metin(cevap)]);
    await tur('5-kisa-3sa', 'yatmadan ne yapayım', const Duration(hours: 3), [_metin(cevap)]);

    final k = Directory('build/olcum/${yeni ? 'yeni' : 'eski'}')..createSync(recursive: true);
    for (final (i, (ad, govde)) in tr.istekler.indexed) {
      File('${k.path}/${i.toString().padLeft(2, '0')}_$ad.json').writeAsStringSync(govde);
    }
    expect(tr.istekler.where((x) => x.$1 != 'haiku'), hasLength(5));
    expect((await db.select(db.yapilacaklar).get()).map((y) => y.baslik), contains('Biyoloji 25 soru'));
}
