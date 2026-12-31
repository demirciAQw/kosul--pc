import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/koc/domain/gunluk_plan.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';
import 'package:kocum/features/koc/domain/koc_yerel_cevap.dart';
import 'package:kocum/features/koc/domain/konu_durumu.dart';
import 'package:kocum/features/koc/domain/konu_sirasi.dart';
import 'package:kocum/features/koc/domain/meb_sirasi.dart';
import 'package:kocum/features/koc/domain/verim.dart';

const _sira = [
  DersSirasi('Fizik', [SiraliKonu('Serbest Düşme'), SiraliKonu('İki Boyutta Sabit İvmeli Hareket'), SiraliKonu('Enerji')]),
];

List<VerimKaydi> _kitap(String kitap, {required int yanlis, int oturum = 2, int saat = 18}) => [
      for (var i = 0; i < oturum; i++)
        VerimKaydi(oturum: '$kitap$saat$i', bas: DateTime(2026, 12, 1 + i, saat), ders: 'Fizik', kitap: kitap, dakika: 40, dogru: 20 - yanlis, yanlis: yanlis, bos: 0),
    ];

void main() {
  final an = DateTime(2026, 12, 31, 17, 30);

  test('sıradaki konu kitap sırasından; eşleşme yoksa tahmin yok', () {
    expect(siradakiKonu('AYT Fizik', ['serbest düşme'], _sira), 'İki Boyutta Sabit İvmeli Hareket');
    expect(siradakiKonu('Fizik', ['Enerji'], _sira), isNull);
    expect(siradakiKonu('Fizik', ['Optik aletler'], _sira), isNull);
    expect(siradakiKonu('Tarih', ['serbest düşme'], _sira), isNull);
  });

  test('gömülü konu sırası MEB şablonlarıyla aynı', () {
    const dersler = ['Matematik', 'Fizik', 'Kimya', 'Biyoloji', 'Edebiyat'];
    expect(mebDersSiralari.length, dersler.length);
    for (final (i, d) in dersler.indexed) {
      final s = sablondanSira(jsonDecode(File('assets/templates/MEB_11_$d.json').readAsStringSync()) as Map<String, dynamic>);
      List<String> duz(DersSirasi x) => [x.ders, for (final k in x.konular) '${k.ad}|${k.altlar.join(';')}'];
      expect(duz(mebDersSiralari[i]), duz(s), reason: d);
    }
  });

  test('plan: veri yoksa boş; bugün işlenen konu girer', () {
    expect(gunlukPlanMetni(const [], an), isNull);
    final d = konuDurumlari([KonuOlayi(ders: 'Fizik', konu: 'Serbest düşme', tur: KonuOlayTuru.islendi, zaman: an)], const [], an);
    expect(gunlukPlanMetni(d, an), contains('Serbest düşme (bugün işlendi)'));
  });

  test('form sonrası sonuç sıradaki konuyu söyler', () {
    expect(islenenSonrasiMetni([(ders: 'Fizik', konu: 'Serbest düşme')], const [], _sira), contains('sırada muhtemelen İki Boyutta'));
    expect(islenenSonrasiMetni([(ders: 'Tarih', konu: 'Osmanlı')], const [], _sira), isNull);
  });

  test('kitap kıyası: fark belirginse zor olanı söyler, az veride susar', () {
    expect(kitapKiyaslari([..._kitap('A', yanlis: 8), ..._kitap('B', yanlis: 2)]).single, contains('A sana daha zor geliyor'));
    expect(kitapKiyaslari([..._kitap('A', yanlis: 8, oturum: 1), ..._kitap('B', yanlis: 2)]), isEmpty);
  });

  test('saat yorumu: her dilimde beş oturum ister', () {
    expect(saatYorumu(_kitap('A', yanlis: 2)), contains('veri yetersiz'));
    final l = [..._kitap('A', yanlis: 2, oturum: 5, saat: 9), ..._kitap('A', yanlis: 8, oturum: 5, saat: 22)];
    expect(saatYorumu(l), contains('En verimli saatin Sabah'));
  });

  test('plan bildirimi soru sayılmaz, sessiz saatte gitmez, ayar saklanır', () {
    final kayit = KocBildirimKaydi(zaman: an, sablon: MesajSablonu.plan.anahtar);
    expect(kayit.soruMu, isFalse);
    expect(kayit.cevapsiz, isFalse);
    final olay = KocOlay(an, MesajSablonu.plan, 'x', 'plan:2026-12-31');
    expect(kocMesajKarari(KocMesajGirdisi(simdi: an), olay).varMi, isTrue);
    expect(kocMesajKarari(KocMesajGirdisi(simdi: DateTime(2026, 12, 31, 23, 45)), olay).varMi, isFalse);
    expect(KocMesajAyarlari.ayristir(const KocMesajAyarlari(planDk: null).toJson()).planDk, isNull);
    expect(KocMesajAyarlari.ayristir('{}').planDk, varsayilanPlanDk);
  });

  test('"bugün ne çalışayım" telefonda cevaplanır, uzun istek koça gider', () {
    expect(yerelIstek('Bugün ne çalışayım?', an), isA<YerelPlan>());
    expect(yerelIstek('bugün ne çalışayım, yarın sınavım var', an), isNull);
  });
}
