import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/database/koc_tables.dart';
import 'package:kocum/core/ledger/ledger_triggers.dart';

final _t = DateTime(2026, 11, 29, 10);

Future<AppDatabase> _open() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  return db;
}

Future<Set<String>> _names(AppDatabase d, String type) async =>
    {for (final r in await d.customSelect("SELECT name FROM sqlite_master WHERE type = '$type'").get()) r.read<String>('name')};

void main() {
  test('şema sürümü 27 ve tek sabit', () async {
    expect(AppDatabase.kSchemaVersion, 27);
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
      for (final t in ['koc_kanallar', 'takvim_kalemleri', 'yapilacaklar', 'ekran_suresi', 'koc_cizelge', 'okulda_islenen', 'koc_takipler']) {
        await d.customStatement('DROP TABLE IF EXISTS $t');
      }
      if (from >= 24) {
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
      await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: 's1', rol: 'ahmet', metin: 'selam', createdAt: _t));
      expect(await d.customSelect("SELECT 1 FROM degisiklikler WHERE tablo = 'koc_sohbet'").get(), hasLength(1));
      final satir = await d.select(d.kocSohbet).getSingle();
      expect(satir.kanal, 'ana');
      expect(satir.ekler, '[]');
      expect(await _names(d, 'table'), containsAll(['takvim_kalemleri', 'yapilacaklar', 'ekran_suresi', 'koc_kanallar', 'koc_cizelge', 'okulda_islenen', 'koc_takipler']));
      expect(await _names(d, 'index'), containsAll(['ix_koc_cizelge_bas', 'ix_okulda_islenen_tarih', 'ix_koc_takip_durum']));
    }

    test('v14 -> v27', () => migrate(14));
    test('v22 -> v27', () => migrate(22));
    test('v23 -> v27', () => migrate(23));
    test('v24 -> v27', () => migrate(24));
    test('v26 -> v27', () => migrate(26));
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

    await d.into(d.kocSohbet).insert(KocSohbetCompanion.insert(id: 's1', rol: 'ahmet', metin: 'a', createdAt: _t));
    await d.into(d.kocHakkimda).insert(KocHakkimdaCompanion.insert(id: 'h1', metin: 'b', createdAt: _t, updatedAt: _t));
    await d.into(d.kocKanallar).insert(KocKanallarCompanion.insert(id: 'k1', baslik: 'Matematik', createdAt: _t, updatedAt: _t));
    await d.into(d.kocGizli).insert(KocGizliCompanion.insert(id: 'anlik_notes:x', tablo: 'anlik_notes', satirId: 'x', createdAt: _t));
    await d.into(d.kocKullanim).insert(KocKullanimCompanion.insert(id: '2026-11-29'));
    await d.into(d.kocOkumaGunlugu).insert(KocOkumaGunluguCompanion.insert(id: 'o1', zaman: 1, kanal: 'cli', komut: 'ozet'));
    await d.into(d.kocBildirimler).insert(KocBildirimlerCompanion.insert(id: 'b1', bildirimNo: 5200, sablon: 'x', metin: 'y', zaman: 1));
    final tablolar = {for (final r in await d.customSelect('SELECT DISTINCT tablo FROM degisiklikler').get()) r.read<String>('tablo')};
    expect(tablolar, containsAll(kocSyncTables));
    expect(tablolar.intersection(kocLocalTables), isEmpty);
  });
}
