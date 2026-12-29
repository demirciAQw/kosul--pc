import '../../../core/database/app_database.dart';
import '../../../core/database/health_tables.dart';
import '../../../core/text/turkish_text.dart';
import '../../../core/utils/id_generator.dart';
import '../../saglik/data/saglik_deposu.dart';
import '../../saglik/domain/saglik.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart' show saatMetni;
import '../domain/konu_durumu.dart' show dersKoku;
import '../domain/koc_tablo.dart';
import 'koc_cizelge_deposu.dart';
import 'koc_tablo_deposu.dart';

/// Okul ve DYK formunun bir satırı.
class DersCevabi {
  const DersCevabi({required this.ders, this.dyk = false, this.konu = '', this.bosGecti = false, this.basDk});
  final String ders;
  final bool dyk;

  /// İşlenen konu; [bosGecti] ise o derste ne yaptığı.
  final String konu;
  final bool bosGecti;

  /// Boş geçen dersin başlangıcı (biliniyorsa): aynı günün aynı adlı dersleri karışmasın.
  final int? basDk;
}

/// Koçun formlarındaki cevapları yazar: telefonda kalır, Claude'a istek gitmez.
class KocFormKaydi {
  KocFormKaydi(AppDatabase db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _saglik = SaglikDeposu(db, clock: clock, ids: ids),
        _cizelge = KocCizelgeDeposu(db, clock: clock, ids: ids),
        _tablolar = KocTabloDeposu(db, clock: clock, ids: ids),
        _planlar = OturumPlaniDeposu(db, clock: clock, ids: ids);
  final SaglikDeposu _saglik;
  final KocCizelgeDeposu _cizelge;
  final KocTabloDeposu _tablolar;
  final OturumPlaniDeposu _planlar;

  static const _kalkmis = 'Bu çalışma saati takvimden kalkmış.';

  Future<void> uyku(DateTime gun, int dk) async {
    if (dk < enAzUykuDk || dk > enCokUykuDk) throw ArgumentError('Uyku süresi bir gecelik olmalı.');
    await _saglik.soylenenYaz(SaglikGunu(gun: gunAnahtariYaz(gun), kaynak: healthSourceSaid, uykuDk: dk));
  }

  /// Son bilinen uyku süresi: form buradan başlar.
  Future<int> uykuOnerisi() async => saglikSec(await _saglik.son(gun: 14)).where((s) => s.uyku != null).firstOrNull?.uyku?.uykuDk ?? 7 * 60;

  /// Yazılan her ders kaydedilir; aynı konu ikinci kez yazılmaz. Boş geçen dersin karşılığı boş zaman
  /// tablosudur. Dönen: yazılan satır sayısı.
  Future<int> dersler(DateTime gun, List<DersCevabi> l) async {
    var n = 0;
    final bos = hazirTablolar.firstWhere((t) => t.id == tabloBos);
    final varOlan = [for (final o in await _cizelge.okul(bas: gun)) if (gunAnahtariYaz(o.tarih) == gunAnahtariYaz(gun)) o];
    for (final d in l) {
      final m = d.konu.trim();
      if (d.bosGecti) {
        await _tablolar.satirYaz(bos, gun: gunAnahtariYaz(gun), degerler: {'Ne': 'Boş ${d.ders} dersi${m.isEmpty ? '' : ': $m'}'}, etiketler: [bosDersEtiketi, if (d.dyk) bosDykEtiketi, if (d.basDk != null) saatMetni(d.basDk!)], tekrarsiz: d.basDk == null);
        n++;
      } else if (m.isNotEmpty) {
        if (varOlan.any((o) => o.dyk == d.dyk && dersKoku(o.ders) == dersKoku(d.ders) && normalizeTr(o.konu) == normalizeTr(m))) continue;
        await _cizelge.okulEkle(tarih: gun, ders: d.ders, konu: m, kaynak: 'ben', dyk: d.dyk);
        n++;
      }
    }
    return n;
  }

  /// [anahtar]: sorunun anahtarı (`calisma:etut:<takvimId>:<gun>` ya da `calisma:plan:<id>`).
  Future<void> calisma(String anahtar, PlanDurumu durum, String metin, {CalismaSaati? saat}) async {
    final m = metin.trim();
    final p = anahtar.split(':');
    if (p.length >= 3 && p[1] == 'plan') {
      final plan = await _planlar.bul(p[2]);
      if (plan == null) throw ArgumentError(_kalkmis);
      await _planlar.yaz(id: plan.id, gun: plan.gun, durum: durum, sonuc: m.isEmpty ? null : m);
    } else if (saat != null) {
      // Ne yapılacağı yazılmamışsa öğrencinin anlattığı "ne"ye de girer.
      await _planlar.yaz(
        gun: saat.gun,
        takvimId: saat.takvimId,
        baslangicDk: saat.bas.hour * 60 + saat.bas.minute,
        bitisDk: saat.bit.hour * 60 + saat.bit.minute,
        ne: saat.ne.isEmpty && m.isNotEmpty ? m : null,
        durum: durum,
        sonuc: m.isEmpty || saat.ne.isEmpty ? null : m,
      );
    } else {
      throw ArgumentError(_kalkmis);
    }
  }

  Future<void> bosZaman(DateTime gun, String ne, {int? dk}) async {
    final bos = hazirTablolar.firstWhere((t) => t.id == tabloBos);
    await _tablolar.satirYaz(bos, gun: gunAnahtariYaz(gun), degerler: tabloSatiriCoz(bos, {'Ne': ne, if (dk != null && dk > 0) 'Süre': sureYaz(dk)}));
  }

  Future<void> tablo(KocTablo t, DateTime gun, Map<String, String> degerler, {List<String>? etiketler, String? id}) =>
      _tablolar.satirYaz(t, id: id, gun: gunAnahtariYaz(gun), degerler: tabloSatiriCoz(t, degerler), etiketler: etiketler, tamami: true);
}
