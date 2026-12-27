import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../uzun/data/uzun_gorev_deposu.dart';
import '../../uzun/domain/uzun_gorev.dart';
import '../../yapilacaklar/data/yapilacak_deposu.dart';
import '../domain/gun_raporu.dart';
import '../domain/koc_bilgi.dart' show BilgiTuru;
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart' show sessizMi;
import '../domain/koc_sorular.dart';
import 'koc_gunluk_deposu.dart';
import 'koc_mesaj_girdi_okuyucu.dart' show okulYazilanlar, oturumAraliklari;
import 'koc_sohbet_deposu.dart';

/// Koçun koyduğu takibin anahtarı; ertelenince değişir ki yeniden sorulabilsin.
String takipAnahtari(String id, int sayac) => 'koc:$id:$sayac';

DateTime _t(Object? sn) => DateTime.fromMillisecondsSinceEpoch(((sn as num?) ?? 0).toInt() * 1000);
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Koçun soruları (`koc_takipler`): hangisi sorulacak, sohbete düşmesi, cevaplanması. Hiçbir adımda
/// Claude'a istek gitmez; istek yalnız öğrenci cevap yazınca gider.
class KocSoruServisi {
  KocSoruServisi(this._db, {required KocSohbetDeposu sohbet, required Future<KocMesajAyarlari> Function() ayarOku, DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _sohbet = sohbet,
        _ayarOku = ayarOku,
        _clock = clock ?? DateTime.now,
        _ids = ids,
        _takvim = TakvimDeposu(_db),
        _planlar = OturumPlaniDeposu(_db),
        _gunluk = KocGunlukDeposu(_db);

  final AppDatabase _db;
  final KocSohbetDeposu _sohbet;
  final Future<KocMesajAyarlari> Function() _ayarOku;
  final DateTime Function() _clock;
  final IdGenerator _ids;
  final TakvimDeposu _takvim;
  final OturumPlaniDeposu _planlar;
  final KocGunlukDeposu _gunluk;

  /// Kartta en çok bu kadar bekler; sonra konu kapanır.
  static const kartOmru = Duration(hours: 20);

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  static KocSoru _soru(KocTakipRow r) =>
      KocSoru(id: r.id, olay: SoruOlayi.coz(r.olay), anahtar: r.anahtar ?? takipAnahtari(r.id, r.sayac), metin: r.soru, zaman: _t(r.sorulacak));

  /// Cevap bekleyen son soru (Bugün'deki kart); yoksa null.
  Stream<KocSoru?> izle() => (_db.select(_db.kocTakipler)
        ..where((t) => t.durum.equals('soruldu'))
        ..orderBy([(t) => OrderingTerm.desc(t.sorulacak), (t) => OrderingTerm.desc(t.id)])
        ..limit(1))
      .watch()
      .map((l) => l.isEmpty || _clock().difference(_t(l.first.sorulacak)) > kartOmru ? null : _soru(l.first));

  /// Uygulama açılınca ve veri değişince: sorulacak bir şey varsa tek soru sohbete düşer.
  Future<KocSoru?> guncelle() async {
    final simdi = _clock();
    final ayar = await _ayarOku();
    if (!ayar.acik || ayar.susuyor(simdi)) return null;
    final takvim = await _takvim.hepsi();
    final gecmis = await _gecmis(simdi);
    final olaylar = await _olaylar(simdi, takvim);
    final sessiz = kocSessizMi(takvim, simdi) || sessizMi(simdi.hour * 60 + simdi.minute, ayar.sessizBasla, ayar.sessizBit);
    // Merak hesabı pahalıdır (konular, kitaplar): yalnız sorulabilecekse yapılır.
    final merakOlur = !sessiz &&
        !gecmis.any((s) => s.bekliyor) &&
        !olaylar.any((o) => !gecmis.any((s) => s.anahtar == o.anahtar)) &&
        !gecmis.any((s) => simdi.difference(s.zaman) < merakArasi);
    final s = siradakiSoru(simdi: simdi, olaylar: olaylar, meraklar: merakOlur ? merakAdaylari(await _merakGirdisi(simdi, takvim)) : const [], gecmis: gecmis);
    return s == null ? null : sor(s);
  }

  // --- Günün raporu ---

  Future<RaporKaydi?> _sonRapor() async =>
      RaporKaydi.ayristir((await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(raporAnahtari))).getSingleOrNull())?.metaValue);
  Future<void> _raporYaz(RaporKaydi k) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: raporAnahtari, metaValue: k.toJson()));

  /// Bugün'deki kartın kaydı.
  Stream<RaporKaydi?> raporIzle() =>
      (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(raporAnahtari))).watchSingleOrNull().map((r) => RaporKaydi.ayristir(r?.metaValue));

  /// Gün ilk kez açıldıysa ya da okuldan sonra ilk kez açıldıysa rapor sohbete TEK KEZ düşer.
  Future<GunRaporu?> raporVer() async {
    final simdi = _clock();
    final ayar = await _ayarOku();
    if (!ayar.rapor || ayar.susuyor(simdi)) return null;
    final takvim = await _takvim.hepsi();
    final tur = sonrakiRapor(simdi: simdi, okulCikisi: okulCikisi(takvim, simdi), son: await _sonRapor());
    if (tur == null) return null;
    final gun = gunAnahtariYaz(simdi);
    final r = gunRaporu(
      tur: tur,
      simdi: simdi,
      takvim: takvim,
      planlar: await _planlar.hepsi(bas: gun),
      yapilacaklar: await YapilacakDeposu(_db, clock: _clock).hepsi(),
      uzun: await UzunGorevDeposu(_db).hepsi(),
    );
    // Hiçbir kayıt yokken boş rapor verilmez; gün içinde ilk kayıt girilince verilir.
    if (r.bos) return null;
    await _raporYaz(RaporKaydi(gun: gun, tur: tur));
    await _sohbet.ekle(rol: 'koc', metin: r.metin, kaynak: kocRaporKaynagi, zaman: simdi, id: 'r-$gun-${tur.anahtar}', yoksaEkle: true);
    return r;
  }

  Future<void> raporKapat() async {
    final k = await _sonRapor();
    if (k != null) await _raporYaz(RaporKaydi(gun: k.gun, tur: k.tur, kapali: true));
  }

  Future<List<SorulmusSoru>> _gecmis(DateTime simdi) async => [
        for (final r in await _q("SELECT id, anahtar, olay, sorulacak, durum, sayac FROM koc_takipler WHERE durum != 'acik' AND sorulacak >= ?", [Variable.withInt(_sn(simdi.subtract(const Duration(days: 30))))]))
          (
            anahtar: r.data['anahtar'] as String? ?? takipAnahtari(r.data['id'] as String, (r.data['sayac'] as num).toInt()),
            olay: SoruOlayi.coz(r.data['olay'] as String?),
            zaman: _t(r.data['sorulacak']),
            bekliyor: r.data['durum'] == 'soruldu' && simdi.difference(_t(r.data['sorulacak'])) <= kartOmru,
          ),
      ];

  Future<List<KocSoru>> _olaylar(DateTime simdi, List<TakvimKalemi> takvim) async {
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final oturumlar = [
      for (final r in await _q(
        'SELECT s.id, s.started_at, s.ended_at, (SELECT label FROM session_items i WHERE i.session_id = s.id ORDER BY sort_order LIMIT 1) AS ad, '
        '(SELECT SUM(wrong) FROM session_items i WHERE i.session_id = s.id) AS yanlis, (SELECT SUM(blank) FROM session_items i WHERE i.session_id = s.id) AS bos '
        'FROM study_sessions s WHERE s.ended_at IS NOT NULL AND s.ended_at >= ? ORDER BY s.ended_at DESC',
        [Variable.withInt(_sn(simdi.subtract(const Duration(hours: 12))))],
      ))
        BitenOturum(
          id: r.data['id'] as String,
          bas: _t(r.data['started_at']),
          bit: _t(r.data['ended_at']),
          baslik: _kisaAd(r.data['ad'] as String? ?? 'Oturum'),
          yanlis: (r.data['yanlis'] as num?)?.toInt(),
          bos: (r.data['bos'] as num?)?.toInt(),
        ),
    ];
    // Dünden başlar: gece yarısını geçen çalışma da sorulur.
    final dun = DateTime(gun.year, gun.month, gun.day - 1);
    final saatler = calismaSaatleri(takvim, await _planlar.hepsi(bas: gunAnahtariYaz(dun)), dun, gunSayisi: 2);
    final calisilan = await oturumAraliklari(_db, simdi);
    // Yalnız en sonuncusu: öncekilerin sonucunu koç sohbette sorar.
    final biten = saatler.reversed.where((c) => !c.bit.isAfter(simdi) && simdi.difference(c.bit) < const Duration(hours: 6)).firstOrNull;
    final cikis = okulCikisi(takvim, gun);
    final yazildi = await okulYazilanlar(_db, gun, takvim);
    final okul = cikis != null && !simdi.isBefore(cikis.add(okulDonusPayi)) && simdi.difference(cikis) < const Duration(hours: 8)
        ? okulSorusu(gunAnahtariYaz(gun), okulDersleri(takvim, gun), konuVar: yazildi.konu, odevVar: yazildi.odev)
        : null;
    return [
      // Yalnız sonuncusu: eski oturumlar için geriye dönük soru yağmaz.
      if (oturumlar.isNotEmpty && oturumlar.first.bit.difference(oturumlar.first.bas).inMinutes >= 5) oturumSorusu(oturumlar.first),
      // O saatte oturum varsa oturumun sorusu yeter.
      if (biten != null && biten.durum == PlanDurumu.planli && !calisilan.any((o) => o.$1.isBefore(biten.bit) && biten.bas.isBefore(o.$2))) calismaSorusu(biten),
      for (final r in await (_db.select(_db.kocTakipler)
            ..where((t) => t.durum.equals('acik') & t.sorulacak.isSmallerOrEqualValue(_sn(simdi)))
            ..orderBy([(t) => OrderingTerm.asc(t.sorulacak)]))
          .get())
        _soru(r),
      if (okul != null) okul,
    ];
  }

  static String _kisaAd(String label) {
    final p = label.split(' › ');
    final s = (p.length > 1 ? p.skip(1).join(' › ') : label).trim();
    return s.length > 60 ? '${s.substring(0, 59)}…' : s;
  }

  Future<MerakGirdisi> _merakGirdisi(DateTime simdi, List<TakvimKalemi> takvim) async {
    final deneme = await _q(
      'SELECT e.id, e.title FROM mock_exams e WHERE e.taken_on >= ? '
      'AND EXISTS (SELECT 1 FROM mock_exam_sections s WHERE s.exam_id = e.id AND s.wrong > 0) '
      'AND NOT EXISTS (SELECT 1 FROM question_cards q WHERE q.mock_exam_id = e.id AND q.question_image IS NOT NULL) '
      'ORDER BY e.taken_on DESC LIMIT 1',
      [Variable.withInt(_sn(simdi.subtract(const Duration(days: 4))))],
    );
    final bilgiler = await _q("SELECT DISTINCT tur FROM koc_bilgiler WHERE durum = 'gecerli' "
        "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || koc_bilgiler.mesaj_id)");
    return MerakGirdisi(
      simdi: simdi,
      takvim: takvim,
      konular: await _gunluk.konuDurumu(simdi),
      varOlanBilgi: {for (final r in bilgiler) BilgiTuru.coz(r.data['tur'] as String)},
      uzun: [for (final g in await UzunGorevDeposu(_db).hepsi()) if (uzunSorulur(g, simdi)) g].take(1).toList(),
      fotosuzDeneme: deneme.isEmpty ? null : (deneme.first.data['id'] as String, deneme.first.data['title'] as String),
    );
  }

  /// Soruyu sorar: kaydı `soruldu` olur, metni sohbete koçun mesajı olarak TEK KEZ düşer. Daha önce
  /// sorulmuş anahtar yeniden sorulmaz (null döner). Cevap bekleyen eski soru kapanır: ekranda tek
  /// soru vardır. Merak soruları [merakTekrarGunu] sonra yeniden sorulabilir.
  Future<KocSoru?> sor(KocSoru s) => _db.transaction(() async {
        final simdi = _clock();
        final var1 = await (_db.select(_db.kocTakipler)..where((t) => s.id.isNotEmpty ? t.id.equals(s.id) : t.anahtar.equals(s.anahtar))).get();
        final merak = s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme;
        if (var1.any((r) => r.durum != 'acik' && (!merak || simdi.difference(_t(r.sorulacak)).inDays < merakTekrarGunu))) return null;
        await (_db.update(_db.kocTakipler)..where((t) => t.durum.equals('soruldu')))
            .write(KocTakiplerCompanion(durum: const Value('gecti'), sonuc: const Value('cevapsız kaldı'), kapandiAt: Value(_sn(simdi))));
        final acik = var1.where((r) => r.durum == 'acik').firstOrNull;
        final id = acik?.id ?? _ids.next();
        if (acik != null) {
          await (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id))).write(KocTakiplerCompanion(durum: const Value('soruldu'), sorulacak: Value(_sn(simdi))));
        } else {
          await _db.into(_db.kocTakipler).insert(KocTakiplerCompanion.insert(
                id: id,
                soru: s.metin,
                sorulacak: _sn(simdi),
                durum: const Value('soruldu'),
                olay: Value(s.olay.anahtar),
                anahtar: Value(s.anahtar),
                createdAt: _sn(simdi),
              ));
        }
        await _sohbet.ekle(rol: 'koc', metin: s.metin, kaynak: 'bildirim', zaman: simdi, id: (acik?.sayac ?? 0) == 0 ? 't-$id' : 't-$id-${acik!.sayac}', yoksaEkle: true);
        return KocSoru(id: id, olay: s.olay, anahtar: s.anahtar, metin: s.metin, zaman: simdi);
      });

  /// Öğrenci sohbete yazdı: bekleyen soru cevaplanmış sayılır (cevabı koç okur ve değerlendirir).
  Future<void> cevaplandi() async {
    final simdi = _clock();
    await (_db.update(_db.kocTakipler)..where((t) => t.durum.equals('soruldu')))
        .write(KocTakiplerCompanion(durum: const Value('cevaplandi'), kapandiAt: Value(_sn(simdi))));
  }

  /// "Şimdi değil": bir daha sorulmaz, koç geçiştirildiğini görür.
  Future<void> gec(String id) => (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id)))
      .write(KocTakiplerCompanion(durum: const Value('gecti'), sonuc: const Value('şimdi değil dedi'), kapandiAt: Value(_sn(_clock()))));

  /// Son günlerde cevapsız kalan sorular (koç bağlamı).
  Future<List<KocSoru>> gecilenler({int gun = 2}) async => [
        for (final r in await (_db.select(_db.kocTakipler)
              ..where((t) => t.durum.equals('gecti') & t.sorulacak.isBiggerOrEqualValue(_sn(_clock().subtract(Duration(days: gun)))))
              ..orderBy([(t) => OrderingTerm.desc(t.sorulacak)])
              ..limit(4))
            .get())
          _soru(r),
      ];
}
