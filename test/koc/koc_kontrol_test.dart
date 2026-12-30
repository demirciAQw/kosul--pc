// Uygulama kapalıyken yapılan kontrol: kurallar (saf) ve servis (sahte eklenti, sahte Claude, sahte
// ekran ölçümü). Gerçek Claude çağrısı YOK.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/di/core_providers.dart';
import 'package:kocum/features/claude_api/claude_providers.dart';
import 'package:kocum/features/claude_api/data/api_key_store.dart';
import 'package:kocum/features/claude_api/data/claude_client.dart';
import 'package:kocum/features/claude_api/domain/claude_request.dart';
import 'package:kocum/features/ekran/domain/ekran_suresi.dart';
import 'package:kocum/features/ekran/ekran_providers.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_bildirim_deposu.dart';
import 'package:kocum/features/koc/data/koc_kullanim_deposu.dart';
import 'package:kocum/features/koc/data/koc_mesaj_girdi_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_kontrol.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart' show calismaSorusu;
import 'package:kocum/features/koc/koc_bildirim_servisi.dart';
import 'package:kocum/features/koc/koc_kontrol_koprusu.dart';
import 'package:kocum/features/koc/koc_kontrol_servisi.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/takvim/takvim_providers.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

import 'sahte_bildirim_eklentisi.dart';

const _key = ApiKey('sk-ant-api03-SIRRIN-TAMAMI-1234567890abcd');
// 2026-11-30 Pazartesi.
DateTime _t(int s, [int d = 0]) => DateTime(2026, 11, 30, s, d);

const _okul = [
  TakvimKalemi(id: 'm', tur: TakvimTuru.ders, baslik: 'Matematik', gunler: haftaIci, baslangicDk: 510, bitisDk: 600),
  TakvimKalemi(id: 'f', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: haftaIci, baslangicDk: 620, bitisDk: 930),
];
const _etut = TakvimKalemi(id: 'e', tur: TakvimTuru.etut, baslik: 'Akşam etüdü', gunler: haftaIci, baslangicDk: 1080, bitisDk: 1170);

Yapilacak _odev(String id, String baslik, DateTime? son, {YapilacakDurumu durum = YapilacakDurumu.acik}) =>
    Yapilacak(id: id, baslik: baslik, tur: YapilacakTuru.odev, durum: durum, createdAt: _t(8), sonTarih: son);

class _Ekran implements EkranSuresiKaynagi {
  _Ekran(this.oku);
  List<UygulamaSuresi> Function(DateTime, DateTime) oku;
  bool izin = true;
  @override
  bool get destekleniyor => true;
  @override
  Future<bool> izinVarMi() async => izin;
  @override
  Future<bool> izinAc() async => true;
  @override
  Future<bool> uygulamaBilgisiAc() async => true;
  @override
  Future<List<UygulamaSuresi>?> kullanim(DateTime bas, DateTime bit) async => izin ? oku(bas, bit) : null;
}

class _Kopru extends KontrolKoprusu {
  DateTime? sonraki;
  int kez = 0;
  @override
  Future<void> kur(DateTime? t) async {
    sonraki = t;
    kez++;
  }
}

