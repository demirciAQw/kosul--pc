import 'dart:convert';

import '../../../core/database/app_database.dart';
import '../domain/coach_model.dart';
import '../domain/koc_gizli.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_sicak.dart' show pencereSicakEnCok;
import '../domain/koc_sohbet_ozeti.dart';
import '../domain/koc_zaman.dart';
import 'claude_coach_model.dart';
import 'koc_kanal_deposu.dart';

const kocOzetAnahtari = 'koc.sohbet_ozet';

/// Uzun sohbetlerin kısa özetleri (`app_meta` `koc.sohbet_ozet`): `{kanal: {anahtar: özet}}`.
/// Türev veridir: kaybolursa yeniden çıkar.
class KocOzetDeposu {
  KocOzetDeposu(this._db);
  final AppDatabase _db;

  Future<Map<String, Map<String, String>>> _hepsi() async {
    final r = await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(kocOzetAnahtari))).getSingleOrNull();
    if (r == null) return {};
    try {
      final j = jsonDecode(r.metaValue);
      return {
        if (j is Map)
          for (final e in j.entries)
            if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) if (x.value is String) '${x.key}': x.value as String},
      };
    } on FormatException {
      return {};
    }
  }

  Future<Map<String, String>> oku(String kanal) async => (await _hepsi())[kanal] ?? const {};

  /// Kanalın özetlerini [ozetler] yapar (artık gerekmeyenler gider).
  Future<void> yaz(String kanal, Map<String, String> ozetler) => _db.transaction(() async {
        final h = await _hepsi();
        ozetler.isEmpty ? h.remove(kanal) : h[kanal] = ozetler;
        await _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: kocOzetAnahtari, metaValue: jsonEncode(h)));
      });
}

/// Tur bittikten SONRA çalışan bakım: pencereden çıkan öbeklerin özetini, yeni sohbetin adını küçük
/// modele yazdırır. Cevabı bekletmez; olmazsa sohbet yine çalışır (özetsiz öbek tarihiyle görünür).
class KocSohbetBakimi {
  KocSohbetBakimi({required this.ozetler, required this.kanallar, required this.haiku, this.yerel = cihazSaati});
  final KocOzetDeposu ozetler;
  final KocKanalDeposu kanallar;
  final ClaudeTekIstek haiku;
  final YerelSaat yerel;

  /// Bir turda çıkarılan en çok özet (uzun eski sohbet birkaç turda tamamlanır).
  static const turBasina = 3;

  /// [gecmis]: koça gösterilebilecek mesajlar. Kullanılan token'ları döner.
  Future<List<KocToken>> ozetle({required String kanal, required List<KocMesaj> gecmis, required GizliKume gizli}) async {
    final uygun = uygunMesajlar(gecmis, gizli);
    // Sıradaki öğrenci mesajı gelince pencere nereden başlayacaksa oraya kadar.
    final bas = pencereBasi(uygun, adet: uygun.length + 1);
    final ogeler = ozetlenecekler(uygun, bas);
    // Önbellek sıcakken istek daha eski bir pencereyle gider: onun özetleri de durur.
    final tutulan = ozetlenecekler(uygun, bas, enCok: enCokOzet + pencereSicakEnCok ~/ pencereAdimi);
    final eski = await ozetler.oku(kanal);
    final yeni = {for (final o in tutulan) if (eski[o.anahtar] case final m?) o.anahtar: m};
    final eksik = [for (final o in ogeler.reversed) if (!yeni.containsKey(o.anahtar)) o];
    final token = <KocToken>[];
    for (final o in eksik.take(turBasina)) {
      // Biri olmazsa öncekiler boşa gitmez: yazılanlar saklanır, kalan sonraki turda denenir.
      final ({String metin, KocToken token, bool reddedildi})? y;
      try {
        y = await haiku.yaz(sistem: kocOzetIstemi, metin: ozetGirdisi(o.mesajlar, yerel: yerel), maxTokens: 2048);
      } catch (_) {
        break;
      }
      if (y == null) break;
      token.add(y.token);
      final m = zamanTaklitsiz(y.metin.trim());
      if (m.isNotEmpty) yeni[o.anahtar] = m.length > 1200 ? '${m.substring(0, 1200)}…' : m;
    }
    if (yeni.length != eski.length || yeni.keys.any((k) => !eski.containsKey(k))) await ozetler.yaz(kanal, yeni);
    return token;
  }

  /// İlk cevaptan sonra sohbete kısa ad verir; öğrenci bu arada ad verdiyse dokunmaz.
  Future<KocToken?> adla({required String kanal, required String gecici, required String soru, required String cevap}) async {
    String kes(String s) => s.length > 800 ? s.substring(0, 800) : s;
    final y = await haiku.yaz(sistem: kocBaslikIstemi, metin: 'Mesaj:\n${kes(soru)}\n\nCevap:\n${kes(cevap)}', maxTokens: 512);
    if (y == null) return null;
    final ad = baslikTemizle(y.metin);
    if (ad != null) await kanallar.adiGuncelle(kanal, eski: gecici, yeni: ad);
    return y.token;
  }
}
