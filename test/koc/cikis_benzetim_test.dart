// Koçum kapalıyken bir gün: telefona DÜŞEN her şey saat sırasıyla (kontrolün yazdıkları ve önden kurulan
// bildirimler). Okuldan, DYK'dan ve etütten çıkınca soru gerçekten geliyor mu, meşgulken susuyor mu.
// Sonuç ayrıca `CIKIS:` satırlarında yazılır. Gerçek Claude çağrısı YOK.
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
import 'package:kocum/features/koc/data/koc_bildirim_deposu.dart';
import 'package:kocum/features/koc/data/koc_mesaj_girdi_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/koc_bildirim_servisi.dart';
import 'package:kocum/features/koc/koc_kontrol_koprusu.dart';
import 'package:kocum/features/koc/koc_kontrol_servisi.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';

import 'sahte_bildirim_eklentisi.dart';

class _Kopru extends KontrolKoprusu {
  DateTime? sonraki;
  @override
  Future<void> kur(DateTime? t) async => sonraki = t;
}

class _Claude implements ClaudeTransport {
  int istek = 0;
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istek++;
    String ev(Map<String, Object?> e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n';
    final b = ev({'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 1200, 'output_tokens': 1}}}) +
        ev({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}}) +
        ev({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': 'KOÇUN YAZDIĞI'}}) +
        ev({'type': 'content_block_stop', 'index': 0}) +
        ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 60}}) +
        ev({'type': 'message_stop'});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(b)));
  }
}

typedef Dusen = ({DateTime zaman, String neden, String metin});
typedef Kalem = (TakvimTuru, String, int, int);

const okul = <Kalem>[(TakvimTuru.ders, 'Matematik', 510, 600), (TakvimTuru.ders, 'Fizik', 620, 710), (TakvimTuru.ders, 'Kimya', 770, 950)]; // 15:50
const dyk = <Kalem>[(TakvimTuru.ders, 'DYK Matematik', 965, 1005), (TakvimTuru.ders, 'DYK Fizik', 1015, 1055)]; // 16:05–17:35
const etut = <Kalem>[(TakvimTuru.yemek, 'Akşam yemeği', 1080, 1110), (TakvimTuru.etut, 'Etüt 1', 1140, 1190), (TakvimTuru.etut, 'Etüt 2', 1200, 1250)]; // 19:00–20:50

/// [gunSayisi] gün, pazartesiden: uygulama her sabah 07:30'da bir kez açılır, sonra kapalıdır.
Future<List<Dusen>> gunBenzet(String ad, List<Kalem> kalemler, {int gunSayisi = 1}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  var simdi = DateTime(2026, 11, 30, 7, 30); // Pazartesi
  for (final (tur, b, bas, bit) in kalemler) {
    await TakvimDeposu(db, clock: () => simdi).ekle(tur: tur, baslik: b, gunler: haftaIci, baslangicDk: bas, bitisDk: bit);
  }
  const ayar = KocMesajAyarlari();
  final eklenti = SahteBildirimEklentisi();
  final kopru = _Kopru();
  final claude = _Claude();
  final bildirimler = KocBildirimDeposu(db, clock: () => simdi);
  final sohbet = KocSohbetDeposu(db, clock: () => simdi);
  final kap = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => simdi),
    kocMesajVarsayilanAcikProvider.overrideWithValue(true),
    kocBildirimAktifProvider.overrideWithValue(true),
    apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(const ApiKey('sk-ant-api03-DENEME-1234567890abcd'))),
    claudeClientProvider.overrideWithValue(ClaudeClient(transport: claude)),
    kontrolKoprusuProvider.overrideWithValue(kopru),
    kocBildirimServisiProvider.overrideWithValue(KocBildirimServisi(
      plugin: eklenti,
      bildirimler: bildirimler,
      girdiOkuyucu: KocMesajGirdiOkuyucu(db, bildirimler),
      sohbet: sohbet,
      ayarOku: () async => ayar,
      clock: () => simdi,
      takvimOku: () => TakvimDeposu(db).hepsi(),
      sorular: KocSoruServisi(db, sohbet: sohbet, ayarOku: () async => ayar, clock: () => simdi),
    )),
  ]);
  addTearDown(kap.dispose);
  final out = <Dusen>[];
  for (var g = 0; g < gunSayisi; g++) {
    simdi = DateTime(2026, 11, 30 + g, 7, 30);
    await kap.read(kocYenidenPlanlaProvider)();
    // Sabah sorusu cevaplandı.
    for (final r in await (db.select(db.kocTakipler)..where((t) => t.durum.equals('soruldu'))).get()) {
      await kap.read(kocSoruServisiProvider).cevapla(r.id);
    }
    await kap.read(kocYenidenPlanlaProvider)(sor: false);
    final son = DateTime(2026, 12, 1 + g, 0, 30);
    for (var n = 0; n < 200; n++) {
      final z = eklenti.bekleyen.values.toList()..sort((a, b) => a.zaman.compareTo(b.zaman));
      final bildirim = z.isEmpty ? null : DateTime.fromMillisecondsSinceEpoch(z.first.zaman.millisecondsSinceEpoch);
      final kontrol = kopru.sonraki;
      final t = [bildirim, kontrol].whereType<DateTime>().fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
      if (t == null || t.isAfter(son)) break;
      if (t.isAfter(simdi)) simdi = t;
      if (bildirim == t) {
        eklenti.goster(z.first.id);
        final s = (await bildirimler.bul(KocBildirimServisi.yuktenKimlik(z.first.yuk)!))!;
        out.add((zaman: t, neden: s.neden, metin: s.metin));
        continue;
      }
      final once = {for (final b in await bildirimler.sonGunler()) if (b.sablon == 'kontrol') b.id};
      await kap.read(kocKontrolProvider)();
      await kap.read(kocYenidenPlanlaProvider)(sor: false, kontrolden: true);
      for (final b in await bildirimler.sonGunler()) {
        if (b.sablon == 'kontrol' && !once.contains(b.id)) out.add((zaman: t, neden: b.neden, metin: b.metin));
      }
    }
  }
  // ignore: avoid_print
  print('CIKIS: $ad (${claude.istek} istek)\n${out.map((d) => 'CIKIS:   ${gunKisaAdlari[d.zaman.weekday - 1]} ${saatMetni(d.zaman.hour * 60 + d.zaman.minute)}  ${d.neden}  "${d.metin}"').join('\n')}');
  return out;
}

