// Önce soru, kanıt, ısrar, DYK sonrası soru ve sıkı odak (v10.16). Veriler uydurmadır.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/data/koc_soru_servisi.dart';
import 'package:kocum/features/koc/domain/koc_kilit.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_kurallari.dart';
import 'package:kocum/features/koc/domain/koc_sorular.dart';
import 'package:kocum/features/nobet/domain/nobet.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';

import '../../tool/nobet_patch.dart';

KocSoru _s(SoruOlayi o) => KocSoru(olay: o, anahtar: 'x', metin: 'Bugün ne işlediniz?');

void main() {
  test('soru kilidi: soru bekletir; cevabı anlatan ve zor durumdaki geçer', () {
    final okul = _s(SoruOlayi.okul);
    expect(kilidiGecer(okul, 'türevi anlatır mısın?'), isFalse);
    expect(kilidiGecer(okul, 'matematikte türevi anlat'), isFalse);
    expect(kilidiGecer(okul, 'okulda türev işledik'), isTrue);
    expect(kilidiGecer(okul, 'çok kötüyüm, dayanamıyorum'), isTrue);
    expect(kilidiGecer(okul, 'peki', oncekiler: ['moralim çok bozuk']), isTrue);
    expect(kilidiGecer(_s(SoruOlayi.yanlis), 'bu soru', ekler: ['a.webp']), isTrue);
    expect(kilidiGecer(_s(SoruOlayi.kanit), 'bu soru', ekler: ['a.webp']), isFalse);
    expect(kilidiGecer(_s(SoruOlayi.merak), 'selam'), isTrue);
    expect(kilitMetni(okul), contains('Bugün ne işlediniz?'));
  });

  test('ısrar mesajı soru sayılmaz ve günlük tavana takılmaz', () {
    final an = DateTime(2026, 11, 30, 18);
    final dolu = [for (var i = 1; i < 9; i++) KocBildirimKaydi(zaman: an.subtract(Duration(hours: i)), sablon: 'takip', neden: '$i')];
    final k = kocMesajKarari(KocMesajGirdisi(simdi: an, gecmis: dolu), KocOlay(an, MesajSablonu.israr, 'Cevabını bekliyorum.', 'israr:1:10'));
    expect(k.varMi, isTrue);
    expect(KocBildirimKaydi(zaman: an, sablon: 'israr').soruMu, isFalse);
  });

  test('oturumdan sonra önce kanıt sorulur, araya giren soruyla kapanmaz', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var simdi = DateTime(2026, 11, 29, 15);
    final s = KocSoruServisi(db,
        sohbet: KocSohbetDeposu(db, clock: () => simdi), ayarOku: () async => const KocMesajAyarlari(), clock: () => simdi, kanitIste: () async => true);
    await db.into(db.studySessions).insert(StudySessionsCompanion.insert(id: 'o', status: 'completed', startedAt: DateTime(2026, 11, 29, 14), endedAt: Value(DateTime(2026, 11, 29, 14, 50))));
    final kanit = (await s.guncelle())!;
    expect((kanit.olay, kanit.anahtar), (SoruOlayi.kanit, 'kanit:oturum:o'));
    await s.sor(const KocSoru(olay: SoruOlayi.koc, anahtar: 'koc:y:0', metin: 'Nasılsın?'));
    await s.cevaplandi(kilit: true);
    expect((await s.kilitleyen())!.id, kanit.id);
    await s.cevapla(kanit.id, sonuc: 'foto:notes/2026/11/a.webp');
    expect(await s.kilitleyen(), isNull);
    expect(await s.kanitYollari(), ['notes/2026/11/a.webp']);
    simdi = simdi.add(const Duration(hours: 1));
    expect((await s.guncelle())?.olay, SoruOlayi.oturum);
  });

  test('odak saati: sürerken belli olur; kapatılan uygulamaya ara verdirilmez', () {
    const ders = TakvimKalemi(id: 'd', tur: TakvimTuru.ders, baslik: 'Fizik', gunler: herGun, baslangicDk: 540, bitisDk: 600);
    const ayar = NobetAyari(engelli: {'x.y': 'Oyun'});
    bool suruyor(int saat, int dk) => odakSuruyor(ayar: ayar, mesaj: const KocMesajAyarlari(), takvim: const [ders], simdi: DateTime(2026, 11, 30, saat, dk));
    expect(suruyor(9, 30), isTrue);
    expect(suruyor(13, 0), isFalse);
    final k = nobetKotlin('a.b');
    expect(k, contains('if (engel == null) l.addView(dugme("10 dakika ara")'));
    expect(k, contains('if (p.optBoolean("engel") && engelli.isNotEmpty() && cikar(p))'));
    final cikar = k.substring(k.indexOf('private fun cikar('), k.indexOf('private fun kaciyor('));
    expect(cikar.contains('dugmeler(b)'), isFalse);
  });
}
