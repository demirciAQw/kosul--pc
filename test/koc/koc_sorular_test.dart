import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/text/turkish_text.dart';
import 'package:kocum/features/koc/data/koc_cizelge_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart' show yasakSozcukler;
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/koc/domain/konu_durumu.dart';
import 'package:kocum/features/koc/domain/koc_gorev.dart';
import 'package:kocum/features/takvim/domain/calisma_saatleri.dart';

import 'gorev_yardimci.dart';

final _simdi = DateTime(2026, 11, 30, 21); // Pazartesi

class _K {
  _K(this.db);
  final AppDatabase db;
  DateTime simdi = _simdi;
  KocMesajAyarlari ayar = const KocMesajAyarlari();
  late final sohbet = KocSohbetDeposu(db, clock: () => simdi);
  late final servis = KocSoruServisi(db, sohbet: sohbet, ayarOku: () async => ayar, clock: () => simdi);

  Future<void> kalem(String id, String tur, String baslik, int bas, int bit) => db.into(db.takvimKalemleri).insert(
      TakvimKalemleriCompanion.insert(id: id, tur: tur, baslik: baslik, gunler: 127, baslangicDk: bas, bitisDk: bit, createdAt: _simdi, updatedAt: _simdi));

  Future<void> oturum(String id, DateTime bas, DateTime bit, {int? yanlis, int? bos}) async {
    await db.into(db.studySessions).insert(StudySessionsCompanion.insert(id: id, status: 'completed', startedAt: bas, endedAt: Value(bit)));
    await db.into(db.sessionItems).insert(SessionItemsCompanion.insert(id: 'i$id', sessionId: id, label: '345 AYT Mat › Türev testi 3', pages: const [], sortOrder: 0, wrong: Value(yanlis), blank: Value(bos), correct: Value(yanlis == null ? null : 10)));
  }

  Future<List<KocTakipRow>> satirlar() => (db.select(db.kocTakipler)).get();
}

Future<_K> _kur({Set<String> acik = const {gorevEtut, gorevMerak}}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  await gorevleriKapat(db, acik: acik);
  return _K(db);
}

