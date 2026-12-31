import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/text/turkish_text.dart';
import '../../../core/utils/id_generator.dart';
import '../../ekran/data/ekran_suresi_deposu.dart';
import '../../saglik/domain/saglik.dart' show sureMetni;
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../uzun/data/uzun_gorev_deposu.dart';
import '../../uzun/domain/uzun_gorev.dart';
import '../../yapilacaklar/data/yapilacak_deposu.dart';
import '../domain/bugunku_sinav.dart';
import '../domain/gun_raporu.dart';
import '../domain/koc_bilgi.dart' show BilgiDurumu, BilgiTuru;
import '../domain/koc_gorev.dart';
import '../domain/koc_gunluk_sorular.dart';
import '../domain/koc_hedef.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart' show sessizMi;
import '../domain/koc_sorular.dart';
import 'koc_bilgi_deposu.dart';
import 'koc_gorev_deposu.dart';
import 'koc_gun_kayitlari.dart';
import 'koc_gunluk_deposu.dart';
import 'koc_mesaj_girdi_okuyucu.dart' show oturumAraliklari;
import 'koc_sohbet_deposu.dart';

/// Koçun koyduğu takibin anahtarı; ertelenince değişir ki yeniden sorulabilsin.
String takipAnahtari(String id, int sayac) => 'koc:$id:$sayac';

DateTime _t(Object? sn) => DateTime.fromMillisecondsSinceEpoch(((sn as num?) ?? 0).toInt() * 1000);
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Koçun soruları (`koc_takipler`): hangisi sorulacak, sohbete düşmesi, cevaplanması. Hiçbir adımda
/// Claude'a istek gitmez; istek yalnız öğrenci sohbete yazınca gider. Formla cevaplanan soru
/// ([SoruOlayi.form]) sohbete düşmez.
class KocSoruServisi {
  KocSoruServisi(this._db, {required KocSohbetDeposu sohbet, required Future<KocMesajAyarlari> Function() ayarOku, DateTime Function()? clock, IdGenerator ids = const UuidV7Generator(), Future<bool> Function()? kanitIste})
      : _sohbet = sohbet,
        _kanitIste = kanitIste,
        _ayarOku = ayarOku,
        _clock = clock ?? DateTime.now,
        _ids = ids,
        _takvim = TakvimDeposu(_db),
        _planlar = OturumPlaniDeposu(_db),
        _gorevler = KocGorevDeposu(_db, clock: clock),
        _gunluk = KocGunlukDeposu(_db);

  final AppDatabase _db;
  final KocSohbetDeposu _sohbet;
  final Future<KocMesajAyarlari> Function() _ayarOku;

  /// Ayarlarda kanıt isteniyor mu; verilmezse istenmez.
  final Future<bool> Function()? _kanitIste;
  final DateTime Function() _clock;
  final IdGenerator _ids;
  final TakvimDeposu _takvim;
  final OturumPlaniDeposu _planlar;
  final KocGunlukDeposu _gunluk;
  final KocGorevDeposu _gorevler;

  /// Kartta en çok bu kadar bekler; sonra konu kapanır.
  static const kartOmru = Duration(hours: 20);

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  static KocSoru _soru(KocTakipRow r) =>
      KocSoru(id: r.id, olay: SoruOlayi.coz(r.olay), anahtar: r.anahtar ?? takipAnahtari(r.id, r.sayac), metin: r.soru, zaman: _t(r.sorulacak));

  SimpleSelectStatement<$KocTakiplerTable, KocTakipRow> get _bekleyenler => _db.select(_db.kocTakipler)
    ..where((t) => t.durum.equals('soruldu'))
    ..orderBy([(t) => OrderingTerm.desc(t.sorulacak), (t) => OrderingTerm.desc(t.id)]);

  /// Taze sorular içinde önce kilitleyen, yoksa sonuncusu.
  KocSoru? _onde(List<KocTakipRow> l) {
    final taze = [for (final r in l) if (_clock().difference(_t(r.sorulacak)) <= kartOmru) _soru(r)];
    return taze.where((s) => s.olay.kilitler).firstOrNull ?? taze.firstOrNull;
  }

  /// Cevap bekleyen soru (Bugün'deki kart); yoksa null.
  Stream<KocSoru?> izle() => _bekleyenler.watch().map(_onde);

