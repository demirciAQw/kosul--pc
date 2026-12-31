/// Koçun görevlerinden doğan günlük sorular (saf Dart): bir günün hangi sorusu ne zaman sorulabilir,
/// ne zaman bildirilir. Uygulama açıkken `KocSoruServisi`, kapalıyken bildirimler AYNI listeyi kullanır.
///
/// Saatler sabit değildir: okul ve DYK sorusu o günün son dersine, uyku sorusu uyanma saatine bağlıdır;
/// akşam sorusunun dakikası her gün değişir.
library;

import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import 'koc_gorev.dart';
import 'koc_sorular.dart';

/// O gün için zaten yazılmış olanlar: yazılan yeniden sorulmaz.
class GunKayitlari {
  const GunKayitlari({this.uykuDk, this.okul = false, this.kurs = false, this.bosZaman = false, this.tablolar = const {}});

  /// Koçun görebildiği uyku.
  final int? uykuDk;
  final bool okul;
  final bool kurs;
  final bool bosZaman;

  /// O gün satırı olan tablolar (kimlik).
  final Set<String> tablolar;
}

class GunlukSoru {
  const GunlukSoru({required this.gorevId, required this.taban, required this.zaman, required this.kur, this.bildirim, this.ikinci});
  final String gorevId;

  /// `uyku:2026-11-30` gibi; ikinci soruşta sonuna `:2` gelir ([gunlukAnahtar]).
  final String taban;

  /// Bu andan sonra uygulama açılınca sorulur.
  final DateTime zaman;

  /// Uygulama açılmazsa bildirim anı; null: bildirilmez.
  final DateTime? bildirim;

  /// Cevap gelmezse ikinci ve son bildirimin anı (yalnız okul ve DYK çıkışı).
  final DateTime? ikinci;
  final KocSoru Function(String anahtar) kur;
}

/// Her gün başka bir dakika: 0–24.
int _oynama(String anahtar) => anahtar.codeUnits.fold(11, (a, c) => (a * 31 + c) & 0x3fffffff) % 25;

/// Dersin bitişinden bu kadar sonra sorulur (teneffüs zili değil, gerçekten çıkmış olsun).
const cikisPayi = Duration(minutes: 3);

/// Program girilmemişse okulun ardında DYK olabilir: bildirim bu saate bırakılır, uygulama açılınca yine
/// hemen sorulur.
const programsizBildirim = 18 * 60;

/// Cevapsız çıkış sorusu bu kadar sonra bir kez daha bildirilir.
const ikinciBildirim = Duration(hours: 3);

DateTime _an(DateTime gun, int dk) => DateTime(gun.year, gun.month, gun.day, dk ~/ 60, dk % 60);

/// Okul olan günde DYK da varsa ikisi tek formda, DYK bitince sorulur.
bool kursOkullaBirlikte(Iterable<TakvimKalemi> takvim, DateTime gun) => okulBitisi(takvim, gun) != null && kursBitisi(takvim, gun) != null;

/// O sabah uyanma saati: takvimdeki gece uykusunun bitişi; yoksa null.
int? uyanmaDk(Iterable<TakvimKalemi> takvim, DateTime gun) {
  final dun = DateTime(gun.year, gun.month, gun.day - 1).weekday;
  final l = [
    for (final k in takvim)
      if (k.tur == TakvimTuru.uyku && k.bitisDk <= 12 * 60 && k.gunde(k.geceyiGecer ? dun : gun.weekday)) k.bitisDk,
  ]..sort();
  return l.lastOrNull;
}