void main() {
  group('hangi soru', () {
    KocSoru s(String a, [SoruOlayi o = SoruOlayi.merak]) => KocSoru(olay: o, anahtar: a, metin: a);
    SorulmusSoru e(String a, DateTime z, {SoruOlayi o = SoruOlayi.merak, bool bekliyor = false, bool cevaplandi = false, bool form = false}) =>
        (anahtar: a, olay: o, zaman: z, bekliyor: bekliyor, cevaplandi: cevaplandi, form: form);

    test('olay önce gelir ve bir kez sorulur', () {
      final o = [s('oturum:1', SoruOlayi.oturum)];
      expect(siradakiSoru(simdi: _simdi, olaylar: o, meraklar: [s('m')], gecmis: const [])!.anahtar, 'oturum:1');
      expect(siradakiSoru(simdi: _simdi, olaylar: o, meraklar: const [], gecmis: [e('oturum:1', _simdi, o: SoruOlayi.oturum)]), isNull);
    });

    test('olaylar üst üste yağmaz: bekleyen ya da az önceki sorunun ardından beklenir, biten oturum hariç', () {
      final o = [s('yapilacak:1', SoruOlayi.yapilacak)];
      KocSoru? m(List<SorulmusSoru> g, [List<KocSoru>? l]) => siradakiSoru(simdi: _simdi, olaylar: l ?? o, meraklar: const [], gecmis: g);
      expect(m([e('x', _simdi.subtract(const Duration(minutes: 1)))]), isNull);
      expect(m([e('x', _simdi.subtract(const Duration(hours: 1)), bekliyor: true)]), isNull);
      expect(m([e('x', _simdi.subtract(const Duration(minutes: 1)), bekliyor: true)], [s('oturum:1', SoruOlayi.oturum)])!.anahtar, 'oturum:1');
      expect(m([e('x', _simdi.subtract(const Duration(minutes: 21)))])!.anahtar, 'yapilacak:1');
      expect(m([e('x', _simdi.subtract(const Duration(hours: 3)), bekliyor: true)])!.anahtar, 'yapilacak:1');
    });

    test('çıkış sorusu merak sorusunun ardında beklemez, yalnız cevapsız başka bir çıkış sorusunu bekler', () {
      KocSoru? m(List<SorulmusSoru> g) => siradakiSoru(simdi: _simdi, olaylar: [s('okul:1', SoruOlayi.okul)], meraklar: const [], gecmis: g);
      final az = _simdi.subtract(const Duration(minutes: 1));
      expect(m([e('m', az, bekliyor: true, o: SoruOlayi.merak)])!.anahtar, 'okul:1');
      expect(m([e('calisma:1', az, bekliyor: true, o: SoruOlayi.calisma, form: true)]), isNull);
      expect(m([e('okul:1', az, o: SoruOlayi.okul)]), isNull, reason: 'aynı soru iki kez sorulmaz');
    });

    test('merak: bekleyen soru varken, 3 saat dolmadan ve günde ikiden çok sorulmaz', () {
      KocSoru? m(List<SorulmusSoru> g) => siradakiSoru(simdi: _simdi, olaylar: const [], meraklar: [s('m1'), s('m2')], gecmis: g);
      expect(m(const [])!.anahtar, 'm1');
      expect(m([e('x', _simdi.subtract(const Duration(hours: 1)), bekliyor: true, o: SoruOlayi.yapilacak)]), isNull);
      expect(m([e('x', _simdi.subtract(const Duration(hours: 2)))]), isNull);
      expect(m([e('m1', _simdi.subtract(const Duration(hours: 4)))])!.anahtar, 'm2');
      expect(m([e('a', _simdi.subtract(const Duration(hours: 4))), e('b', _simdi.subtract(const Duration(hours: 9)))]), isNull);
    });

    test('formla cevaplanan sorunun ardından sıradaki hemen gelir; koçun görevleri günde üçü geçmez', () {
      final o = [s('bos:x', SoruOlayi.bosZaman)];
      KocSoru? m(List<SorulmusSoru> g, [List<KocSoru>? l]) => siradakiSoru(simdi: _simdi, olaylar: l ?? o, meraklar: const [], gecmis: g);
      expect(m([e('uyku:x', _simdi, o: SoruOlayi.uyku, cevaplandi: true, form: true)])!.anahtar, 'bos:x');
      expect(m([e('uyku:x', _simdi, o: SoruOlayi.uyku, form: true)]), isNull);
      final g = [for (var i = 0; i < 3; i++) e('g$i', _simdi.subtract(Duration(hours: 3 + i)), o: SoruOlayi.gorev)];
      expect(m(g, [s('g9', SoruOlayi.gorev)]), isNull);
      expect(m(g.sublist(1), [s('g9', SoruOlayi.gorev)])!.anahtar, 'g9');
    });

    test('günlük anahtar: cevaplanana kadar o gün en çok iki kez', () {
      expect(gunlukAnahtar('uyku:g', const [], _simdi), 'uyku:g');
      expect(gunlukAnahtar('uyku:g', [e('uyku:g', _simdi.subtract(const Duration(hours: 1)))], _simdi), isNull);
      expect(gunlukAnahtar('uyku:g', [e('uyku:g', _simdi.subtract(const Duration(hours: 4)))], _simdi), 'uyku:g:2');
      expect(gunlukAnahtar('uyku:g', [e('uyku:g', _simdi.subtract(const Duration(hours: 4)), cevaplandi: true)], _simdi), isNull);
      expect(gunlukAnahtar('uyku:g', [e('uyku:g', _simdi.subtract(const Duration(hours: 9))), e('uyku:g:2', _simdi.subtract(const Duration(hours: 4)))], _simdi), isNull);
    });

    test('sorulacak bir şey yoksa susar', () {
      expect(siradakiSoru(simdi: _simdi, olaylar: const [], meraklar: const [], gecmis: const []), isNull);
    });
  });

  test('metinler: yanlış varsa fotoğraf ister, yasak sözcük ve boş ad yok', () {
    final metinler = [
      for (var i = 0; i < 6; i++) ...[
        oturumSorusu(BitenOturum(id: '$i', bas: _simdi, bit: _simdi, baslik: 'Türev testi', yanlis: 3, bos: 1)).metin,
        oturumSorusu(BitenOturum(id: '$i', bas: _simdi, bit: _simdi, baslik: 'Türev testi')).metin,
        oturumSorusu(BitenOturum(id: '$i', bas: _simdi, bit: _simdi, baslik: 'Türev testi', yanlis: 0, bos: 0)).metin,
        yapilacakSorusu(id: '$i', baslik: 'Kimya ödevi', odev: true).metin,
        yapilacakSorusu(id: '$i', baslik: 'Kitap al', odev: false).metin,
        okulSorusu('2026-11-3$i', const ['Fizik', 'Kimya']).metin,
        kursSorusu('$i', const ['Fizik']).metin,
        uykuSorusu('$i').metin,
        bosZamanSorusu('$i').metin,
        calismaSorusu(CalismaSaati(bas: _simdi, bit: _simdi, baslik: 'Akşam etüdü', takvimId: '$i')).metin,
      ],
      okulSorusu('g', const []).metin,
      kursSorusu('g', const []).metin,
      ekranSorusu('g', const [(gun: 'x', dk: 300, uygulamalar: [(ad: 'YouTube', dk: 120)])], uzunSuredirSorulmadi: true)!.metin,
      for (final m in merakAdaylari(MerakGirdisi(simdi: _simdi, konular: [
        for (final h in KonuHali.values) KonuDurumu(ders: 'AYT Fizik', konu: 'Atışlar', hal: h, gerekce: 'x', yanlis: 4, sonIslendi: _simdi),
        const KonuDurumu(ders: 'AYT Kimya', konu: 'Gazlar', hal: KonuHali.soruYok, gerekce: 'x'),
      ]))) m.metin,
    ];
    for (final m in metinler) {
      expect(m.length, lessThan(230), reason: m);
      expect(m.contains('?') || m.contains('at,') || m.contains(' at ') || m.contains('atalım'), isTrue, reason: m);
      final n = ' ${normalizeTr(m)} ';
      for (final y in yasakSozcukler) {
        expect(n.contains(' ${normalizeTr(y)} '), isFalse, reason: '"$m" içinde "$y"');
      }
    }
    expect(oturumSorusu(BitenOturum(id: '1', bas: _simdi, bit: _simdi, baslik: 'T', yanlis: 2)).metin.toLowerCase(), contains('fotoğraf'));
  });

  group('servis', () {
    test('biten oturumu bir kez sorar, metni sohbete düşer; cevap yazılınca kapanır', () async {
      final k = await _kur();
      await k.oturum('o', DateTime(2026, 11, 30, 19), DateTime(2026, 11, 30, 20), yanlis: 4, bos: 1);
      final s = await k.servis.guncelle();
      expect((s!.olay, s.anahtar), (SoruOlayi.oturum, 'oturum:o'));
      expect(s.metin, contains('Türev testi 3'));
      expect((await k.sohbet.hepsi()).single.kaynak, 'bildirim');
      expect((await k.servis.izle().first)!.id, s.id);
      await k.servis.guncelle();
      expect(await k.sohbet.hepsi(), hasLength(1));
      await k.servis.cevaplandi();
      expect(await k.servis.izle().first, isNull);
      expect((await k.satirlar()).single.durum, 'cevaplandi');
    });

    test('çalışma saati bitince sorar; o saatte oturum varsa ya da sonucu yazılıysa sormaz', () async {
      final k = await _kur();
      await k.kalem('e', 'etut', 'Akşam etüdü', 19 * 60, 20 * 60);
      expect((await k.servis.guncelle())!.anahtar, 'calisma:etut:e:2026-11-30');
      final b = await _kur();
      await b.kalem('e', 'etut', 'Akşam etüdü', 19 * 60, 20 * 60);
      await b.oturum('o', DateTime(2026, 11, 30, 19, 5), DateTime(2026, 11, 30, 20));
      expect((await b.servis.guncelle())!.anahtar, 'oturum:o');
    });

    test('birkaç etüt birden bittiyse yalnız sonuncusu; gece yarısını geçen çalışma da sorulur', () async {
      final k = await _kur();
      await k.kalem('a', 'etut', 'Etüt 1', 17 * 60, 18 * 60);
      await k.kalem('b', 'etut', 'Etüt 2', 18 * 60, 19 * 60);
      final q = (await k.servis.guncelle())!;
      expect(q.anahtar, 'calisma:etut:b:2026-11-30');
      expect(await k.sohbet.hepsi(), isEmpty, reason: 'formla cevaplanır, sohbete düşmez');
      await k.servis.cevaplandi();
      expect((await k.servis.izle().first)!.id, q.id, reason: 'sohbete yazmak formu kapatmaz');
      await k.servis.cevapla(q.id);
      k.simdi = _simdi.add(const Duration(minutes: 30));
      expect((await k.servis.guncelle())?.olay, isNot(SoruOlayi.calisma));
      final g = await _kur()..simdi = DateTime(2026, 12, 1, 1);
      await g.kalem('c', 'etut', 'Gece', 23 * 60, 30);
      expect((await g.servis.guncelle())!.anahtar, 'calisma:etut:c:2026-11-30');
    });

    test('oturum sürerken "etüt bitti" diye sorulmaz', () async {
      final k = await _kur();
      await k.kalem('d', 'ders', 'Fizik', 8 * 60, 15 * 60);
      await k.kalem('e', 'etut', 'Akşam etüdü', 19 * 60, 20 * 60);
      await k.db.into(k.db.studySessions).insert(StudySessionsCompanion.insert(id: 's', status: 'running', startedAt: DateTime(2026, 11, 30, 19, 5)));
      expect((await k.servis.guncelle())?.olay, isNot(SoruOlayi.calisma));
    });

    test('okul çıkışından sonra sorar; kayıt varsa sormaz', () async {
      final k = await _kur(acik: {gorevOkul})..simdi = DateTime(2026, 11, 30, 16);
      await k.kalem('d', 'ders', 'Fizik', 8 * 60, 15 * 60);
      expect((await k.servis.guncelle())!.metin, contains('Fizik'));
      final b = await _kur(acik: {gorevOkul})..simdi = DateTime(2026, 11, 30, 15, 2);
      await b.kalem('d', 'ders', 'Fizik', 8 * 60, 15 * 60);
      expect((await b.servis.guncelle())?.olay, isNot(SoruOlayi.okul), reason: 'ders yeni bitti');
    });

    test('okul saati bilinmiyorsa bir kez merak eder; aynı anda ikinci soru açmaz', () async {
      final k = await _kur();
      expect((await k.servis.guncelle())!.anahtar, 'merak:okul_saati');
      expect(await k.servis.guncelle(), isNull);
      await k.servis.gec((await k.satirlar()).single.id);
      k.simdi = _simdi.add(const Duration(hours: 1));
      expect(await k.servis.guncelle(), isNull);
      expect([for (final g in await k.servis.gecilenler()) g.anahtar], ['merak:okul_saati']);
    });

    test('kapalıysa, susuyorsa ve sessiz saatte merak sorulmaz', () async {
      final k = await _kur()..ayar = const KocMesajAyarlari(acik: false);
      expect(await k.servis.guncelle(), isNull);
      k.ayar = const KocMesajAyarlari().ucGunSus(_simdi);
      expect(await k.servis.guncelle(), isNull);
      k
        ..ayar = const KocMesajAyarlari()
        ..simdi = DateTime(2026, 11, 30, 23, 50);
      expect(await k.servis.guncelle(), isNull);
    });

    test('yeni soru eskisini kapatır: ekranda tek soru', () async {
      final k = await _kur();
      await k.servis.sor(yapilacakSorusu(id: 'a', baslik: 'A', odev: true));
      final b = await k.servis.sor(yapilacakSorusu(id: 'b', baslik: 'B', odev: true));
      expect((await k.servis.izle().first)!.id, b!.id);
      expect({for (final r in await k.satirlar()) r.anahtar: r.durum}, {'yapilacak:a': 'gecti', 'yapilacak:b': 'soruldu'});
      expect(await k.servis.sor(yapilacakSorusu(id: 'a', baslik: 'A', odev: true)), isNull);
    });

    test('koçun takibi zamanı gelince sorulur; ertelenince yeniden sorulabilir', () async {
      final k = await _kur();
      final c = KocCizelgeDeposu(k.db, clock: () => k.simdi);
      final id = await c.takipEkle(soru: 'Fizik denemesi neden düştü?', sorulacak: _simdi.subtract(const Duration(minutes: 1)));
      expect((await k.servis.guncelle())!.id, id);
      await k.servis.cevaplandi();
      expect(await c.takipErtele(id, _simdi.add(const Duration(hours: 1))), isTrue);
      expect((await c.acikTakipler()).single.sayac, 1);
      k.simdi = _simdi.add(const Duration(hours: 1, minutes: 1));
      expect((await k.servis.guncelle())!.id, id);
      expect(await k.sohbet.hepsi(), hasLength(2));
      expect(await c.takipKapat(id, sonuc: 'cevaplandi'), isTrue);
      expect(await c.takipKapat(id, sonuc: 'cevaplandi'), isFalse);
    });
  });
}