  /// Koçun başka mesajı yanıtlamasını bekleten soru; yoksa null.
  Future<KocSoru?> kilitleyen() async {
    final s = _onde(await _bekleyenler.get());
    return (s?.olay.kilitler ?? false) ? s : null;
  }

  /// Çalışma kanıtı olarak saklanan fotoğraflar (yedeğe girer).
  Future<List<String>> kanitYollari() async => [
        for (final r in await _q("SELECT sonuc FROM koc_takipler WHERE olay = 'kanit' AND sonuc LIKE 'foto:%'"))
          (r.data['sonuc'] as String).substring(5),
      ];

  static const _acilanAnahtari = 'koc.acilan_soru';

  /// Penceresi kendiliğinden açılacak çıkış sorusu: taze, cevap bekleyen ve daha önce açılmamış; ders, DYK
  /// ya da etüt sürerken null.
  Future<KocSoru?> acilacakSoru() async {
    final s = await izle().first;
    final simdi = _clock();
    if (s == null || !s.olay.cikis || simdi.difference(s.zaman!) > const Duration(hours: 6)) return null;
    final son = await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(_acilanAnahtari))).getSingleOrNull();
    if (son?.metaValue == s.id) return null;
    return mesgulBitisi(await _takvim.hepsi(), simdi, varsayilanOkul: false) == null ? s : null;
  }

  Future<void> acildiYaz(KocSoru s) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _acilanAnahtari, metaValue: s.id));

  /// Uygulama açılınca ve veri değişince: sorulacak bir şey varsa tek soru sorulur.
  Future<KocSoru?> guncelle() async {
    final simdi = _clock();
    final ayar = await _ayarOku();
    if (!ayar.acik || ayar.susuyor(simdi)) return null;
    final takvim = await _takvim.hepsi();
    final gorevler = await _gorevler.hepsi();
    final gunluk = await _gunlukSorular(simdi, takvim, gorevler);
    await _yazilaniKapat(simdi, gunluk);
    final gecmis = await _gecmis(simdi);
    final olaylar = [
      ...await _olaylar(simdi, takvim, gorevler),
      for (final s in gunluk)
        if (!s.zaman.isAfter(simdi))
          if (gunlukAnahtar(s.taban, gecmis, simdi) case final a?) s.kur(a),
    ];
    final sessiz = mesgulBitisi(takvim, simdi, varsayilanOkul: false) != null || sessizMi(simdi.hour * 60 + simdi.minute, ayar.sessizBasla, ayar.sessizBit);
    // Merak hesabı pahalıdır (konular, kitaplar): yalnız sorulabilecekse yapılır.
    final merakOlur = !sessiz &&
        gorevler.any((g) => g.id == gorevMerak && g.gunde(simdi)) &&
        !gecmis.any((s) => s.bekliyor && simdi.difference(s.zaman) < bekleyenTaze) &&
        !gecmis.any((s) => (s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme) && simdi.difference(s.zaman) < merakArasi);
    final s = siradakiSoru(simdi: simdi, olaylar: olaylar, meraklar: merakOlur ? merakAdaylari(await _merakGirdisi(simdi, takvim)) : const [], gecmis: gecmis);
    return s == null ? null : sor(s);
  }

  /// Bugünün görev soruları (yazılmış olanlar çıkmış).
  Future<List<GunlukSoru>> _gunlukSorular(DateTime simdi, List<TakvimKalemi> takvim, List<KocGorev> gorevler, {GunKayitlari? kayit}) async {
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    // Gece yarısından sonra yeni gün daha başlamadı.
    if (simdi.hour < gorevGunBasi) return const [];
    final olcum = [
      for (final o in await EkranSuresiDeposu(_db).son(baslangic: DateTime(gun.year, gun.month, gun.day - 7)))
        if (o.baglam == 'gun' && o.bas.isBefore(gun)) o,
    ];
    final dunVar = olcum.isNotEmpty && gunAnahtariYaz(olcum.first.bas) == gunAnahtariYaz(DateTime(gun.year, gun.month, gun.day - 1));
    final sonEkran = await _q("SELECT MAX(sorulacak) AS t FROM koc_takipler WHERE olay = 'ekran' AND anahtar NOT LIKE ?", [Variable.withString('ekran:${gunAnahtariYaz(gun)}%')]);
    return gunlukSorular(
      gorevler: gorevler,
      takvim: takvim,
      gun: gun,
      kayit: kayit ?? await gunKayitlari(_db, gun),
      ekran: [
        if (dunVar)
          for (final o in olcum) (gun: gunAnahtariYaz(o.bas), dk: o.toplamDk, uygulamalar: [for (final u in o.uygulamalar) (ad: u.ad, dk: u.dk)]),
      ],
      ekranUzunSuredirSorulmadi: sonEkran.first.data['t'] == null || simdi.difference(_t(sonEkran.first.data['t'])).inDays >= 3,
      tabloAdi: await tabloAdlari(_db),
      sinavlar: bugunkuSinavlar(await KocBilgiDeposu(_db).hepsi(), await YapilacakDeposu(_db, clock: _clock).hepsi(), gun),
    );
  }

  /// Bugünün okul ve DYK sorusu kapandı mı: yazıldı, cevaplandı ya da o görev bugün sorulmuyor.
  Future<bool> cikisKapandi(DateTime simdi) async {
    final sorular = [
      for (final s in await _gunlukSorular(simdi, await _takvim.hepsi(), await _gorevler.hepsi()))
        if (s.gorevId == gorevOkul || s.gorevId == gorevKurs) s.taban,
    ];
    if (sorular.isEmpty) return true;
    final cevapli = {for (final s in await _gecmis(simdi)) if (s.cevaplandi) s.anahtar};
    return sorular.every((t) => cevapli.contains(t) || cevapli.contains('$t:2'));
  }

  /// Öğrenci "okulum bitti", "etütten çıktım" dedi: takvimin saati beklenmeden o soru sorulur. Bugün zaten
  /// yazıldıysa ya da takvimde karşılığı yoksa null.
  Future<KocSoru?> ciktim(SoruOlayi olay) async {
    final simdi = _clock();
    final takvim = await _takvim.hepsi();
    if (olay == SoruOlayi.calisma) {
      final gun = DateTime(simdi.year, simdi.month, simdi.day);
      final saatler = calismaSaatleri(takvim, await _planlar.hepsi(bas: gunAnahtariYaz(gun)), gun);
      final c = saatler.where((c) => !c.bas.isAfter(simdi) && simdi.difference(c.bit) < const Duration(hours: 3)).lastOrNull;
      return c == null || c.durum != PlanDurumu.planli ? null : _yeniden(calismaSorusu(c, okulda: await _bugunIslenen(gun)));
    }
    final s = (await _gunlukSorular(simdi, takvim, await _gorevler.hepsi())).where((s) => s.gorevId == (olay == SoruOlayi.kurs ? gorevKurs : gorevOkul)).firstOrNull;
    return s == null ? null : _yeniden(s.kur(s.taban));
  }

  /// Soruyu sorar; daha önce sorulup cevapsız kaldıysa aynı soru yeniden karta gelir.
  Future<KocSoru?> _yeniden(KocSoru s) async {
    final yeni = await sor(s);
    if (yeni != null) return yeni;
    final r = await (_db.select(_db.kocTakipler)..where((t) => t.anahtar.equals(s.anahtar) & t.durum.isIn(['soruldu', 'gecti']))).get();
    if (r.isEmpty) return null;
    final simdi = _clock();
    await (_db.update(_db.kocTakipler)..where((t) => t.id.equals(r.first.id))).write(KocTakiplerCompanion(durum: const Value('soruldu'), sonuc: const Value(null), kapandiAt: const Value(null), sorulacak: Value(_sn(simdi))));
    return KocSoru(id: r.first.id, olay: s.olay, anahtar: s.anahtar, metin: r.first.soru, zaman: simdi);
  }

  /// Bugün okulda ya da DYK'da işlenen konular.
  Future<List<String>> _bugunIslenen(DateTime gun) => islenenKonular(_db, gun);

  /// Cevabı başka yoldan yazılmış (koç sohbetten kaydetti, öğrenci tabloya girdi) form kartı kapanır.
  Future<void> _yazilaniKapat(DateTime simdi, List<GunlukSoru> gunluk) async {
    final g = gunAnahtariYaz(simdi);
    final acik = {for (final s in gunluk) s.taban};
    for (final r in await (_db.select(_db.kocTakipler)..where((t) => t.durum.equals('soruldu'))).get()) {
      final a = r.anahtar ?? '';
      final olay = SoruOlayi.coz(r.olay);
      if (olay == SoruOlayi.calisma) {
        final p = a.split(':');
        final plan = p.length < 3
            ? null
            : p[1] == 'plan'
                ? await _planlar.bul(p[2])
                : p.length < 4
                    ? null
                    : (await _planlar.hepsi(bas: p[3])).where((x) => x.takvimId == p[2] && x.gun == p[3]).firstOrNull;
        if (plan != null && plan.durum != PlanDurumu.planli) await cevapla(r.id);
        continue;
      }
      if (!olay.form || olay == SoruOlayi.kanit || !a.contains(g)) continue;
      if (!acik.contains(a.endsWith(':2') ? a.substring(0, a.length - 2) : a)) await cevapla(r.id);
    }
  }

  /// Görevlerin bugünkü hâli (Koçun dosyaları ekranı ve koçun bağlamı).
  Future<List<GorevHali>> gorevHalleriOku() async {
    final simdi = _clock();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final gorevler = await _gorevler.hepsi();
    final takvim = await _takvim.hepsi();
    final kayit = await gunKayitlari(_db, gun);
    final gecmis = await _gecmis(simdi);
    final bugunVar = {for (final s in await _gunlukSorular(simdi, takvim, gorevler, kayit: const GunKayitlari())) s.gorevId};
    final saatler = calismaSaatleri(takvim, await _planlar.hepsi(bas: gunAnahtariYaz(gun)), gun);
    final bilinen = saatler.where((c) => c.durum != PlanDurumu.planli).length;
    final merak = gecmis.where((s) => (s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme) && gunAnahtariYaz(s.zaman) == gunAnahtariYaz(gun)).length;
    final dun = [
      for (final o in await EkranSuresiDeposu(_db).son(baslangic: DateTime(gun.year, gun.month, gun.day - 1)))
        if (o.baglam == 'gun' && o.bas.isBefore(gun)) o,
    ].firstOrNull;
    return gorevHalleri(
      gorevler: gorevler,
      simdi: simdi,
      bugunVar: {...bugunVar, if (saatler.isNotEmpty) gorevEtut, if (kursBitisi(takvim, gun) != null) gorevKurs, gorevMerak},
      kursOkulla: kursOkullaBirlikte(takvim, gun),
      gecmis: gecmis,
      notlar: {
        if (kayit.uykuDk != null) gorevUyku: sureMetni(kayit.uykuDk!),
        if (kayit.okul) gorevOkul: 'yazıldı',
        if (kayit.kurs) gorevKurs: 'yazıldı',
        if (kayit.bosZaman) gorevBos: 'yazıldı',
        if (bilinen > 0) gorevEtut: '$bilinen/${saatler.length}',
        if (merak > 0) gorevMerak: '$merak soru',
        if (dun != null) gorevEkran: 'dün ${sureMetni(dun.toplamDk)}',
        for (final g in gorevler)
          if (!g.hazir && g.tabloId != null && kayit.tablolar.contains(g.tabloId)) g.id: 'yazıldı',
      },
    );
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
    // Koç okul dönüşünde zaten yazdıysa döküm yalnız Bugün'deki kartta görünür.
    final yazdi = tur == RaporTuru.okul && (await _q("SELECT 1 FROM koc_bildirimler WHERE neden = ? AND durum = 'gonderildi' LIMIT 1", [Variable.withString('donus:$gun')])).isNotEmpty;
    if (!yazdi) await _sohbet.ekle(rol: 'koc', metin: r.metin, kaynak: kocRaporKaynagi, zaman: simdi, id: 'r-$gun-${tur.anahtar}', yoksaEkle: true);
    return r;
  }

  Future<void> raporKapat() async {
    final k = await _sonRapor();
    if (k != null) await _raporYaz(RaporKaydi(gun: k.gun, tur: k.tur, kapali: true));
  }

  Future<List<SorulmusSoru>> _gecmis(DateTime simdi) async => [
        for (final r in await _q("SELECT id, anahtar, olay, sorulacak, durum, sayac FROM koc_takipler WHERE durum != 'acik' AND sorulacak >= ?", [Variable.withInt(_sn(simdi.subtract(const Duration(days: tanimaTekrarGunu + 1))))]))
          (
            anahtar: r.data['anahtar'] as String? ?? takipAnahtari(r.data['id'] as String, (r.data['sayac'] as num).toInt()),
            olay: SoruOlayi.coz(r.data['olay'] as String?),
            zaman: _t(r.data['sorulacak']),
            bekliyor: r.data['durum'] == 'soruldu' && simdi.difference(_t(r.data['sorulacak'])) <= kartOmru,
            cevaplandi: r.data['durum'] == 'cevaplandi' || r.data['durum'] == 'kapandi',
            form: SoruOlayi.coz(r.data['olay'] as String?).form,
          ),
      ];

  Future<List<KocSoru>> _olaylar(DateTime simdi, List<TakvimKalemi> takvim, List<KocGorev> gorevler) async {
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
    // Yalnız etütten çıkınca: art arda etütlerin arasında sorulmaz, sonuncunun sorusu hepsini kapsar.
    final biten = etutCikislari(saatler).reversed.where((c) => !c.bit.isAfter(simdi) && simdi.difference(c.bit) < const Duration(hours: 6)).firstOrNull;
    final etut = gorevler.where((g) => g.id == gorevEtut).firstOrNull;
    final son = oturumlar.isNotEmpty && oturumlar.first.bit.difference(oturumlar.first.bas).inMinutes >= 5 ? oturumlar.first : null;
    final kanitli = await _kanitIste?.call() ?? false;
    final oturumKaniti = son == null ? null : 'kanit:oturum:${son.id}';
    // Kanıt beklerken oturumun sohbet sorusu öne geçmez.
    final kanitBekliyor = kanitli && son != null && (await _q("SELECT 1 FROM koc_takipler WHERE anahtar = ? AND durum = 'cevaplandi'", [Variable.withString(oturumKaniti!)])).isEmpty;
    return [
      // Yalnız sonuncusu: eski oturumlar için geriye dönük soru yağmaz.
      if (kanitBekliyor) kanitSorusu(oturumKaniti!, son.baslik) else if (son != null) oturumSorusu(son),
      if (kanitli && biten != null && (etut?.gunde(biten.bas) ?? false) && (biten.durum == PlanDurumu.tamam || biten.durum == PlanDurumu.yarim) && !calisilan.any((o) => o.$1.isBefore(biten.bit) && biten.bas.isBefore(o.$2)))
        kanitSorusu('kanit:${calismaSorusu(biten).anahtar}', biten.baslik),
      // O saatte oturum varsa oturumun sorusu yeter.
      if (biten != null && (etut?.gunde(biten.bas) ?? false) && biten.durum == PlanDurumu.planli && !calisilan.any((o) => o.$1.isBefore(biten.bit) && biten.bas.isBefore(o.$2))) calismaSorusu(biten, okulda: await _bugunIslenen(gun)),
      // Ne çalıştığı yazıldı (formla ya da koça anlatarak): sırada yanlışlar var.
      if (biten != null && (etut?.gunde(biten.bas) ?? false) && (biten.durum == PlanDurumu.tamam || biten.durum == PlanDurumu.yarim) && simdi.difference(biten.bit) < const Duration(hours: 3) && !await _soruEklendi(etutBlogu(saatler, biten).first.bas))
        yanlisSorusu(calismaSorusu(biten).anahtar),
      for (final r in await (_db.select(_db.kocTakipler)
            ..where((t) => t.durum.equals('acik') & t.sorulacak.isSmallerOrEqualValue(_sn(simdi)))
            ..orderBy([(t) => OrderingTerm.asc(t.sorulacak)]))
          .get())
        _soru(r),
    ];
  }

  /// [bas]tan beri yanlış defterine soru eklendi mi.
  Future<bool> _soruEklendi(DateTime bas) async => (await _q('SELECT 1 FROM question_cards WHERE created_at >= ? LIMIT 1', [Variable.withInt(_sn(bas))])).isNotEmpty;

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
    final bilgiler = await _q("SELECT DISTINCT tur, konu, alan FROM koc_bilgiler WHERE durum = '${BilgiDurumu.gecerli.anahtar}' "
        "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || koc_bilgiler.mesaj_id)");
    return MerakGirdisi(
      simdi: simdi,
      takvim: takvim,
      konular: await _gunluk.konuDurumu(simdi),
      varOlanBilgi: {for (final r in bilgiler) BilgiTuru.coz(r.data['tur'] as String)},
      uzun: [for (final g in await UzunGorevDeposu(_db).hepsi()) if (uzunSorulur(g, simdi)) g],
      bilinenOgretmenler: {for (final r in bilgiler) if (r.data['tur'] == BilgiTuru.ogretmen.anahtar) normalizeTr('${r.data['konu']} ${r.data['alan']}')},
      hedefVar: KocHedef.ayristir((await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocHedefAnahtari))).getSingleOrNull())?.metaValue).hedef.isNotEmpty,
      ekranOlcumuVar: (await EkranSuresiDeposu(_db).gunler()).isNotEmpty,
      fotosuzDeneme: deneme.isEmpty ? null : (deneme.first.data['id'] as String, deneme.first.data['title'] as String),
    );
  }

  /// Soruyu sorar: kaydı `soruldu` olur; formla cevaplanmayan sorunun metni sohbete koçun mesajı olarak
  /// TEK KEZ düşer. Daha önce sorulmuş anahtar yeniden sorulmaz (null döner). Cevap bekleyen eski soru
  /// kapanır: ekranda tek soru vardır. Merak soruları [merakTekrari] gün sonra yeniden sorulabilir.
  Future<KocSoru?> sor(KocSoru s) => _db.transaction(() async {
        final simdi = _clock();
        final var1 = await (_db.select(_db.kocTakipler)..where((t) => s.id.isNotEmpty ? t.id.equals(s.id) : t.anahtar.equals(s.anahtar))).get();
        final merak = s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme;
        if (var1.any((r) => r.durum != 'acik' && (!merak || simdi.difference(_t(r.sorulacak)).inDays < merakTekrari(s.anahtar)))) return null;
        // Kilitleyen sorular araya giren soruyla kapanmaz.
        await (_db.update(_db.kocTakipler)..where((t) => t.durum.equals('soruldu') & t.olay.isNotIn([for (final o in SoruOlayi.values) if (o.kilitler) o.anahtar])))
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
        if (!s.olay.form) await _sohbet.ekle(rol: 'koc', metin: s.metin, kaynak: 'bildirim', zaman: simdi, id: (acik?.sayac ?? 0) == 0 ? 't-$id' : 't-$id-${acik!.sayac}', yoksaEkle: true);
        return KocSoru(id: id, olay: s.olay, anahtar: s.anahtar, metin: s.metin, zaman: simdi);
      });

  /// Öğrenci sohbete yazdı: sohbette bekleyen soru cevaplanmış sayılır (cevabı koç okur). Form kartı
  /// durur: koç cevabı kaydederse [guncelle] kapatır.
  Future<void> cevaplandi({bool kilit = false}) async {
    final simdi = _clock();
    await (_db.update(_db.kocTakipler)..where((t) => t.durum.equals('soruldu') & t.olay.isNotIn([for (final o in SoruOlayi.values) if (o.form || (kilit && o.kilitler)) o.anahtar])))
        .write(KocTakiplerCompanion(durum: const Value('cevaplandi'), kapandiAt: Value(_sn(simdi))));
  }

  /// Form dolduruldu. [sonuc]: kanıtta `foto:<yol>` ya da `yok`.
  Future<void> cevapla(String id, {String? sonuc}) => (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id)))
      .write(KocTakiplerCompanion(durum: const Value('cevaplandi'), sonuc: sonuc == null ? const Value.absent() : Value(sonuc), kapandiAt: Value(_sn(_clock()))));

  /// Form sorusu sohbette anlatılacak: metni sohbete düşer, kart kapanır.
  Future<void> sohbeteTasi(KocSoru s) async {
    await _sohbet.ekle(rol: 'koc', metin: s.metin, kaynak: 'bildirim', zaman: _clock(), id: 't-${s.id}', yoksaEkle: true);
    await cevapla(s.id);
  }

  /// "Şimdi değil": bir daha sorulmaz, koç geçiştirildiğini görür.
  Future<void> gec(String id) => (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id)))
      .write(KocTakiplerCompanion(durum: const Value('gecti'), sonuc: const Value('şimdi değil dedi'), kapandiAt: Value(_sn(_clock()))));

  /// Son günlerde cevapsız kalan sohbet soruları (koç bağlamı; formlar görev bölümünde görünür).
  Future<List<KocSoru>> gecilenler({int gun = 2}) async => [
        for (final r in await (_db.select(_db.kocTakipler)
              ..where((t) => t.durum.equals('gecti') & t.olay.isNotIn([for (final o in SoruOlayi.values) if (o.form) o.anahtar]) & t.sorulacak.isBiggerOrEqualValue(_sn(_clock().subtract(Duration(days: gun)))))
              ..orderBy([(t) => OrderingTerm.desc(t.sorulacak)])
              ..limit(4))
            .get())
          _soru(r),
      ];
}