/// [gun]ün günlük soruları, önem sırasıyla. [varsayilanUyanma]: takvimde uyku yoksa (gün içi dakika).
/// [ekran]: ekran ölçümleri, [gun]den önceki günden geriye. [tabloAdi]: tablo kimliği → adı.
List<GunlukSoru> gunlukSorular({
  required List<KocGorev> gorevler,
  required List<TakvimKalemi> takvim,
  required DateTime gun,
  GunKayitlari kayit = const GunKayitlari(),
  int varsayilanUyanma = 7 * 60 + 10,
  List<EkranGunu> ekran = const [],
  bool ekranUzunSuredirSorulmadi = false,
  Map<String, String> tabloAdi = const {},
  List<String> sinavlar = const [],
}) {
  final g = gunAnahtariYaz(gun);
  final acik = {for (final x in gorevler) if (x.gunde(gun)) x.id: x};
  final okulSonu = okulBitisi(takvim, gun), kursSonu = kursBitisi(takvim, gun);
  final birlikte = kursOkullaBirlikte(takvim, gun);
  final dersler = gununDersleri(takvim, gun);
  final out = <GunlukSoru>[];
  void ekle(String gorevId, String taban, DateTime zaman, KocSoru Function(String) kur, [DateTime? bildirim]) =>
      out.add(GunlukSoru(gorevId: gorevId, taban: taban, zaman: zaman, bildirim: bildirim?.add(Duration(minutes: _oynama(taban))), kur: kur));
  void cikis(String gorevId, String taban, DateTime son, KocSoru Function(String) kur, {bool bilinen = true}) {
    final b = bilinen ? son.add(cikisPayi + Duration(minutes: _oynama(taban) ~/ 8)) : _an(gun, programsizBildirim);
    out.add(GunlukSoru(gorevId: gorevId, taban: taban, zaman: son.add(cikisPayi), bildirim: b, ikinci: b.add(ikinciBildirim), kur: kur));
  }

  if (acik.containsKey(gorevOkul) && okulSonu != null && !kayit.okul) {
    final son = birlikte && acik.containsKey(gorevKurs) && kursSonu!.isAfter(okulSonu) ? kursSonu : okulSonu;
    cikis(gorevOkul, 'okul:$g', son, (a) => okulSorusu(a, {for (final d in dersler) if (!d.kurs || birlikte) d.ders}.toList(), sinavlar: sinavlar), bilinen: okulCikisi(takvim, gun) != null);
  }
  if (acik.containsKey(gorevKurs) && kursSonu != null && !kayit.kurs && !(birlikte && acik.containsKey(gorevOkul))) {
    cikis(gorevKurs, 'kurs:$g', kursSonu, (a) => kursSorusu(a, [for (final d in dersler) if (d.kurs) d.ders]));
  }
  if (acik.containsKey(gorevUyku) && kayit.uykuDk == null) {
    ekle(gorevUyku, 'uyku:$g', _an(gun, gorevGunBasi * 60), uykuSorusu, _an(gun, uyanmaDk(takvim, gun) ?? varsayilanUyanma).add(const Duration(minutes: 20)));
  }
  for (final x in acik.values) {
    if (x.hazir || !x.sorulur || x.sonYapilan == g || (x.tabloId != null && (kayit.tablolar.contains(x.tabloId) || !tabloAdi.containsKey(x.tabloId)))) continue;
    final (zaman, bildirim) = switch (x.an) {
      GorevAni.sabah => (_an(gun, gorevGunBasi * 60), _an(gun, uyanmaDk(takvim, gun) ?? varsayilanUyanma).add(const Duration(minutes: 35))),
      GorevAni.gun => (_an(gun, 9 * 60), _an(gun, 17 * 60 + 30)),
      GorevAni.dersSonrasi => ((okulSonu ?? _an(gun, 16 * 60)).add(const Duration(minutes: 10)), (okulSonu ?? _an(gun, 16 * 60)).add(const Duration(minutes: 40))),
      GorevAni.aksam => (_an(gun, 19 * 60), _an(gun, 20 * 60 + 30)),
    };
    final tablo = x.tabloId;
    ekle(
        x.id,
        tablo == null ? 'gorev:${x.id}:$g' : 'tablo:${x.id}:$g',
        zaman,
        (a) => KocSoru(
              olay: tablo == null ? SoruOlayi.gorev : SoruOlayi.tablo,
              anahtar: a,
              metin: x.soru.isNotEmpty ? x.soru : '${tabloAdi[tablo] ?? x.baslik}: bugünkü kaydı yazar mısın?',
            ),
        bildirim);
  }
  if (acik.containsKey(gorevBos) && !kayit.bosZaman) {
    ekle(gorevBos, 'bos:$g', _an(gun, 19 * 60), bosZamanSorusu, _an(gun, 20 * 60 + 5));
  }
  if (acik.containsKey(gorevEkran)) {
    final s = ekranSorusu('ekran:$g', ekran, uzunSuredirSorulmadi: ekranUzunSuredirSorulmadi);
    if (s != null) ekle(gorevEkran, 'ekran:$g', _an(gun, 9 * 60), (a) => a == 'ekran:$g' ? s : ekranSorusu(a, ekran, uzunSuredirSorulmadi: ekranUzunSuredirSorulmadi) ?? s);
  }
  return out;
}

/// Görevlerin [simdi]ki hâli: ekranda satır, koça kısa bölüm. [sorular]: bugünün soruları (kayıtlılar
/// çıkarılmamış hâliyle hangi görev bugün var), [notlar]: görev → kısa sonuç ("7 sa 30 dk").
List<GorevHali> gorevHalleri({
  required List<KocGorev> gorevler,
  required DateTime simdi,
  required Set<String> bugunVar,
  required Map<String, String> notlar,
  required Iterable<SorulmusSoru> gecmis,
  bool kursOkulla = false,
}) {
  final g = gunAnahtariYaz(simdi);
  final taban = {gorevUyku: 'uyku:$g', gorevOkul: 'okul:$g', gorevKurs: kursOkulla ? 'okul:$g' : 'kurs:$g', gorevBos: 'bos:$g', gorevEkran: 'ekran:$g'};
  return [
    for (final x in gorevler)
      () {
        if (x.durum == GorevDurumu.kapali) return GorevHali(x, GunHali.kapali);
        if (x.durum == GorevDurumu.bitti || (x.bitis != null && g.compareTo(x.bitis!) > 0)) return GorevHali(x, GunHali.bitti);
        if (x.bekliyor(g)) return GorevHali(x, GunHali.duraklatildi);
        if (!x.gunde(simdi)) return GorevHali(x, GunHali.yok);
        final not = notlar[x.id];
        if (not != null) return GorevHali(x, GunHali.yapildi, not);
        if (x.sonYapilan == g) return GorevHali(x, GunHali.yapildi);
        final t = taban[x.id] ?? '${x.tabloId == null ? 'gorev' : 'tablo'}:${x.id}:$g';
        final s = [for (final q in gecmis) if (q.anahtar == t || q.anahtar == '$t:2') q];
        if (s.any((q) => q.cevaplandi)) return GorevHali(x, GunHali.yapildi);
        if (s.any((q) => q.bekliyor)) return GorevHali(x, GunHali.kartta);
        if (s.length > 1) return GorevHali(x, GunHali.gecildi);
        if (x.hazir && !bugunVar.contains(x.id)) return GorevHali(x, GunHali.yok);
        return GorevHali(x, GunHali.sirada);
      }(),
  ];
}
