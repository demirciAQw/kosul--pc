import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../yapilacaklar/data/yapilacak_deposu.dart';
import '../domain/bugunku_sinav.dart';
import '../domain/gunluk_plan.dart';
import '../domain/konu_durumu.dart';
import '../domain/konu_sirasi.dart';
import '../domain/meb_sirasi.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart';
import '../domain/koc_gunluk_sorular.dart';
import '../domain/koc_gorev.dart';
import '../domain/koc_sorular.dart';
import 'koc_bildirim_deposu.dart';
import 'koc_bilgi_deposu.dart';
import 'koc_gorev_deposu.dart';
import 'koc_gun_kayitlari.dart';
import 'koc_gunluk_deposu.dart';
import 'koc_soru_servisi.dart' show takipAnahtari;

int _i(Object? v) => ((v as num?) ?? 0).toInt();
DateTime _t(Object? sn) => DateTime.fromMillisecondsSinceEpoch(_i(sn) * 1000);
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Çalışma saatinin bitişinden ve cevapsız kalan sorudan bu kadar sonra bildirilir.
const calismaGecikmesi = Duration(minutes: 3);
const cevapsizGecikmesi = Duration(minutes: 10);

/// Vakti geçmiş ama gidememiş soru, meşguliyet bittikten sonra en geç bu kadar içinde gider.
const cikisOmru = Duration(hours: 3);
const tutulanOmru = Duration(hours: 1);

/// Cevapsız kalan kilitleyici soru bu dakikalarda yinelenir.
const israrDakikalari = [10, 30, 60, 120, 240];
String israrMetni(String soru) => 'Cevabını bekliyorum. $soru';

MesajSablonu olayinSablonu(SoruOlayi o) => switch (o) {
      SoruOlayi.oturum => MesajSablonu.oturumSonrasi,
      SoruOlayi.calisma => MesajSablonu.calismaSonrasi,
      SoruOlayi.yapilacak => MesajSablonu.yapilacakSonrasi,
      SoruOlayi.okul => MesajSablonu.okulDonusu,
      SoruOlayi.uyku => MesajSablonu.uyku,
      SoruOlayi.kurs => MesajSablonu.kurs,
      SoruOlayi.bosZaman => MesajSablonu.bosZaman,
      SoruOlayi.gorev => MesajSablonu.gorev,
      SoruOlayi.tablo => MesajSablonu.tablo,
      _ => MesajSablonu.takip,
    };

SoruOlayi? sablonunOlayi(String sablon) => switch (MesajSablonu.coz(sablon)) {
      MesajSablonu.oturumSonrasi => SoruOlayi.oturum,
      MesajSablonu.calismaSonrasi => SoruOlayi.calisma,
      MesajSablonu.yapilacakSonrasi => SoruOlayi.yapilacak,
      MesajSablonu.okulDonusu => SoruOlayi.okul,
      MesajSablonu.takip => SoruOlayi.koc,
      MesajSablonu.uyku => SoruOlayi.uyku,
      MesajSablonu.kurs => SoruOlayi.kurs,
      MesajSablonu.bosZaman => SoruOlayi.bosZaman,
      MesajSablonu.gorev => SoruOlayi.gorev,
      MesajSablonu.tablo => SoruOlayi.tablo,
      _ => null,
    };

/// Bildirim kurallarının girdisini yerel veritabanından okur. Her şey cihazda kalır, Claude'a GİTMEZ.
/// Gizli (`koc_gizli`) kayıtlar sayılmaz.
class KocMesajGirdiOkuyucu {
  KocMesajGirdiOkuyucu(this._db, this._bildirimler)
      : _takvim = TakvimDeposu(_db),
        _planlar = OturumPlaniDeposu(_db),
        _gorevler = KocGorevDeposu(_db);
  final AppDatabase _db;
  final KocBildirimDeposu _bildirimler;
  final TakvimDeposu _takvim;
  final OturumPlaniDeposu _planlar;
  final KocGorevDeposu _gorevler;