void main() {
  bool soru(Dusen d, String on) => d.neden.startsWith(on);
  bool arada(Dusen d, int bas, int bit) => d.zaman.hour * 60 + d.zaman.minute >= bas && d.zaman.hour * 60 + d.zaman.minute < bit;

  test('okul, DYK ve etüt saatleri girili: çıkışta soru gelir, içindeyken hiçbir şey gelmez', () async {
    final l = await gunBenzet('okul + DYK + etüt', [...okul, ...dyk, ...etut]);
    expect(l.where((d) => arada(d, 510, 1055)), isEmpty, reason: 'okulda ve DYK\'da sus');
    expect(l.where((d) => arada(d, 1140, 1250)), isEmpty, reason: 'etütte ve arasında sus');
    final cikis = l.where((d) => soru(d, 'okul:') || soru(d, 'kurs:')).toList();
    expect(cikis, isNotEmpty, reason: 'okul ve DYK bitince sorulur');
    expect(arada(cikis.first, 1055, 1055 + 30), isTrue);
    expect(l.where((d) => soru(d, 'calisma:') && arada(d, 1250, 1250 + 30)), hasLength(1), reason: 'etütten çıkınca bir kez');
  });

  test('DYK yok: okul bitince sorulur', () async {
    final l = await gunBenzet('yalnız okul', okul);
    expect(l.where((d) => soru(d, 'okul:') && arada(d, 950, 980)), hasLength(1));
  });

  test('hiç saat girilmemiş', () async {
    final l = await gunBenzet('saat yok', const []);
    expect(l.where((d) => soru(d, 'okul:')), isNotEmpty);
    expect(l.where((d) => arada(d, 510, 1055)), isEmpty, reason: 'saat bilinmiyorsa DYK sürüyor olabilir');
  });

  test('beş gün hiç cevap yok: çıkış soruları yine gelir', () async {
    final l = await gunBenzet('beş gün cevapsız', [...okul, ...dyk, ...etut], gunSayisi: 5);
    for (var g = 0; g < 5; g++) {
      final gun = [for (final d in l) if (d.zaman.day == DateTime(2026, 11, 30 + g).day) d];
      expect(gun.where((d) => soru(d, 'okul:') || soru(d, 'kurs:')), isNotEmpty, reason: 'gün $g');
      expect(gun.where((d) => soru(d, 'calisma:')), isNotEmpty, reason: 'gün $g');
    }
  });
}
