import 'package:drift/drift.dart' show QueryExecutor, QueryInterceptor, ApplyInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_arama_deposu.dart';
import 'package:kocum/features/koc/data/koc_ayar_deposu.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/data/koc_hakkimda_deposu.dart';
import 'package:kocum/features/koc/data/koc_kullanim_deposu.dart';
import 'package:kocum/features/koc/data/koc_okuma_gunlugu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_veri_okuyucu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/koc/domain/koc_ara.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_hakkimda_oneri.dart';

final simdi = DateTime(2026, 11, 29, 12);

class _Kaydedici extends QueryInterceptor {
  final sorgular = <String>[];
  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor e, String statement, List<Object?> args) {
    sorgular.add(statement);
    return super.runSelect(e, statement, args);
  }
}

Future<AppDatabase> _open([QueryExecutor? executor]) async {
  final db = AppDatabase(executor ?? NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

Future<void> _anlik(AppDatabase d, String id, String body, {int? mood, DateTime? t}) => d.into(d.anlikNotes).insert(AnlikNotesCompanion.insert(
    id: id, createdAt: t ?? DateTime(2026, 11, 28), updatedAt: t ?? DateTime(2026, 11, 28), body: body, searchText: Value(normalize(body)), mood: Value(mood)));

String normalize(String s) => s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase().replaceAll('ı', 'i').replaceAll('ş', 's').replaceAll('ç', 'c').replaceAll('ğ', 'g').replaceAll('ö', 'o').replaceAll('ü', 'u');

Future<void> _kart(AppDatabase d, String id, {String konu = 'Türev', String durum = 'wrong', String? not, DateTime? t}) =>
    d.into(d.questionCards).insert(QuestionCardsCompanion.insert(
          id: id,
          status: durum,
          origin: 'independent',
          sourceName: 'x',
          subject: 'TYT Matematik',
          difficulty: 3,
          searchText: normalize('$konu ${not ?? ''}'),
          createdAt: t ?? DateTime(2026, 11, 25),
          topicText: Value(konu),
          note: Value(not),
        ));

Future<void> _oturum(AppDatabase d, String id, DateTime basla, int dk) => d.into(d.studySessions).insert(
    StudySessionsCompanion.insert(id: id, status: 'completed', startedAt: basla, endedAt: Value(basla.add(Duration(minutes: dk)))));

Future<void> _uyku(AppDatabase d, String gun, int dk) => d.into(d.saglikGunluk).insert(
    SaglikGunlukCompanion.insert(id: 'sg$gun', gun: gun, kaynak: 'manuel', createdAt: simdi, updatedAt: simdi, uykuToplamDk: Value(dk)));

void main() {
  group('veri okuyucu', () {
    test('gizli kart ve gizli anlık not okunmaz; mood da gizliyle birlikte gider', () async {
      final d = await _open();
      await _kart(d, 'k1');
      await _kart(d, 'k2');
      await _anlik(d, 'a1', 'görünür', mood: 4);
      await _anlik(d, 'a2', 'gizli not', mood: 1);
      final g = KocGizliDeposu(d);
      await g.ekle('question_cards', 'k2');
      await g.ekle('anlik_notes', 'a2');
      final v = await KocVeriOkuyucu(d).oku(simdi: simdi);
      expect(v.sorular, hasLength(1));
      expect(v.anlikNotlar.map((a) => a.mood), [4]);
    });

    test('oturum süresi, deneme neti ve plan ilerlemesi gerçek sütunlardan okunur', () async {
      final d = await _open();
      await _oturum(d, 'o1', DateTime(2026, 11, 27, 9), 45);
      await d.into(d.studySessions).insert(StudySessionsCompanion.insert(id: 'o2', status: 'running', startedAt: DateTime(2026, 11, 28, 9)));
      await d.into(d.mockExams).insert(MockExamsCompanion.insert(id: 'e1', title: 'TYT 1', kind: 'tyt', takenOn: DateTime(2026, 11, 1), createdAt: simdi));
      await d.into(d.mockExamSections).insert(MockExamSectionsCompanion.insert(
          id: 's1', examId: 'e1', subject: 'TYT Matematik', questionCount: 40, correct: 28, wrong: 6, blank: 6, sortOrder: 0));
      await d.into(d.studyPlans).insert(StudyPlansCompanion.insert(id: 'p1', title: 'Kasım', startsOn: DateTime(2026, 11, 1), endsOn: DateTime(2026, 12, 20), createdAt: simdi));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't1', planId: 'p1', title: 'a', sortOrder: 0, isDone: const Value(true)));
      await d.into(d.planTasks).insert(PlanTasksCompanion.insert(id: 't2', planId: 'p1', title: 'b', sortOrder: 1));
      final v = await KocVeriOkuyucu(d).oku(simdi: simdi);
      expect(v.oturumlar.single.dakika, 45);
      expect(v.denemeler.single.net, closeTo(26.5, 1e-9));
      expect((v.planlar.single.gorevToplam, v.planlar.single.gorevBitti), (2, 1));
    });

    test('uyku false iken sağlık tablosu SORGULANMAZ ve uyku null; true iken okunur', () async {
      final kayit = _Kaydedici();
      final d = await _open(NativeDatabase.memory().interceptWith(kayit));
      await _uyku(d, '2026-11-27', 420);
      await _uyku(d, '2026-11-28', 360);
      kayit.sorgular.clear();
      final yok = await KocVeriOkuyucu(d).oku(simdi: simdi);
      expect(yok.uyku, isNull);
      expect(kayit.sorgular.where((s) => s.contains('saglik_')), isEmpty);
      final var_ = await KocVeriOkuyucu(d).oku(simdi: simdi, uyku: true);
      expect(var_.uyku!.map((u) => u.dakika), [420, 360]);
      expect(kayit.sorgular.where((s) => s.contains('saglik_gunluk')), hasLength(1));
    });
  });

  group('arama', () {
    test('Türkçe İ/ı duyarsız; anlık, soru, sayfa, sohbet; gizli süzülür', () async {
      final d = await _open();
      await _anlik(d, 'a1', 'ISI problemi çalıştım');
      await _anlik(d, 'a2', 'ısı gizli not');
      await _kart(d, 'k1', konu: 'Işık', not: 'IŞIK kırılması');
      await _kart(d, 'k2', konu: 'Işık', not: 'gizli ışık');
      await d.into(d.inkPageText).insert(InkPageTextCompanion.insert(id: 'p1', pageId: 'sayfa1', body: const Value('Isı ve sıcaklık notları'), recognizedAt: simdi, createdAt: simdi, updatedAt: simdi));
      await d.into(d.inkPageText).insert(InkPageTextCompanion.insert(id: 'p2', pageId: 'sayfa2', body: const Value('ısı gizli sayfa'), recognizedAt: simdi, createdAt: simdi, updatedAt: simdi));
      final sohbet = KocSohbetDeposu(d, clock: () => simdi);
      await sohbet.ekle(rol: 'ogrenci', metin: 'Isı konusunu sordum');
      final gizliSohbet = await sohbet.ekle(rol: 'koc', metin: 'ısı gizli cevap');
      final g = KocGizliDeposu(d);
      await g.ekle('anlik_notes', 'a2');
      await g.ekle('question_cards', 'k2');
      await g.ekle('ink_note_pages', 'sayfa2');
      await g.ekle('koc_sohbet', gizliSohbet.id);

      final ara = KocAramaDeposu(d);
      final isi = await ara.ara('ISI'); // 'ışık' da 'isi' ile başlar: alt dizgi eşleşmesi tasarım gereği
      expect({for (final p in isi) '${p.tur.anahtar}:${p.id}'}, {'anlik:a1', 'soru:k1', 'sayfa:sayfa1', 'sohbet:${(await sohbet.hepsi()).first.id}'});
      final isik = await ara.ara('ışık', turler: {AraTur.soru});
      expect(isik.map((p) => p.id), ['k1']);
      expect(isik.single.parca, contains('IŞIK'));
      expect(await ara.ara('   '), isEmpty);
      expect(await ara.ara('ISI', turler: {AraTur.anlik}, sinir: 1), hasLength(1));
    });

    test('LIKE joker karakterleri sorguda sızmaz', () async {
      final d = await _open();
      await _anlik(d, 'a1', 'yüzde 50 oldu');
      expect(await KocAramaDeposu(d).ara('%'), isEmpty);
    });
  });

  group('araçlar ve okuma günlüğü', () {
    test('her çağrı TAM BİR günlük satırı yazar; içerik yazılmaz', () async {
      final d = await _open();
      await _anlik(d, 'a1', 'çok gizli içerik kelimesi', mood: 3);
      final a = KocAraclari(d, kanal: 'uygulama', clock: () => simdi);
      await a.ozet();
      await a.iliski();
      await a.ara('kelimesi');
      final rows = await d.select(d.kocOkumaGunlugu).get();
      expect(rows.map((r) => (r.kanal, r.komut)), [('uygulama', 'ozet'), ('uygulama', 'iliski'), ('uygulama', 'ara')]);
      expect(rows.every((r) => !r.turler.contains('içerik') && !r.adet.contains('içerik')), isTrue);
      expect(rows.last.adet, contains('"anlik":1'));
      expect(rows.first.zaman, greaterThan(0));
      // Günlük yerel tablodur: deftere girmez.
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_okuma_gunlugu'").get(), isEmpty);
    });

    test('özet ve ilişki gizliyi içermez; uyku yalnız izin varsa', () async {
      final d = await _open();
      for (var i = 0; i < 9; i++) {
        await _kart(d, 'k$i', konu: 'GIZLIKONU');
      }
      for (var i = 0; i < 9; i++) {
        await KocGizliDeposu(d).ekle('question_cards', 'k$i');
      }
      for (var i = 0; i < 25; i++) {
        await _uyku(d, '2026-11-${(i + 1).toString().padLeft(2, '0')}', 420);
      }
      final izinsiz = await KocAraclari(d, kanal: 'mcp', clock: () => simdi).ozet();
      expect(izinsiz, isNot(contains('GIZLIKONU')));
      expect(izinsiz, isNot(contains('Uyku')));
      expect(await KocAraclari(d, kanal: 'mcp', clock: () => simdi).iliski(), isNot(contains('uyku')));
      expect(await KocAraclari(d, kanal: 'uygulama', uyku: true, clock: () => simdi).ozet(), contains('Uyku:'));
    });

    test('kilitli günlük: query_only açıkken yazar, sonra YENİDEN kilitler (hata olsa da)', () async {
      final d = await _open();
      await lockReadOnly(d);
      await expectLater(d.customStatement("INSERT INTO koc_kullanim (id) VALUES ('x')"), throwsA(anything));
      final a = KocAraclari(d, kanal: 'mcp', gunluk: KilitliDbOkumaGunlugu(d), clock: () => simdi);
      await a.ozet();
      expect(await d.select(d.kocOkumaGunlugu).get(), hasLength(1));
      await expectLater(d.customStatement("INSERT INTO koc_kullanim (id) VALUES ('y')"), throwsA(anything));
      expect((await d.customSelect('PRAGMA query_only').getSingle()).read<int>('query_only'), 1);
      // Yazma hata verirse bile kilit geri gelir.
      await expectLater(KilitliDbOkumaGunlugu(d).yaz(kanal: 'mcp', komut: 'ozet', turler: const [], adet: const {}), completes);
      await d.customStatement('PRAGMA query_only = OFF');
      await d.customStatement('DROP TABLE koc_okuma_gunlugu');
      await d.customStatement('PRAGMA query_only = ON');
      await expectLater(KilitliDbOkumaGunlugu(d).yaz(kanal: 'mcp', komut: 'ozet', turler: const [], adet: const {}), throwsA(anything));
      expect((await d.customSelect('PRAGMA query_only').getSingle()).read<int>('query_only'), 1);
    });
  });

  group('depolar', () {
    test('sohbet: ekle, sırala, son N, sil, geçersiz rol', () async {
      final d = await _open();
      var t = DateTime(2026, 11, 29, 9);
      final s = KocSohbetDeposu(d, clock: () => t = t.add(const Duration(minutes: 1)));
      await s.ekle(rol: 'ogrenci', metin: 'bir');
      await s.ekle(rol: 'koc', metin: 'iki', kaynak: 'claude', model: 'claude-sonnet-5-5');
      final son = await s.ekle(rol: 'ogrenci', metin: 'üç');
      expect((await s.hepsi()).map((m) => m.metin), ['bir', 'iki', 'üç']);
      expect((await s.hepsi(son: 2)).map((m) => m.metin), ['iki', 'üç']);
      expect((await s.hepsi())[1].model, 'claude-sonnet-5-5');
      await s.sil(son.id);
      expect(await s.hepsi(), hasLength(2));
      expect(() => s.ekle(rol: 'x', metin: 'y'), throwsArgumentError);
    });

    test('hakkımda: ekle, düzenle, sil, sıra; boş ve geçersiz tür reddedilir', () async {
      final d = await _open();
      final h = KocHakkimdaDeposu(d, clock: () => simdi);
      final a = await h.ekle('  Okul: lise  ');
      final b = await h.ekle('Pazar 40 dk', tur: 'oruntu', kaynak: 'koc');
      expect((await h.hepsi()).map((x) => (x.metin, x.tur, x.sira)), [('Okul: lise', 'olgu', 0), ('Pazar 40 dk', 'oruntu', 1)]);
      await h.duzenle(a, 'Okul: lise 11');
      expect((await h.hepsi()).first.metin, 'Okul: lise 11');
      await h.sil(b);
      expect(await h.hepsi(), hasLength(1));
      expect(() => h.ekle(' '), throwsArgumentError);
      expect(() => h.ekle('x', tur: 'teshis'), throwsArgumentError);
      expect(hakkimdaTurleri, {'olgu', 'oruntu'});
    });

    test('gizli: yalnız gizlenebilir tablo; ekle yinelenmez; kaldır', () async {
      final d = await _open();
      final g = KocGizliDeposu(d, clock: () => simdi);
      await g.ekle('anlik_notes', 'x');
      await g.ekle('anlik_notes', 'x');
      expect(await g.sayi(), 1);
      expect(() => g.ekle('study_sessions', 'x'), throwsArgumentError);
      expect(await g.gizliMi('anlik_notes', 'x'), isTrue);
      await g.kaldir('anlik_notes', 'x');
      expect(await g.gizliMi('anlik_notes', 'x'), isFalse);
    });

    test('kullanım: gün başına toplanır, yerel tablo (deftere girmez)', () async {
      final d = await _open();
      var t = DateTime(2026, 11, 29, 10);
      final k = KocKullanimDeposu(d, clock: () => t);
      await k.ekle(const KocToken(input: 10, output: 20, cacheRead: 5, cacheCreation: 3), model: 'claude-sonnet-5-5');
      await k.ekle(const KocToken(input: 1, output: 2), model: 'claude-haiku-5-5', arama: 1);
      var b = await k.bugun();
      expect((b.istek, b.input, b.output, b.cacheRead, b.cacheCreation, b.gun), (2, 11, 22, 5, 3, '2026-11-29'));
      // Sonnet 20 + 200 + 0,5 + 7,5; Haiku 0,1 + 1 ve bir arama 10.000.
      expect(b.mikro, 228 + 10001);
      t = DateTime(2026, 11, 30, 1);
      expect((await k.bugun()).istek, 0);
      await k.ekle(const KocToken(input: 7), model: 'claude-opus-5-5');
      expect(((await k.bugun()).input, (await k.bugun()).mikro), (7, 28));
      expect(await k.ayIzle().first, 10257, reason: 'kasımın iki günü');
      t = DateTime(2027, 1, 2);
      expect(await k.ayIzle().first, 0);
      await k.ekle(const KocToken(input: 1000), model: 'claude-fable-5-2');
      expect(await k.ayIzle().first, 8000);
      final sakli = (await d.select(d.appMeta).get()).firstWhere((m) => m.metaKey == 'koc.maliyet').metaValue;
      expect(sakli, isNot(contains('2026-11')), reason: 'yalnız bu ay ve geçen ay saklanır');
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_kullanim'").get(), isEmpty);
    });

    test('ayarlar app_meta koc.ayarlar anahtarında; API anahtarı alanı yok', () async {
      final d = await _open();
      final s = KocAyarDeposu(d);
      expect((await s.oku()).model, KocModelSecimi.sonnet);
      await s.yaz(const KocAyarlari(model: KocModelSecimi.opus, gunlukSent: 25, webSinir: 20));
      final r = await s.oku();
      expect((r.model, r.gunlukSent, r.webSinir), (KocModelSecimi.opus, 25, 20));
      final raw = (await d.select(d.appMeta).get()).single;
      expect(raw.metaKey, 'koc.ayarlar');
      expect(raw.metaValue.toLowerCase(), isNot(contains('sk-ant')));
      expect(raw.metaValue.toLowerCase(), isNot(contains('anahtar')));
    });
  });
}

/// Salt okunur bağlantı: araçların yazamadığını sınamak için.
Future<void> lockReadOnly(AppDatabase db) async {
  await db.customSelect('SELECT 1').get();
  await db.customStatement('PRAGMA query_only = ON');
}