class _Claude implements ClaudeTransport {
  final istekler = <String>[];
  String cevap = 'Hoş geldin. Fizik testi yarına, önce ondan on soru?';
  bool ag = true;
  @override
  Future<ClaudeHttpResponse> send(ClaudeRequest request, {required Duration connectTimeout}) async {
    istekler.add(request.body);
    if (!ag) throw const SocketException('ağ yok');
    String ev(Map<String, Object?> e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n';
    final b = ev({'type': 'message_start', 'message': {'model': 'm', 'usage': {'input_tokens': 1200, 'output_tokens': 1}}}) +
        ev({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}}) +
        ev({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': cevap}}) +
        ev({'type': 'content_block_stop', 'index': 0}) +
        ev({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 60}}) +
        ev({'type': 'message_stop'});
    return ClaudeHttpResponse(status: 200, headers: const {}, body: Stream.value(utf8.encode(b)));
  }
}

class _Kurulum {
  _Kurulum(this.db, {ApiKey? anahtar = _key}) {
    kap = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => simdi),
      kocMesajVarsayilanAcikProvider.overrideWithValue(true),
      kocBildirimAktifProvider.overrideWithValue(true),
      apiKeyStoreProvider.overrideWithValue(FakeApiKeyStore(anahtar)),
      claudeClientProvider.overrideWithValue(ClaudeClient(transport: claude)),
      ekranSuresiKaynagiProvider.overrideWithValue(ekran),
      kontrolKoprusuProvider.overrideWithValue(kopru),
      kocBildirimServisiProvider.overrideWithValue(servis),
    ]);
    addTearDown(kap.dispose);
  }
  final AppDatabase db;
  late final ProviderContainer kap;
  DateTime simdi = _t(8);
  final plugin = SahteBildirimEklentisi();
  final claude = _Claude();
  final kopru = _Kopru();

  /// Her saatin yarısı Instagram'da.
  late final ekran = _Ekran((a, b) => [UygulamaSuresi(ad: 'Instagram', paket: 'ig', dk: b.difference(a).inMinutes ~/ 2)]);
  late final bildirimler = KocBildirimDeposu(db, clock: () => simdi);
  late final sohbet = KocSohbetDeposu(db, clock: () => simdi);
  late final servis = KocBildirimServisi(
    plugin: plugin,
    bildirimler: bildirimler,
    girdiOkuyucu: KocMesajGirdiOkuyucu(db, bildirimler),
    sohbet: sohbet,
    ayarOku: () => KocAyarOku(db).oku(),
    clock: () => simdi,
    takvimOku: () => TakvimDeposu(db).hepsi(),
    sorular: KocSoruServisi(db, sohbet: sohbet, ayarOku: () => KocAyarOku(db).oku(), clock: () => simdi),
  );

  Future<String> kontrol([DateTime? t]) async {
    if (t != null) simdi = t;
    final ne = await kap.read(kocKontrolProvider)();
    await kap.read(kocYenidenPlanlaProvider)(sor: false, kontrolden: true);
    return ne;
  }

  /// Çıkış sorusu cevaplanmış: [gun]de işlenen yazıldı.
  Future<void> okulYaz([DateTime? gun]) => db.into(db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(
      id: 'o${(gun ?? simdi).day}', tarih: gun ?? simdi, ders: 'Fizik', konu: 'Optik', createdAt: simdi, updatedAt: simdi));

  Future<List<KocBildirimSatiri>> giden() async => [for (final b in await bildirimler.sonGunler()) if (b.sablon == 'kontrol') b];
}

/// Ayar deposunun kısa yolu.
class KocAyarOku {
  KocAyarOku(this.db);
  final AppDatabase db;
  Future<KocMesajAyarlari> oku() async => KocMesajAyarlari.ayristir(
      (await (db.select(db.appMeta)..where((m) => m.metaKey.equals(kocMesajAnahtari))).getSingleOrNull())?.metaValue);
}

Future<_Kurulum> _kur({ApiKey? anahtar = _key, bool etut = false}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  final t = TakvimDeposu(db, clock: () => _t(7));
  for (final k in [..._okul, if (etut) _etut]) {
    await t.ekle(tur: k.tur, baslik: k.baslik, gunler: k.gunler, baslangicDk: k.baslangicDk, bitisDk: k.bitisDk);
  }
  return _Kurulum(db, anahtar: anahtar);
}