  /// Görev soruları bu kadar gün için kurulur: uygulama birkaç gün açılmasa da koç sormayı bırakmaz.
  static const gorevGunu = 7;

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  Future<KocMesajGirdisi> oku({required DateTime simdi, required KocMesajAyarlari ayar}) async {
    final temas = await _q(
      "SELECT MAX(t) AS t FROM (SELECT MAX(a.created_at) AS t FROM anlik_notes a WHERE a.kind = 'anlik' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'anlik_notes:' || a.id) "
      "UNION ALL SELECT MAX(s.created_at) FROM koc_sohbet s WHERE s.rol = 'ogrenci' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || s.id) "
      // Formla verilen cevap da temastır.
      "UNION ALL SELECT MAX(kapandi_at) FROM koc_takipler WHERE durum = 'cevaplandi')",
    );
    final takvim = await _takvim.hepsi();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final olaylar = <KocOlay>[];
    // Meşgulken (ya da başka bir sorunun hemen ardından) vakti geçen soru plan yenilenince kaybolmaz:
    // meşguliyet bitince gider. Gitmiş olanı kurallar ikinci kez göndermez.
    void ekle(DateTime t, KocSoru s, [MesajSablonu? tur]) {
      final sablon = tur ?? olayinSablonu(s.olay);
      var z = t;
      if (!t.isAfter(simdi)) {
        final bos = mesgulBitisi(takvim, t)?.add(const Duration(minutes: 5)) ?? t;
        final pay = cikisSablonlari.contains(sablon) ? cikisOmru : bos.isAfter(t) ? tutulanOmru : Duration.zero;
        if (gunAnahtariYaz(t) != gunAnahtariYaz(simdi) || simdi.difference(bos) >= pay) return;
        z = bos.isAfter(simdi) ? bos : simdi.add(const Duration(minutes: 2));
      }
      olaylar.add(KocOlay(z, sablon, s.metin, s.anahtar));
    }

    final gorevler = await _gorevler.hepsi();
    final adlar = await tabloAdlari(_db);
    final bilgiler = await KocBilgiDeposu(_db).hepsi();
    final isler = await YapilacakDeposu(_db).hepsi();
    final sorulanlar = await _q("SELECT anahtar, durum FROM koc_takipler WHERE anahtar IS NOT NULL AND durum != 'acik' AND sorulacak >= ?", [Variable.withInt(_sn(gun))]);
    // Bugün uygulamada sorulan günlük soru yeniden bildirilmez (bekleyen soru aşağıda ayrıca ele alınır).
    final bugunSorulan = {for (final r in sorulanlar) r.data['anahtar'] as String: r.data['durum'] as String};
    for (var i = 0; i < gorevGunu; i++) {
      final g = DateTime(gun.year, gun.month, gun.day + i);
      final l = gunlukSorular(
        gorevler: gorevler,
        takvim: takvim,
        gun: g,
        kayit: i == 0 ? await gunKayitlari(_db, g) : const GunKayitlari(),
        varsayilanUyanma: (ayar.sessizBit < 6 * 60 ? 6 * 60 : ayar.sessizBit) + 10,
        tabloAdi: adlar,
        sinavlar: bugunkuSinavlar(bilgiler, isler, g),
      );
      for (final s in l) {
        final sorulan = bugunSorulan[s.taban], tekrar = '${s.taban}:2';
        if (s.bildirim case final t? when sorulan == null) ekle(t, s.kur(s.taban));
        // Okul ve DYK: cevap gelmediyse akşam bir kez daha.
        if (s.ikinci case final t? when sorulan != 'cevaplandi' && !bugunSorulan.containsKey(tekrar)) ekle(t, s.kur(tekrar));
        // Uygulama hiç açılmadıysa da okul ve DYK sorusu yinelenir (açıldıysa aşağıdaki bekleyen soru yineler).
        if (s.ikinci != null && sorulan == null) {
          for (final dk in israrDakikalari.take(3)) {
            ekle(s.bildirim!.add(Duration(minutes: dk)), KocSoru(olay: s.kur(s.taban).olay, anahtar: 'israr:${s.taban}:$dk', metin: israrMetni(s.kur(s.taban).metin)), MesajSablonu.israr);
          }
        }
      }
    }
    // Dünden başlar: gece yarısını geçen çalışmanın bildirimi 00:00'dan sonra da kurulu kalır.
    final dun = DateTime(gun.year, gun.month, gun.day - 1);
    final bugunIslenen = await islenenKonular(_db, gun);
    final calisilan = await oturumAraliklari(_db, simdi);
    final etut = gorevler.where((g) => g.id == gorevEtut).firstOrNull;
    for (final c in etutCikislari(calismaSaatleri(takvim, await _planlar.hepsi(bas: gunAnahtariYaz(dun)), dun, gunSayisi: 4))) {
      // O saatte oturum varsa oturumun sorusu yeter.
      if ((etut?.gunde(c.bas) ?? false) && !bugunSorulan.containsKey(calismaSorusu(c).anahtar) && c.bit.isAfter(gun) && c.durum == PlanDurumu.planli && !calisilan.any((o) => o.$1.isBefore(c.bit) && c.bas.isBefore(o.$2))) ekle(c.bit.add(calismaGecikmesi), calismaSorusu(c, okulda: c.gun == gunAnahtariYaz(gun) ? bugunIslenen : const []));
    }
    for (final r in await _q(
      "SELECT id, soru, sorulacak, durum, olay, anahtar, sayac FROM koc_takipler WHERE (durum = 'acik' AND sorulacak > ?) OR (durum = 'soruldu' AND sorulacak > ?) ORDER BY sorulacak LIMIT 20",
      [Variable.withInt(_sn(gun)), Variable.withInt(_sn(simdi.subtract(Duration(minutes: israrDakikalari.last))))],
    )) {
      final olay = SoruOlayi.coz(r.data['olay'] as String?);
      final bekliyor = r.data['durum'] == 'soruldu';
      // Merak ekranda sorulur, peşinden bildirim gitmez.
      if (bekliyor && (olay == SoruOlayi.merak || olay == SoruOlayi.ekran)) continue;
      final t = _t(r.data['sorulacak']);
      if (bekliyor && olay.kilitler) {
        for (final dk in israrDakikalari) {
          ekle(t.add(Duration(minutes: dk)), KocSoru(olay: olay, anahtar: 'israr:${r.data['id']}:$dk', metin: israrMetni(r.data['soru'] as String)), MesajSablonu.israr);
        }
        continue;
      }
      if (bekliyor && t.isBefore(simdi.subtract(cevapsizGecikmesi))) continue;
      ekle(bekliyor ? t.add(cevapsizGecikmesi) : t,
          KocSoru(olay: olay, anahtar: r.data['anahtar'] as String? ?? takipAnahtari(r.data['id'] as String, _i(r.data['sayac'])), metin: r.data['soru'] as String));
    }
    // Sorulmuş (ekranda görülmüş) olay yeniden bildirilmez; tek istisna yukarıdaki cevapsız hatırlatması.
    final sorulan = {for (final r in await _q("SELECT anahtar FROM koc_takipler WHERE anahtar IS NOT NULL AND durum NOT IN ('acik', 'soruldu')")) r.data['anahtar'] as String};
    // Günün planı: bir haftası önden kurulur; veri değişince yeniden yazılır.
    if (ayar.planDk case final dk?) {
      final gunluk = KocGunlukDeposu(_db);
      final konuOlayi = await gunluk.konuOlaylari(simdi);
      final testler = await gunluk.kitapTestleri();
      final sirada = siradakiler(konuOlayi, mebDersSiralari);
      for (var i = 0; i < gorevGunu; i++) {
        final an = DateTime(gun.year, gun.month, gun.day + i, dk ~/ 60, dk % 60);
        final metin = gunlukPlanMetni(konuDurumlari(konuOlayi, testler, an), an, sirada: sirada);
        if (metin != null) ekle(an, KocSoru(olay: SoruOlayi.koc, anahtar: 'plan:${gunAnahtariYaz(an)}', metin: metin), MesajSablonu.plan);
      }
    }
    return KocMesajGirdisi(
      simdi: simdi,
      ayar: ayar,
      gecmis: [for (final b in await _bildirimler.sonGunler()) b.kayit],
      olaylar: [for (final o in olaylar) if (!sorulan.contains(o.anahtar)) o],
      sonTemas: temas.first.data['t'] == null ? null : _t(temas.first.data['t']),
    );
  }
}

/// Son bir günün çalışma oturumları; süren oturum en çok dört saat sürecek sayılır (unutulmuş olabilir).
Future<List<(DateTime, DateTime)>> oturumAraliklari(AppDatabase db, DateTime simdi) async => [
      for (final r in await db.customSelect(
        'SELECT started_at, ended_at FROM study_sessions WHERE started_at >= ?',
        variables: [Variable.withInt(_sn(simdi.subtract(const Duration(days: 1))))],
      ).get())
        (_t(r.data['started_at']), r.data['ended_at'] == null ? _t(r.data['started_at']).add(const Duration(hours: 4)) : _t(r.data['ended_at'])),
    ];
