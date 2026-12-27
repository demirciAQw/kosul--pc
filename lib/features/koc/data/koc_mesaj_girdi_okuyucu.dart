import 'dart:math' show min;

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart';
import '../domain/koc_sorular.dart';
import 'koc_bildirim_deposu.dart';
import 'koc_soru_servisi.dart' show takipAnahtari;

int _i(Object? v) => ((v as num?) ?? 0).toInt();
DateTime _t(Object? sn) => DateTime.fromMillisecondsSinceEpoch(_i(sn) * 1000);
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Okul çıkışından, çalışma saatinin bitişinden ve cevapsız kalan sorudan bu kadar sonra bildirilir.
const okulGecikmesi = Duration(minutes: 20);
const calismaGecikmesi = Duration(minutes: 2);
const cevapsizGecikmesi = Duration(minutes: 10);

MesajSablonu olayinSablonu(SoruOlayi o) => switch (o) {
      SoruOlayi.oturum => MesajSablonu.oturumSonrasi,
      SoruOlayi.calisma => MesajSablonu.calismaSonrasi,
      SoruOlayi.yapilacak => MesajSablonu.yapilacakSonrasi,
      SoruOlayi.okul => MesajSablonu.okulDonusu,
      _ => MesajSablonu.takip,
    };

SoruOlayi? sablonunOlayi(String sablon) => switch (MesajSablonu.coz(sablon)) {
      MesajSablonu.oturumSonrasi => SoruOlayi.oturum,
      MesajSablonu.calismaSonrasi => SoruOlayi.calisma,
      MesajSablonu.yapilacakSonrasi => SoruOlayi.yapilacak,
      MesajSablonu.okulDonusu => SoruOlayi.okul,
      MesajSablonu.takip => SoruOlayi.koc,
      _ => null,
    };

/// Bildirim kurallarının girdisini yerel veritabanından okur. Her şey cihazda kalır, Claude'a GİTMEZ.
/// Gizli (`koc_gizli`) kayıtlar sayılmaz.
class KocMesajGirdiOkuyucu {
  KocMesajGirdiOkuyucu(this._db, this._bildirimler)
      : _takvim = TakvimDeposu(_db),
        _planlar = OturumPlaniDeposu(_db);
  final AppDatabase _db;
  final KocBildirimDeposu _bildirimler;
  final TakvimDeposu _takvim;
  final OturumPlaniDeposu _planlar;

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  Future<KocMesajGirdisi> oku({required DateTime simdi, required KocMesajAyarlari ayar}) async {
    final temas = await _q(
      "SELECT MAX(t) AS t FROM (SELECT MAX(a.created_at) AS t FROM anlik_notes a WHERE a.kind = 'anlik' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'anlik_notes:' || a.id) "
      "UNION ALL SELECT MAX(s.created_at) FROM koc_sohbet s WHERE s.rol = 'ogrenci' "
      "AND NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'koc_sohbet:' || s.id))",
    );
    final takvim = await _takvim.hepsi();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final yazildi = await okulYazilanlar(_db, gun, takvim);
    final olaylar = <KocOlay>[];
    void ekle(DateTime t, KocSoru s) => olaylar.add(KocOlay(t, olayinSablonu(s.olay), s.metin, s.anahtar));

    for (var i = 0; i < 3; i++) {
      final g = DateTime(gun.year, gun.month, gun.day + i);
      final cikis = okulCikisi(takvim, g);
      if (cikis == null) continue;
      final s = okulSorusu(gunAnahtariYaz(g), okulDersleri(takvim, g), konuVar: i == 0 && yazildi.konu, odevVar: i == 0 && yazildi.odev);
      if (s != null) ekle(cikis.add(okulGecikmesi), s);
    }
    // Dünden başlar: gece yarısını geçen çalışmanın bildirimi 00:00'dan sonra da kurulu kalır.
    final dun = DateTime(gun.year, gun.month, gun.day - 1);
    final calisilan = await oturumAraliklari(_db, simdi);
    for (final c in calismaSaatleri(takvim, await _planlar.hepsi(bas: gunAnahtariYaz(dun)), dun, gunSayisi: 4)) {
      // O saatte oturum varsa oturumun sorusu yeter.
      if (c.bit.isAfter(gun) && c.durum == PlanDurumu.planli && !calisilan.any((o) => o.$1.isBefore(c.bit) && c.bas.isBefore(o.$2))) ekle(c.bit.add(calismaGecikmesi), calismaSorusu(c));
    }
    for (final r in await _q(
      "SELECT id, soru, sorulacak, durum, olay, anahtar, sayac FROM koc_takipler WHERE (durum = 'acik' AND sorulacak > ?) OR (durum = 'soruldu' AND sorulacak > ?) ORDER BY sorulacak LIMIT 20",
      [Variable.withInt(_sn(simdi)), Variable.withInt(_sn(simdi.subtract(cevapsizGecikmesi)))],
    )) {
      final olay = SoruOlayi.coz(r.data['olay'] as String?);
      final bekliyor = r.data['durum'] == 'soruldu';
      if (bekliyor && olay == SoruOlayi.merak) continue; // merak ekranda sorulur, peşinden bildirim gitmez
      final t = _t(r.data['sorulacak']);
      ekle(bekliyor ? t.add(cevapsizGecikmesi) : t,
          KocSoru(olay: olay, anahtar: r.data['anahtar'] as String? ?? takipAnahtari(r.data['id'] as String, _i(r.data['sayac'])), metin: r.data['soru'] as String));
    }
    // Sorulmuş (ekranda görülmüş) olay yeniden bildirilmez; tek istisna yukarıdaki cevapsız hatırlatması.
    final sorulan = {for (final r in await _q("SELECT anahtar FROM koc_takipler WHERE anahtar IS NOT NULL AND durum NOT IN ('acik', 'soruldu')")) r.data['anahtar'] as String};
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

/// O gün için işlenen konu ve ilk dersten sonra eklenmiş ödev kaydı var mı (varsa bir daha sorulmaz).
/// Okula gitmeden yazılan ödev o günün ödevi sayılmaz.
Future<({bool konu, bool odev})> okulYazilanlar(AppDatabase db, DateTime gun, List<TakvimKalemi> takvim) async {
  final ilk = [for (final k in takvim) if (k.tur == TakvimTuru.ders && k.gunde(gun.weekday)) k.baslangicDk].fold(13 * 60, min);
  final sinir = [Variable.withInt(_sn(gun)), Variable.withInt(_sn(DateTime(gun.year, gun.month, gun.day + 1)))];
  final r = await db.customSelect(
    'SELECT EXISTS (SELECT 1 FROM okulda_islenen WHERE tarih >= ?1 AND tarih < ?2) AS konu, '
    "EXISTS (SELECT 1 FROM yapilacaklar WHERE tur = 'odev' AND created_at >= ?3 AND created_at < ?2) AS odev",
    variables: [...sinir, Variable.withInt(_sn(DateTime(gun.year, gun.month, gun.day, ilk ~/ 60, ilk % 60)))],
  ).getSingle();
  return (konu: r.data['konu'] == 1, odev: r.data['odev'] == 1);
}