void main() {
  const ayar = KocMesajAyarlari();
  KontrolGirdisi g(DateTime t, {List<Yapilacak> y = const [], List<CalismaSaati> s = const [], TelefonKullanimi? son, TelefonKullanimi? bugun, int? ort, bool nobette = false, bool yazildi = true, List<(DateTime, DateTime)> o = const []}) =>
      KontrolGirdisi(simdi: t, ayar: ayar, takvim: _okul, saatler: s, yapilacaklar: y, sonSaat: son, bugunTelefon: bugun, ortalamaDk: ort, nobette: nobette, oturumlar: o, okulYazildi: yazildi);
  final yarin = DateTime(2026, 12, 1);

  group('kurallar', () {
    test('okulda, teneffüste ve yolda bulgu yok; eve varınca var, üç saat geçerli', () {
      // Son ders 15:30, eve varış 30 dk.
      for (final t in [_t(9), _t(10, 10), _t(15, 45), _t(15, 59)]) {
        expect(bulgular(g(t, y: [_odev('1', 'Fizik testi', yarin)], son: (dk: 55, uygulamalar: const []))), isEmpty, reason: '$t');
      }
      expect(bulgular(g(_t(16))).single.anahtar, 'donus:2026-11-30');
      expect(bulgular(g(_t(16), yazildi: false)), isEmpty, reason: 'önce çıkış sorusu: koçun mesajı onun yerini almaz');
      expect(bulgular(g(_t(19))).map((b) => b.tur), contains(BulguTuru.donus));
      expect(bulgular(g(_t(19, 1))).map((b) => b.tur), isNot(contains(BulguTuru.donus)));
    });

    test('DYK okulun ardındaysa ondan sonra, akşam kursu beklenmez; ders yoksa dönüş yok', () {
      const dyk = TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'DYK Fizik', gunler: haftaIci, baslangicDk: 940, bitisDk: 1020);
      const kurs = TakvimKalemi(id: 'k', tur: TakvimTuru.ders, baslik: 'Kurs Kimya', gunler: haftaIci, baslangicDk: 1140, bitisDk: 1230);
      expect(donusAni([..._okul, dyk], _t(0), ayar), _t(17, 30));
      expect(donusAni([..._okul, kurs], _t(0), ayar), _t(16));
      expect(donusAni(_okul, DateTime(2026, 12, 5), ayar), isNull); // cumartesi
      // Program girilmemiş hafta içi: okul 16:00'da biter sayılır, öncesi sessiz.
      expect(donusAni(const [], _t(0), ayar), _t(18), reason: 'okulun ardında DYK olabilir');
      expect(kontrolSessiz(_t(10), const [], ayar), isTrue);
    });

    test('etüt sürerken hiçbir bulgu yok; etüdü soran hazır sorudur, kontrol değil', () {
      final y = [_odev('1', 'Fizik testi', yarin)];
      KontrolGirdisi e(DateTime t) => KontrolGirdisi(simdi: t, ayar: ayar, takvim: const [..._okul, _etut], yapilacaklar: y, sonSaat: (dk: 55, uygulamalar: const []));
      expect(bulgular(e(_t(18, 30))), isEmpty);
      expect(bulgular(e(_t(19, 32))).map((b) => b.tur), isNot(contains(BulguTuru.odev)));
      expect(bulgular(e(_t(19, 32))).map((b) => b.tur), contains(BulguTuru.telefon));
    });

    test('akşam ödevi yatmadan iki buçuk saat önce; biten ve uzak ödev sayılmaz; nöbet sürerken susar', () {
      final y = [_odev('1', 'Fizik testi', yarin)];
      expect(bulgular(g(_t(20, 59), y: y)), isEmpty);
      expect(bulgular(g(_t(21), y: y)).single.anahtar, 'odev:2026-11-30');
      expect(bulgular(g(_t(21), y: y, nobette: true)), isEmpty);
      expect(bulgular(g(_t(21), y: [_odev('1', 'Fizik testi', yarin, durum: YapilacakDurumu.bitti), _odev('2', 'Proje', DateTime(2026, 12, 9))])), isEmpty);
    });

    test('telefon: son bir saat yalnız ödev açıkken, gün toplamı ortalamayı aşınca', () {
      const cok = (dk: 45, uygulamalar: [(ad: 'YouTube', dk: 45)]);
      expect(bulgular(g(_t(19, 30), son: cok)), isEmpty);
      final b = bulgular(g(_t(19, 30), son: cok, y: [_odev('1', 'Fizik testi', yarin)])).single;
      expect(b.anahtar, 'telefon:2026-11-30');
      expect(b.yedek, 'Son bir saatin 45 dakikası telefonda geçmiş, en çok YouTube (45 dk). Fizik testi seni bekliyor.');
      expect(bulgular(g(_t(19, 30), bugun: (dk: 240, uygulamalar: const []), ort: 200)), isEmpty);
      expect(bulgular(g(_t(19, 30), bugun: (dk: 240, uygulamalar: const []), ort: 170)).single.anahtar, 'telefon_gun:2026-11-30');
    });

    test('hazır metinlerde suçlama dili yok ve kısa', () {
      final y = [_odev('1', 'Fizik testi', yarin), _odev('2', 'Kimya föyü', yarin)];
      const t = (dk: 200, uygulamalar: [(ad: 'Instagram', dk: 90)]);
      final l = [...bulgular(g(_t(16), y: y, bugun: t)), ...bulgular(g(_t(16))), ...bulgular(g(_t(21), y: y, son: t, bugun: t, ort: 90))];
      expect(l.map((b) => b.tur).toSet(), BulguTuru.values.toSet());
      for (final b in l) {
        for (final x in yasakSozcukler) {
          expect(b.yedek.toLowerCase().contains(x), isFalse, reason: b.yedek);
        }
        expect(b.yedek.length, lessThan(200), reason: b.yedek);
      }
    });

    test('sıradaki kontrol: okulda yok, dönüşte tam vaktinde, sonra yarım saatte bir, gece yok', () {
      DateTime? s(DateTime t, {bool acele = false, Set<String> y = const {}, KocMesajAyarlari a = ayar}) =>
          sonrakiKontrol(simdi: t, ayar: a, takvim: _okul, acele: acele, yazilan: y);
      expect(s(_t(8)), _t(16));
      expect(s(_t(16)), _t(16, 30));
      expect(s(DateTime(2026, 11, 30, 15, 59, 57)), _t(16), reason: 'saniyeler kala bakıldıysa dönüş anı atlanmaz');
      expect(s(_t(16), a: ayar.copyWith(evVarisDk: 45)), _t(16, 15));
      expect(s(_t(19)), _t(19, 30));
      expect(s(_t(19, 30)), _t(20));
      expect(sonrakiKontrol(simdi: _t(17, 30), ayar: ayar, takvim: const [..._okul, _etut]), _t(19, 30), reason: 'etüt 18:00–19:30');
      expect(s(_t(23)), DateTime(2026, 12, 1, 7));
      expect(s(_t(16, 5), acele: true), _t(16, 8));
      expect(s(_t(16, 5), acele: true, y: {'donus:2026-11-30'}), _t(16, 30));
      expect(s(_t(12), acele: true), _t(16));
      expect(s(_t(8), a: ayar.copyWith(kontrol: false)), isNull);
      expect(s(_t(8), a: ayar.copyWith(susBitis: () => DateTime(2026, 12, 2, 8))), DateTime(2026, 12, 2, 16));
    });

    test('koçun cevabı temizlenir', () {
      expect(kontrolMetni('Hoş geldin.\n\nFizik **yarına**.\n<kayit>\n{"a":"x"}\n</kayit>'), 'Hoş geldin. Fizik yarına.');
      expect(kontrolMetni('<kayit>{"a":"x"}'), isNull);
      expect(kontrolMetni('${'Uzun bir cümle. ' * 40}son')!.length, lessThanOrEqualTo(400));
    });

    test('ayar saklanır, eski kayıtta kontrol açık gelir', () {
      expect(KocMesajAyarlari.ayristir('{"acik":true}').kontrol, isTrue);
      final a = KocMesajAyarlari.ayristir(ayar.copyWith(kontrol: false, evVarisDk: 45).toJson());
      expect((a.kontrol, a.evVarisDk), (false, 45));
      expect(KocMesajAyarlari.ayristir('{"ev_varis":7}').evVarisDk, varsayilanEvVaris);
    });
  });

  group('servis', () {
    test('okul yazılınca koç günün kalanına döner: tek istek, sohbette ve bildirimde aynı metin', () async {
      final k = await _kur();
      await YapilacakDeposu(k.db, clock: () => k.simdi).ekle(baslik: 'Fizik testi', tur: YapilacakTuru.odev, sonTarih: yarin);
      await k.kap.read(kocYenidenPlanlaProvider)(sor: false);
      expect(k.kopru.sonraki, _t(16));
      // Çıkış sorusu son dersten hemen sonradır; cevaplanmadan koç yazmaz.
      final okul = (await k.bildirimler.sonGunler()).where((b) => b.neden == 'okul:2026-11-30' && b.durum == 'planli').single;
      expect(okul.zaman.difference(_t(15, 30)).inMinutes, inInclusiveRange(3, 6));
      expect(await k.kontrol(_t(16)), 'söylenecek bir şey yok');
      expect(k.claude.istekler, isEmpty);

      await k.okulYaz();
      expect(await k.kontrol(_t(16)), 'yeni bir şey yok', reason: 'çıkış sorusunun hemen ardından ikinci bildirim gitmez');
      expect(await k.kontrol(_t(16, 30)), 'donus mesajı gitti');
      expect(k.claude.istekler, hasLength(1));
      expect(k.plugin.olaylar, contains('show:${KocBildirimServisi.kontrolNo}'));
      final giden = (await k.giden()).single;
      expect(giden.metin, k.claude.cevap);
      final s = await k.sohbet.hepsi();
      expect(s.single.metin, k.claude.cevap);
      expect(s.single.id, 'b-${giden.id}');
      expect((await k.bildirimler.sonGunler()).where((b) => b.neden == 'okul:2026-11-30' && b.durum == 'planli'), isEmpty);
      expect(k.kopru.sonraki, _t(17));

      // Bildirime dokununca aynı mesaj ikinci kez düşmez.
      expect(await k.servis.dokunuldu(giden.id), isFalse, reason: 'okul formu mesajın üstüne açılmaz');
      expect(await k.sohbet.hepsi(), hasLength(1));
      // Yarım saat sonra aynı şey yeniden yazılmaz.
      expect(await k.kontrol(_t(17)), 'yeni bir şey yok');
      expect(k.claude.istekler, hasLength(1));
      // Okuldan sonra uygulama açılınca döküm sohbete ikinci kez yazılmaz.
      await k.kap.read(kocSoruServisiProvider).raporVer();
      expect((await k.sohbet.hepsi()).where((m) => m.kaynak == 'rapor'), isEmpty);
    });

    test('istekte ölçülenler var, araç ve sohbet geçmişi yok, anahtar gövdede yok', () async {
      final k = await _kur(etut: true);
      await YapilacakDeposu(k.db, clock: () => k.simdi).ekle(baslik: 'Fizik testi', tur: YapilacakTuru.odev, sonTarih: yarin);
      // Etüt ve ödev hatırlatmasını varsayılan ayarda telefon yazar.
      await KocAyarDeposu(k.db).yaz(const KocAyarlari(yerel: false));
      await k.okulYaz();
      await k.kontrol(_t(17));
      final j = jsonDecode(k.claude.istekler.single) as Map<String, Object?>;
      final metin = ((j['messages']! as List).single as Map)['content'] as String;
      expect(metin, contains('Fizik testi: yarın son gün'));
      expect(metin, contains('Bugün telefon:'));
      expect(metin, contains('18:00–19:30 Akşam etüdü'));
      expect(j.containsKey('tools'), isFalse);
      expect(k.claude.istekler.single.contains('SIRRIN'), isFalse);
      // ignore: avoid_print
      print('KONTROL-ISTEK: ${k.claude.istekler.single.length} harf\n$metin');
    });

    test('koçtan gizlenen Hakkımda satırı isteğe girmez', () async {
      final k = await _kur();
      final h = k.kap.read(kocHakkimdaDeposuProvider);
      await h.ekle('ACIK-SATIR');
      await k.kap.read(kocGizliDeposuProvider).ekle('koc_hakkimda', await h.ekle('GIZLI-SATIR'));
      await k.okulYaz();
      await k.kontrol(_t(16));
      expect(k.claude.istekler.single, contains('ACIK-SATIR'));
      expect(k.claude.istekler.single.contains('GIZLI-SATIR'), isFalse);
    });

    test('çıkış sorusu cevaplanmadıkça koç dönüş mesajı yazmaz; uygulamada sorulan etüt ikinci kez yazılmaz', () async {
      final k = await _kur(etut: true);
      await k.kap.read(kocYenidenPlanlaProvider)(sor: false);
      expect(await k.kontrol(_t(17)), isNot(contains('donus')));
      await k.db.into(k.db.kocTakipler).insert(KocTakiplerCompanion.insert(
          id: 't', soru: 'Etüt nasıldı?', sorulacak: _t(19, 31).millisecondsSinceEpoch ~/ 1000, createdAt: 0, durum: const Value('soruldu'), anahtar: Value(calismaSorusu(calismaSaatleri([(await k.kap.read(takvimDeposuProvider).hepsi()).firstWhere((x) => x.tur == TakvimTuru.etut)], const [], _t(0)).single).anahtar)));
      expect(await k.kontrol(_t(19, 40)), isNot(contains('calisma')));
    });

    test('ağ yok, anahtar yok, harcama sınırı dolu: hazır metin gider, çökmez', () async {
      final agsiz = await _kur();
      agsiz.claude.ag = false;
      await agsiz.okulYaz();
      expect(await agsiz.kontrol(_t(16)), 'donus mesajı gitti (hazır metin)');
      expect((await agsiz.giden()).single.metin, startsWith('Derslerini yazdın'));

      final anahtarsiz = await _kur(anahtar: null);
      await anahtarsiz.okulYaz();
      expect(await anahtarsiz.kontrol(_t(16)), 'donus mesajı gitti (hazır metin)');
      expect(anahtarsiz.claude.istekler, isEmpty);

      final dolu = await _kur();
      await dolu.okulYaz();
      await KocKullanimDeposu(dolu.db, clock: () => _t(9)).ekle(const KocToken(output: 100000), model: claudeSonnetModel); // 1 dolar
      expect(await dolu.kontrol(_t(16)), 'donus mesajı gitti (hazır metin)');
      expect(dolu.claude.istekler, isEmpty);
    });

    test('söylenecek şey yokken ve bildirim izni kapalıyken istek gitmez', () async {
      final k = await _kur();
      expect(await k.kontrol(DateTime(2026, 12, 5, 11)), 'söylenecek bir şey yok');
      k.plugin.android.izin = false;
      await k.okulYaz(_t(12));
      expect(await k.kontrol(_t(16)), 'bildirim izni kapalı');
      expect(k.claude.istekler, isEmpty);
      expect(await k.sohbet.hepsi(), isEmpty);
    });

    test('uygulama ekrandayken yazılmaz; kontrol kapalıyken telefona 0 kurulur', () async {
      final k = await _kur();
      k.simdi = _t(16);
      expect(await k.kap.read(kocKontrolProvider)(onde: true), 'uygulama açıktı');
      expect(k.claude.istekler, isEmpty);
      await k.db.into(k.db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocMesajAnahtari, metaValue: const KocMesajAyarlari(kontrol: false).toJson()));
      expect(await k.kontrol(), 'kapalı');
      expect(k.kopru.sonraki, isNull);
      // Kapalıyken okul bildirimi eski vaktindedir.
      k.simdi = _t(8);
      await k.kap.read(kocYenidenPlanlaProvider)(sor: false);
      expect((await k.bildirimler.sonGunler()).where((b) => b.neden == 'okul:2026-11-30' && b.durum == 'planli').single.zaman.isBefore(_t(16)), isTrue);
    });

    test('okunmayan üç mesajdan sonra token harcanmaz', () async {
      final k = await _kur();
      for (var i = 0; i < 4; i++) {
        final t = DateTime(2026, 11, 30 + i, 16, 30);
        await k.okulYaz(t);
        expect(await k.kontrol(t), i < 3 ? 'donus mesajı gitti' : 'donus mesajı gitti (hazır metin)');
      }
      expect(k.claude.istekler, hasLength(3));
    });
  });

  // Bir haftalık benzetim: telefon hep Koçum kapalıyken. Kontroller kurulan anda çalışır.
  test('benzetim: yedi günde kaç kontrol, kaç mesaj, kaç istek', () async {
    final k = await _kur(etut: true);
    final y = YapilacakDeposu(k.db, clock: () => k.simdi);
    k.simdi = _t(7);
    await k.kap.read(kocYenidenPlanlaProvider)(sor: false);
    final gunluk = List.generate(7, (_) => (kontrol: <String>[], mesaj: <String>[]));
    var harf = 0;
    for (var n = 0; n < 400; n++) {
      final t = k.kopru.sonraki!;
      final g = t.difference(DateTime(2026, 11, 30)).inHours ~/ 24;
      if (g > 6) break;
      // Her sabah ertesi güne bir ödev eklenir; ikide biri akşam 20:00'de işaretlenir.
      if (gunluk[g].kontrol.isEmpty) {
        k.simdi = t;
        await y.ekle(baslik: 'Ödev $g', tur: YapilacakTuru.odev, sonTarih: DateTime(2026, 12, 1 + g));
      }
      if (g.isEven && t.hour >= 20) {
        for (final o in await y.hepsi()) {
          if (o.acik) await y.isaretle(o, true);
        }
      }
      // Hafta içi çıkış sorusunu cevaplar.
      if (g < 5 && t.hour == 16 && t.minute == 0) await k.okulYaz(t);
      final ne = await k.kontrol(t);
      gunluk[g].kontrol.add('${t.hour}:${t.minute.toString().padLeft(2, '0')}');
      if (ne.contains('mesajı gitti')) {
        gunluk[g].mesaj.add('${t.hour}:${t.minute.toString().padLeft(2, '0')} ${ne.split(' ').first}');
        // Öğrenci okuyor ama yazmıyor.
        await k.servis.dokunuldu((await k.giden()).last.id);
      }
    }
    for (final i in k.claude.istekler) {
      harf += i.length;
    }
    // ignore: avoid_print
    print('KONTROL: ${k.claude.istekler.length} istek, ortalama ${harf ~/ k.claude.istekler.length} harf\n'
        '${[for (final (i, x) in gunluk.indexed) 'KONTROL: ${gunKisaAdlari[i]} ${x.kontrol.length} kontrol (${x.kontrol.first}–${x.kontrol.last}), mesaj: ${x.mesaj.join(', ')}'].join('\n')}');
    for (final (i, x) in gunluk.indexed) {
      expect(x.kontrol.length, inInclusiveRange(8, 40), reason: 'gün $i');
      expect(x.mesaj.length, lessThanOrEqualTo(4), reason: 'gün $i: ${x.mesaj}');
      if (i < 5) expect(x.mesaj.first, contains('donus'), reason: 'gün $i');
    }
  });
}
