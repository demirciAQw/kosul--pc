import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/database/koc_tables.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/core/ledger/ledger_triggers.dart';
import 'package:kocum/features/question_bank/data/question_card_repository_impl.dart';
import 'package:kocum/features/question_bank/domain/question_card.dart';

final _t = DateTime(2026, 11, 29, 10);

Future<AppDatabase> _open() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

Future<Set<String>> _names(AppDatabase d, String type) async =>
    {for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = '$type'").get()) r.read<String>('name')};

/// Şema 30'daki `koc_kanallar`: proje ve sabitleme sütunları yoktu.
Future<void> _v31SutunlariniDusur(AppDatabase d) async {
  for (final n in ledgerTriggerNames('koc_kanallar')) {
    await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
  }
  await d.customStatement('ALTER TABLE koc_kanallar DROP COLUMN proje_id');
  await d.customStatement('ALTER TABLE koc_kanallar DROP COLUMN sabit');
}

/// Şema 32: çalışma saatleri, koçun takvimi, soru tarifi, alarmlar ve ödevin başlangıcı yoktu.
Future<void> _v33Dusur(AppDatabase d) async {
  for (final t in ['oturum_planlari', 'koc_gunluk', 'soru_ozetleri', 'alarmlar', 'uzun_gorevler']) {
    await d.customStatement('DROP TABLE IF EXISTS $t');
  }
  for (final n in ledgerTriggerNames('yapilacaklar')) {
    await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
  }
  for (final (t, c) in [('yapilacaklar', 'baslangic'), ('yapilacaklar', 'her_gun'), ('yapilacaklar', 'biten_gunler'), ('yapilacaklar', 'hatirlatma'), ('koc_takipler', 'olay'), ('koc_takipler', 'anahtar')]) {
    await d.customStatement('ALTER TABLE $t DROP COLUMN $c');
  }
}

void main() {
  test('şema sürümü 37 ve tek sabit', () async {
    expect(AppDatabase.kSchemaVersion, 37);
    final d = await _open();
    expect(d.schemaVersion, AppDatabase.kSchemaVersion);
    expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
  });

  test('sıfırdan kurulum: altı tablo ve dört indeks', () async {
    final d = await _open();
    expect(await _names(d, 'table'), containsAll([...kocSyncTables, ...kocLocalTables]));
    expect(await _names(d, 'index'), containsAll(['ix_koc_sohbet_zaman', 'ix_koc_gizli_tablo', 'ix_koc_okuma_zaman', 'ix_koc_bildirim_zaman']));
  });

  test('senkron koç tabloları tek sütun id birincil anahtar taşır', () async {
    final d = await _open();
    for (final t in kocSyncTables) {
      final pk = [for (final r in await d.customSelect('PRAGMA table_info($t)').get()) if (r.read<int>('pk') > 0) r.read<String>('name')];
      expect(pk, ['id'], reason: t);
    }
  });

  test('v29 -> v30: kişi adıyla yazılmış etiketler adsız olur; veri, defter ve geri alma bozulmaz', () async {
    final dir = await Directory.systemTemp.createTemp('koc_goc30');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/k.sqlite');
    var d = AppDatabase(NativeDatabase(file));
    await d.customSelect('SELECT 1').get();
    for (final (id, rol) in [('s1', 'veli'), ('s2', 'koc'), ('s3', 'ikinci_gorus')]) {
      await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: id, rol: rol, metin: 'veli dedi ki $id', createdAt: _t));
    }
    for (final (id, kaynak) in [('b1', 'veli_dedi'), ('b2', 'dosya'), ('b3', 'cikarim')]) {
      await d.into(d.kocBilgiler).insert(
          KocBilgilerCompanion.insert(id: id, tur: 'okul', konu: 'Okul', alan: id, deger: 'var', kaynak: kaynak, createdAt: _t, updatedAt: _t));
    }
    for (final (id, kaynak) in [('c1', 'veli_dedi'), ('c2', 'oturum')]) {
      await d.into(d.kocCizelge).insert(KocCizelgeCompanion.insert(id: id, baslangic: 1, tur: 'uyku', kaynak: Value(kaynak), createdAt: 1));
    }
    final defterOnce = (await d.select(d.degisiklikler).get()).length;
    await d.customStatement('PRAGMA user_version = 29');
    await d.close();

    d = AppDatabase(NativeDatabase(file));
    addTearDown(d.close);
    expect({for (final r in await d.select(d.kocSohbet).get()) r.id: (r.rol, r.metin)},
        {'s1': ('ogrenci', 'veli dedi ki s1'), 's2': ('koc', 'veli dedi ki s2'), 's3': ('ikinci_gorus', 'veli dedi ki s3')});
    expect({for (final r in await d.select(d.kocBilgiler).get()) r.id: r.kaynak}, {'b1': 'ogrenci_dedi', 'b2': 'dosya', 'b3': 'cikarim'});
    expect({for (final r in await d.select(d.kocCizelge).get()) r.id: r.kaynak}, {'c1': 'ogrenci_dedi', 'c2': 'oturum'});
    final defter = await d.select(d.degisiklikler).get();
    expect(defter, hasLength(defterOnce)); // göç bir düzenleme sayılmaz
    expect([for (final x in defter) x.yeni ?? ''].join(), allOf(isNot(contains('veli_dedi')), isNot(contains('"rol":"veli"')), contains('veli dedi ki s1')));

    // Defterdeki satır yeni etiketle aynı: eski değişiklik çakışma saymadan geri alınır.
    final defterServisi = LedgerService(d);
    final b1 = defter.firstWhere((x) => x.satirId == 'b1');
    expect(await defterServisi.undoChange(b1.id), UndoResult.done);
    // Tetikleyiciler yeniden açık.
    await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: 's4', rol: 'ogrenci', metin: 'yeni', createdAt: _t));
    expect((await d.select(d.degisiklikler).get()).where((x) => x.satirId == 's4'), hasLength(1));
  });

  test('v30 -> v31: eski sohbetler, saatleri ve ekleri olduğu gibi kalır', () async {
    final dir = await Directory.systemTemp.createTemp('koc_goc31');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/k.sqlite');
    var d = AppDatabase(NativeDatabase(file));
    await d.customSelect('SELECT 1').get();
    await d.into(d.kocKanallar).insert(KocKanallarCompanion.insert(id: 'k1', baslik: 'Türev', createdAt: _t, updatedAt: _t.add(const Duration(hours: 2))));
    await d.into(d.kocKanallar).insert(KocKanallarCompanion.insert(id: 'k2', baslik: 'Eski', arsiv: const Value(true), createdAt: _t, updatedAt: _t));
    for (final (id, kanal, dk) in [('s1', 'ana', 0), ('s2', 'ana', 5), ('s3', 'k1', 90)]) {
      await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(
          id: id, rol: 'ogrenci', metin: 'metin $id', createdAt: _t.add(Duration(minutes: dk)), kanal: Value(kanal), ekler: Value(id == 's2' ? '["koc/a.jpg"]' : '[]')));
    }
    final defterOnce = (await d.select(d.degisiklikler).get()).length;
    await _v31SutunlariniDusur(d);
    await d.customStatement('DROP TABLE koc_projeler');
    await d.customStatement('PRAGMA user_version = 30');
    await d.close();

    d = AppDatabase(NativeDatabase(file));
    addTearDown(d.close);
    expect([for (final r in await d.select(d.kocSohbet).get()) (r.id, r.metin, r.kanal, r.ekler, r.createdAt)], [
      ('s1', 'metin s1', 'ana', '[]', _t),
      ('s2', 'metin s2', 'ana', '["koc/a.jpg"]', _t.add(const Duration(minutes: 5))),
      ('s3', 'metin s3', 'k1', '[]', _t.add(const Duration(minutes: 90))),
    ]);
    expect([for (final r in await d.select(d.kocKanallar).get()) (r.id, r.baslik, r.arsiv, r.projeId, r.sabit, r.updatedAt)],
        [('k1', 'Türev', false, null, false, _t.add(const Duration(hours: 2))), ('k2', 'Eski', true, null, false, _t)]);
    final defter = await d.select(d.degisiklikler).get();
    expect(defter, hasLength(defterOnce)); // göç bir düzenleme sayılmaz
    await d.into(d.kocProjeler).insert(KocProjelerCompanion.insert(id: 'p1', ad: 'Fizik', createdAt: _t, updatedAt: _t));
    expect((await d.select(d.degisiklikler).get()).where((x) => x.tablo == 'koc_projeler'), hasLength(1));
  });

  test('v31 -> v35: sağlık kayıtları kalır, egzersiz sütunları boş gelir', () async {
    final dir = await Directory.systemTemp.createTemp('koc_goc32');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/k.sqlite');
    var d = AppDatabase(NativeDatabase(file));
    await d.customSelect('SELECT 1').get();
    await d.into(d.saglikGunluk).insert(SaglikGunlukCompanion.insert(
        id: 'g1', gun: '2026-11-20', kaynak: 'manuel', createdAt: _t, updatedAt: _t, uykuToplamDk: const Value(400), adim: const Value(5000)));
    await d.customStatement('ALTER TABLE saglik_gunluk DROP COLUMN egzersiz_dk');
    await d.customStatement('ALTER TABLE saglik_gunluk DROP COLUMN egzersiz_ozet');
    await d.customStatement('PRAGMA user_version = 31');
    await d.close();

    d = AppDatabase(NativeDatabase(file));
    addTearDown(d.close);
    final r = await d.select(d.saglikGunluk).getSingle();
    expect((r.uykuToplamDk, r.adim, r.egzersizDk, r.egzersizOzet), (400, 5000, null, null));
    // Sağlık verisi deftere düşmez.
    await d.update(d.saglikGunluk).write(const SaglikGunlukCompanion(egzersizDk: Value(30)));
    expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'saglik_gunluk'").get(), isEmpty);
  });

  group('göç', () {
    Future<void> migrate(int from) async {
      final dir = await Directory.systemTemp.createTemp('koc_goc');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.customSelect('SELECT 1').get();
      await d.into(d.anlikNotes).insert(AnlikNotesCompanion.insert(id: 'eski', createdAt: _t, updatedAt: _t, body: 'eski not', searchText: const Value('eski not')));
      // v24 ve üstünde koç tabloları (bildirimler hariç) zaten vardır.
      // v27 tabloları ve koc_sohbet.kanal/ekler sütunları eski sürümde yoktur.
      if (from >= 27) await _v33Dusur(d);
      // v28 tablosu (koc_dosyalar) v27 ve öncesinde yoktur.
      for (final t in [
        if (from < 27) ...['koc_kanallar', 'takvim_kalemleri', 'yapilacaklar', 'ekran_suresi', 'koc_cizelge', 'okulda_islenen', 'koc_takipler'],
        if (from < 28) 'koc_dosyalar',
        if (from < 29) 'koc_bilgiler',
        'koc_projeler', // v31
        ...['oturum_planlari', 'koc_gunluk', 'soru_ozetleri', 'alarmlar', 'uzun_gorevler'], // v33
        ...['koc_gorevler', 'koc_tablolar', 'koc_tablo_satirlari', 'koc_anlasmalar'], // v35
      ]) {
        await d.customStatement('DROP TABLE IF EXISTS $t');
      }
      if (from >= 27) await _v31SutunlariniDusur(d);
      if (from >= 24 && from < 27) {
        await d.customStatement('DROP INDEX IF EXISTS ix_koc_sohbet_kanal');
        // Defter tetikleyicileri sütunu kullanır; sütun düşmeden önce kalkmalı.
        for (final n in ledgerTriggerNames('koc_sohbet')) {
          await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
        }
        await d.customStatement('ALTER TABLE koc_sohbet DROP COLUMN kanal');
        await d.customStatement('ALTER TABLE koc_sohbet DROP COLUMN ekler');
      }
      for (final t in from < 24 ? [...kocSyncTables, ...kocLocalTables] : from < 25 ? ['koc_bildirimler'] : const <String>[]) {
        await d.customStatement('DROP TABLE IF EXISTS $t');
      }
      await d.customStatement('PRAGMA user_version = $from');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      expect(await _names(d, 'table'), containsAll([...kocSyncTables, ...kocLocalTables, 'anlik_notes']));
      expect((await d.select(d.anlikNotes).getSingle()).body, 'eski not');
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      expect(await _names(d, 'index'), containsAll(['ix_koc_sohbet_zaman', 'ix_koc_gizli_tablo', 'ix_koc_okuma_zaman', 'ix_koc_bildirim_zaman']));
      // Tetikleyiciler baştan kurulmuş: yeni senkron tabloya yazı deftere düşer.
      await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: 's1', rol: 'ogrenci', metin: 'selam', createdAt: _t));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_sohbet'").get(), hasLength(1));
      final satir = await d.select(d.kocSohbet).getSingle();
      expect(satir.kanal, 'ana');
      expect(satir.ekler, '[]');
      expect(await _names(d, 'table'), containsAll(['takvim_kalemleri', 'yapilacaklar', 'ekran_suresi', 'koc_kanallar', 'koc_cizelge', 'okulda_islenen', 'koc_takipler']));
      expect(await _names(d, 'index'), containsAll(['ix_koc_cizelge_bas', 'ix_okulda_islenen_tarih', 'ix_koc_takip_durum', 'ix_koc_dosya_zaman']));
    }

    // v8.5–8.x yedeği (şema 11): yalnız o günün tabloları vardı; soru kartında PDF sütunları yoktu.
    test('v11 -> v35 (v8.5 yedeği): eski veri kalır, sonraki tablolar ve sütunlar kurulur', () async {
      final dir = await Directory.systemTemp.createTemp('koc_goc11');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.customSelect('SELECT 1').get();
      await DriftQuestionCardRepository(d).insert(QuestionCard(
        id: 'q1',
        status: QuestionStatus.wrong,
        origin: QuestionOrigin.independent,
        sourceName: 'Föy',
        subject: 'TYT Matematik',
        difficulty: 5,
        createdAt: _t,
      ));
      await d.into(d.studyNotes).insert(StudyNotesCompanion.insert(id: 'n1', subject: 'TYT Fizik', body: 'eski not', createdAt: _t, updatedAt: _t));
      await d.customStatement('PRAGMA foreign_keys = OFF');
      for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'").get()) {
        await d.customStatement('DROP TRIGGER IF EXISTS "${r.read<String>('name')}"');
      }
      const v11 = {
        'books', 'content_nodes', 'curriculum_nodes', 'study_plans', 'plan_tasks', 'study_sessions', 'session_items',
        'question_cards', 'review_states', 'mock_exams', 'mock_exam_sections', 'test_results', 'study_notes', 'note_photos',
        'ocr_results', 'app_meta',
      };
      for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'").get()) {
        final ad = r.read<String>('name');
        if (!v11.contains(ad)) await d.customStatement('DROP TABLE IF EXISTS "$ad"');
      }
      for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'question_cards' AND sql LIKE '%pdf_%'").get()) {
        await d.customStatement('DROP INDEX IF EXISTS "${r.read<String>('name')}"');
      }
      for (final c in ['pdf_document_id', 'pdf_page', 'pdf_box_left', 'pdf_box_top', 'pdf_box_right', 'pdf_box_bottom']) {
        await d.customStatement('ALTER TABLE question_cards DROP COLUMN $c');
      }
      await d.customStatement('PRAGMA user_version = 11');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      expect(await _names(d, 'table'), containsAll([...kocSyncTables, ...kocLocalTables, 'anlik_notes', 'degisiklikler', 'takvim_kalemleri', 'okulda_islenen']));
      final kart = (await DriftQuestionCardRepository(d).findById('q1'))!;
      expect((kart.subject, kart.pdfDocumentId), ('TYT Matematik', null));
      expect((await d.select(d.studyNotes).getSingle()).body, 'eski not');
      // Defter tetikleyicileri kuruldu: eski tabloya yazı deftere düşer.
      await d.into(d.studyNotes).insert(StudyNotesCompanion.insert(id: 'n2', subject: 'TYT Fizik', body: 'yeni', createdAt: _t, updatedAt: _t));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'study_notes'").get(), isNotEmpty);
    });

    test('v32 -> v35 (10.4.0): ödevler, takvim ve koçun takipleri aynen kalır; yeni alanlar varsayılanla gelir', () async {
      final dir = await Directory.systemTemp.createTemp('koc_goc33');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.into(d.yapilacaklar).insert(YapilacaklarCompanion.insert(id: 'y1', baslik: 'Kimya ödevi', tur: const Value('odev'), sonTarih: Value(_t), createdAt: _t, updatedAt: _t));
      await d.into(d.kocTakipler).insert(KocTakiplerCompanion.insert(id: 't1', soru: 'Deneme?', sorulacak: 100, createdAt: 1));
      await d.into(d.takvimKalemleri).insert(TakvimKalemleriCompanion.insert(id: 'k1', tur: 'etut', baslik: 'Etüt', gunler: 31, baslangicDk: 1140, bitisDk: 1200, createdAt: _t, updatedAt: _t));
      await _v33Dusur(d);
      await d.customStatement('PRAGMA user_version = 32');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      final y = await d.select(d.yapilacaklar).getSingle();
      expect((y.baslik, y.sonTarih, y.baslangic, y.herGun, y.bitenGunler, y.hatirlatma), ('Kimya ödevi', _t, null, false, '[]', 'otomatik'));
      final t = await d.select(d.kocTakipler).getSingle();
      expect((t.soru, t.durum, t.olay, t.anahtar), ('Deneme?', 'acik', 'koc', null));
      expect((await d.select(d.takvimKalemleri).getSingle()).baslik, 'Etüt');
      expect(await _names(d, 'index'), containsAll(['ix_oturum_plani_gun', 'ix_koc_gunluk_gun']));
      // Yeni sütun deftere girer: geri alınabilir.
      await (d.update(d.yapilacaklar)..where((x) => x.id.equals('y1'))).write(YapilacaklarCompanion(baslangic: Value(_t)));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'yapilacaklar'").get(), isNotEmpty);
    });

    test('v33 -> v35 (10.5.0): alarmlar açık/kapalı hâliyle kalır, türü "diğer" gelir; uzun vadeli görevler kurulur', () async {
      final dir = await Directory.systemTemp.createTemp('koc_goc34');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.into(d.alarmlar).insert(AlarmlarCompanion.insert(id: 'a1', gunler: const Value(31), dk: const Value(400), metin: const Value('Kalk'), ses: const Value('kocum_zil'), durum: const Value('acik'), createdAt: _t, updatedAt: _t));
      await d.into(d.alarmlar).insert(AlarmlarCompanion.insert(id: 'a2', anahtar: const Value('etut:e'), createdAt: _t, updatedAt: _t));
      for (final n in ledgerTriggerNames('alarmlar')) {
        await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
      }
      await d.customStatement('ALTER TABLE alarmlar DROP COLUMN tur');
      await d.customStatement('DROP TABLE uzun_gorevler');
      await d.customStatement('PRAGMA user_version = 33');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      final l = await (d.select(d.alarmlar)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
      expect([for (final a in l) (a.id, a.gunler, a.dk, a.metin, a.ses, a.durum, a.tur)], [('a1', 31, 400, 'Kalk', 'kocum_zil', 'acik', 'diger'), ('a2', 0, 0, '', null, 'bekliyor', 'diger')]);
      await d.into(d.uzunGorevler).insert(UzunGorevlerCompanion.insert(id: 'u1', baslik: 'x', createdAt: _t, updatedAt: _t));
      await (d.update(d.alarmlar)..where((x) => x.id.equals('a1'))).write(const AlarmlarCompanion(tur: Value('uyanma')));
      expect({for (final r in await d.customSelect('SELECT DISTINCT tablo FROM degisiklikler').get()) r.read<String>('tablo')}, containsAll(['uzun_gorevler', 'alarmlar']));
    });

    test('v34 -> v35 (10.6.0): uyku, okul kaydı ve dosyalar aynen kalır; görev ve tablo kurulur', () async {
      final dir = await Directory.systemTemp.createTemp('koc_goc35');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/k.sqlite');
      var d = AppDatabase(NativeDatabase(file));
      await d.into(d.saglikGunluk).insert(SaglikGunlukCompanion.insert(id: 'g', gun: '2026-11-20', kaynak: 'manuel', uykuToplamDk: const Value(400), createdAt: _t, updatedAt: _t));
      await d.into(d.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'o', tarih: _t, ders: 'Fizik', konu: 'Optik', createdAt: _t, updatedAt: _t));
      await d.into(d.kocDosyalar).insert(KocDosyalarCompanion.insert(yol: 'koc/a.pdf', ad: 'a.pdf', tur: 'pdf', boyut: 5, createdAt: 1));
      await d.into(d.kocTakipler).insert(KocTakiplerCompanion.insert(id: 't', soru: 'x?', sorulacak: 100, durum: const Value('gecti'), olay: const Value('merak'), anahtar: const Value('merak:sinav'), createdAt: 1));
      for (final t in ['okulda_islenen', 'saglik_gunluk', 'koc_dosyalar']) {
        for (final n in ledgerTriggerNames(t)) {
          await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
        }
      }
      for (final (t, c) in [('saglik_gunluk', 'uyku_verim'), ('okulda_islenen', 'yer'), ('koc_dosyalar', 'rafta')]) {
        await d.customStatement('ALTER TABLE $t DROP COLUMN $c');
      }
      for (final t in ['koc_gorevler', 'koc_tablolar', 'koc_tablo_satirlari', 'koc_anlasmalar']) {
        await d.customStatement('DROP TABLE $t');
      }
      await d.customStatement('PRAGMA user_version = 34');
      await d.close();

      d = AppDatabase(NativeDatabase(file));
      addTearDown(d.close);
      expect((await d.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), AppDatabase.kSchemaVersion);
      final g = await d.select(d.saglikGunluk).getSingle();
      expect((g.uykuToplamDk, g.uykuVerim), (400, null));
      final o = await d.select(d.okuldaIslenen).getSingle();
      expect((o.konu, o.yer), ('Optik', 'okul'));
      final f = await d.select(d.kocDosyalar).getSingle();
      expect((f.ad, f.rafta), ('a.pdf', false));
      expect((await d.select(d.kocTakipler).getSingle()).durum, 'gecti');
      expect(await _names(d, 'index'), contains('ix_koc_tablo_satiri'));
      await d.into(d.kocTablolar).insert(KocTablolarCompanion.insert(id: 'k', ad: 'Su', sutunlar: '[]', createdAt: _t, updatedAt: _t));
      await d.into(d.kocGorevler).insert(KocGorevlerCompanion.insert(id: 'r', baslik: 'x', createdAt: _t, updatedAt: _t));
      await d.into(d.kocTabloSatirlari).insert(KocTabloSatirlariCompanion.insert(id: 's', tabloId: 'k', gun: '2026-11-30', createdAt: _t, updatedAt: _t));
      await d.into(d.kocAnlasmalar).insert(KocAnlasmalarCompanion.insert(id: 'a', metin: 'x', createdAt: _t, updatedAt: _t));
      expect({for (final r in await d.customSelect('SELECT DISTINCT tablo FROM degisiklikler').get()) r.read<String>('tablo')}, containsAll(['koc_tablolar', 'koc_gorevler', 'koc_tablo_satirlari', 'koc_anlasmalar']));
    });

    for (final eski in [35, 36]) {
      test('v$eski -> v37: okul kaydı aynen kalır, saati boş gelir ve deftere girer', () async {
        final dir = await Directory.systemTemp.createTemp('koc_goc37');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/k.sqlite');
        var d = AppDatabase(NativeDatabase(file));
        await d.into(d.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(id: 'o', tarih: _t, ders: 'Fizik', konu: 'Optik', yer: const Value('dyk'), createdAt: _t, updatedAt: _t));
        await d.into(d.kocCizelge).insert(KocCizelgeCompanion.insert(id: 'c', baslangic: 100, tur: 'calisma', createdAt: 1));
        for (final n in ledgerTriggerNames('okulda_islenen')) {
          await d.customStatement('DROP TRIGGER IF EXISTS "$n"');
        }
        for (final c in ['bas_dk', 'bit_dk']) {
          await d.customStatement('ALTER TABLE okulda_islenen DROP COLUMN $c');
        }
        if (eski == 35) {
          for (final t in ['kitap_parcalari', 'kitap_notlari']) {
            await d.customStatement('DROP TABLE $t');
          }
        }
        await d.customStatement('PRAGMA user_version = $eski');
        await d.close();

        d = AppDatabase(NativeDatabase(file));
        addTearDown(d.close);
        final o = await d.select(d.okuldaIslenen).getSingle();
        expect((o.konu, o.yer, o.basDk, o.bitDk), ('Optik', 'dyk', null, null));
        expect((await d.select(d.kocCizelge).getSingle()).tur, 'calisma');
        expect(await _names(d, 'table'), containsAll(['kitap_parcalari', 'kitap_notlari']));
        await d.customStatement('DELETE FROM degisiklikler');
        await (d.update(d.okuldaIslenen)..where((x) => x.id.equals('o'))).write(const OkuldaIslenenCompanion(basDk: Value(540)));
        expect((await d.customSelect("SELECT yeni FROM degisiklikler WHERE tablo = 'okulda_islenen'").getSingle()).read<String>('yeni'), contains('540'));
      });
    }

    test('v14 -> v37', () => migrate(14));
    test('v22 -> v37', () => migrate(22));
    test('v23 -> v37', () => migrate(23));
    test('v24 -> v37', () => migrate(24));
    test('v26 -> v37', () => migrate(26));
    test('v27 -> v37', () => migrate(27));
    test('v28 -> v37', () => migrate(28));
    test('v29 -> v37', () => migrate(29));
  });

  test('tetikleyici: senkron koç tablolarında var, yerel tablolarda yok', () async {
    final d = await _open();
    final triggers = await _names(d, 'trigger');
    for (final t in kocSyncTables) {
      expect(triggers, containsAll(ledgerTriggerNames(t)), reason: t);
    }
    for (final t in kocLocalTables) {
      expect(triggers.where((n) => n.contains(t)), isEmpty, reason: t);
    }
    expect(ledgerExcludedTables, containsAll(kocLocalTables));
    expect(ledgerExcludedTables.intersection(kocSyncTables), isEmpty);

    await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: 's1', rol: 'ogrenci', metin: 'a', createdAt: _t));
    await d.into(d.kocHakkimda).insert(KocHakkimdaCompanion.insert(id: 'h1', metin: 'b', createdAt: _t, updatedAt: _t));
    await d.into(d.kocKanallar).insert(KocKanallarCompanion.insert(id: 'k1', baslik: 'Matematik', createdAt: _t, updatedAt: _t));
    await d.into(d.kocProjeler).insert(KocProjelerCompanion.insert(id: 'p1', ad: 'Fizik', createdAt: _t, updatedAt: _t));
    await d.into(d.kocGizli).insert(KocGizliCompanion.insert(id: 'anlik_notes:x', tablo: 'anlik_notes', satirId: 'x', createdAt: _t));
    await d.into(d.kocBilgiler).insert(KocBilgilerCompanion.insert(id: 'bg1', tur: 'okul', konu: 'Okul', alan: 'etüt', deger: 'var', kaynak: 'ogrenci_dedi', createdAt: _t, updatedAt: _t));
    await d.into(d.kocGunluk).insert(KocGunlukCompanion.insert(id: 'g1', gun: '2026-11-29', tur: const Value('not'), metin: 'x', kaynak: const Value('cikarim'), createdAt: _t, updatedAt: _t));
    await d.into(d.oturumPlanlari).insert(OturumPlanlariCompanion.insert(id: 'op1', gun: '2026-11-29', baslangicDk: 1, bitisDk: 2, createdAt: _t, updatedAt: _t));
    await d.into(d.soruOzetleri).insert(SoruOzetleriCompanion.insert(id: 'so1', ozet: 'x', createdAt: _t, updatedAt: _t));
    await d.into(d.alarmlar).insert(AlarmlarCompanion.insert(id: 'al1', createdAt: _t, updatedAt: _t));
    await d.into(d.uzunGorevler).insert(UzunGorevlerCompanion.insert(id: 'ug1', baslik: 'x', createdAt: _t, updatedAt: _t));
    await d.into(d.kocGorevler).insert(KocGorevlerCompanion.insert(id: 'kg1', baslik: 'x', createdAt: _t, updatedAt: _t));
    await d.into(d.kocTablolar).insert(KocTablolarCompanion.insert(id: 'kt1', ad: 'x', sutunlar: '[]', createdAt: _t, updatedAt: _t));
    await d.into(d.kocTabloSatirlari).insert(KocTabloSatirlariCompanion.insert(id: 'ks1', tabloId: 'kt1', gun: '2026-11-29', createdAt: _t, updatedAt: _t));
    await d.into(d.kocAnlasmalar).insert(KocAnlasmalarCompanion.insert(id: 'ka1', metin: 'x', createdAt: _t, updatedAt: _t));
    await d.into(d.kocKullanim).insert(KocKullanimCompanion.insert(id: '2026-11-29'));
    await d.into(d.kocOkumaGunlugu).insert(KocOkumaGunluguCompanion.insert(id: 'o1', zaman: 1, kanal: 'cli', komut: 'ozet'));
    await d.into(d.kocBildirimler).insert(KocBildirimlerCompanion.insert(id: 'b1', bildirimNo: 5200, sablon: 'x', metin: 'y', zaman: 1));
    final tablolar = {for (final r in await d.customSelect('SELECT DISTINCT tablo FROM degisiklikler').get()) r.read<String>('tablo')};
    expect(tablolar, containsAll(kocSyncTables));
    expect(tablolar.intersection(kocLocalTables), isEmpty);
  });
}
