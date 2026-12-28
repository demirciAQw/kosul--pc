// On dört günlük benzetim: koç kaç soru soruyor, kaç bildirim kuruyor. Uygulama her gün 07:20, 17:10
// ve 21:00'de açılır. 10.6.0'da program girilmemişse üçüncü günden sonra soru da bildirim de kalmıyordu.
// Sonuç ayrıca `DUZEN:` satırlarında yazılır.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/data/koc_bildirim_deposu.dart';
import 'package:kocum/features/koc/data/koc_mesaj_girdi_okuyucu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/koc_bildirim_servisi.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';

import 'sahte_bildirim_eklentisi.dart';

enum Ogrenci { cevaplar, geciyor, bakmiyor }

Future<({List<List<String>> soru, List<int> bildirim})> benzet(String ad, {required bool program, required Ogrenci ogrenci}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  var simdi = DateTime(2026, 11, 30, 7, 20); // Pazartesi
  if (program) {
    final t = TakvimDeposu(db, clock: () => simdi);
    for (final (i, d) in ['Matematik', 'Fizik', 'Kimya', 'Edebiyat', 'Tarih', 'Biyoloji'].indexed) {
      await t.ekle(tur: TakvimTuru.ders, baslik: d, gunler: haftaIci, baslangicDk: 510 + i * 60, bitisDk: 560 + i * 60);
    }
  }
  final sohbet = KocSohbetDeposu(db, clock: () => simdi);
  const ayar = KocMesajAyarlari();
  final servis = KocSoruServisi(db, sohbet: sohbet, ayarOku: () async => ayar, clock: () => simdi);
  final eklenti = SahteBildirimEklentisi();
  final bildirimler = KocBildirimDeposu(db, clock: () => simdi);
  final kurucu = KocBildirimServisi(
      plugin: eklenti, bildirimler: bildirimler, girdiOkuyucu: KocMesajGirdiOkuyucu(db, bildirimler), sohbet: sohbet, ayarOku: () async => ayar, clock: () => simdi, sorular: servis);
  final gunler = <List<String>>[];
  final bildirim = List.filled(14, 0);
  for (var g = 0; g < 14; g++) {
    final sorular = <String>[];
    for (final (s, d) in const [(7, 20), (17, 10), (21, 0)]) {
      final once = simdi;
      simdi = DateTime(2026, 11, 30 + g, s, d);
      for (final z in eklenti.bekleyen.values.toList()) {
        final t = DateTime.fromMillisecondsSinceEpoch(z.zaman.millisecondsSinceEpoch);
        if (t.isBefore(simdi) && (t.isAfter(once) || g == 0)) {
          bildirim[t.difference(DateTime(2026, 11, 30)).inHours ~/ 24]++;
          eklenti.goster(z.id);
        }
      }
      if (ogrenci == Ogrenci.bakmiyor && g > 0) continue;
      // Formla cevaplanan sorunun ardından sıradaki hemen gelir.
      for (var n = 0; n < 6; n++) {
        final q = await servis.guncelle();
        if (q == null) break;
        sorular.add(q.anahtar.split(':').take(2).join(':'));
        if (ogrenci == Ogrenci.cevaplar) {
          if (q.olay.form) {
            await servis.cevapla(q.id);
          } else {
            await sohbet.ekle(rol: 'ogrenci', metin: 'cevap', zaman: simdi);
            await servis.cevaplandi();
          }
          await kocCevapIsle(bildirimler, simdi);
        }
        if (ogrenci == Ogrenci.geciyor) await servis.gec(q.id);
      }
      await kurucu.yenidenPlanla();
    }
    gunler.add(sorular);
  }
  // ignore: avoid_print
  print('DUZEN: $ad\n${[for (final (i, l) in gunler.indexed) 'DUZEN:   ${gunKisaAdlari[i % 7]} soru ${l.length} bildirim ${bildirim[i]}  ${l.join(', ')}'].join('\n')}');
  return (soru: gunler, bildirim: bildirim);
}

void main() {
  for (final program in [false, true]) {
    for (final o in Ogrenci.values) {
      test('benzetim: program ${program ? 'var' : 'yok'}, ${o.name}', () async {
        final r = await benzet('program ${program ? 'var' : 'yok'}, öğrenci ${o.name}', program: program, ogrenci: o);
        if (o == Ogrenci.bakmiyor) {
          // Uygulama hiç açılmazsa bir hafta bildirim gider, günde en az bir.
          for (var i = 1; i < 7; i++) {
            expect(r.bildirim[i], greaterThanOrEqualTo(1), reason: 'gün $i');
          }
          return;
        }
        for (final (i, l) in r.soru.indexed) {
          expect(l, isNotEmpty, reason: 'gün $i');
          expect(l.any((a) => a.startsWith('uyku')), isTrue, reason: 'gün $i: $l');
          if (i % 7 < 5) expect(l.any((a) => a.startsWith('okul')), isTrue, reason: 'gün $i: $l');
          expect(l.length, lessThanOrEqualTo(8), reason: 'soru yağmaz, gün $i: $l');
        }
      });
    }
  }
}
