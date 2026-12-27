/// Sesli alarmlar (saf Dart). Uygulama ya da koç alarmı HAZIRLAR ([AlarmDurumu.bekliyor]); öğrenci
/// küçük Evet/Hayır'a basmadan çalmaz. Evet açar, Hayır siler; ikisi de telefonda olur, Claude'a
/// istek gitmez.
library;

import 'dart:convert';

import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';

enum AlarmDurumu {
  bekliyor('bekliyor'),
  acik('acik'),
  kapali('kapali');

  const AlarmDurumu(this.anahtar);
  final String anahtar;
  static AlarmDurumu coz(String? a) => values.where((d) => d.anahtar == a).firstOrNull ?? AlarmDurumu.kapali;
}

/// Hazır sesler. Kayıtlar bu depoda üretildi (docs/SESLER.md); [okuma] telefonun kendi Türkçe
/// sesiyle çalışma adını okur.
enum AlarmSesi {
  okuma('okuma', 'Telefonun sesi: ne çalışacağını okur'),
  otur('kocum_robot_otur', 'Robot: "Otur, çalış!"'),
  tembel('kocum_robot_tembel', 'Robot: "Tembel, kalk çalış!"'),
  besDk('kocum_robot_besdk', 'Robot: "Beş dakika kaldı"'),
  telefon('kocum_robot_telefon', 'Robot: "Telefonu bırak"'),
  dijital('kocum_dijital', 'Dijital saat'),
  zil('kocum_zil', 'Okul zili'),
  gong('kocum_gong', 'Gong (yumuşak)'),
  duduk('kocum_duduk', 'Antrenör düdüğü'),
  yukselen('kocum_yukselen', 'Yükselen ton'),
  sistem('sistem', 'Telefonun alarm sesi');

  const AlarmSesi(this.anahtar, this.ad);
  final String anahtar;
  final String ad;
  static AlarmSesi coz(String? a, [AlarmSesi yok = AlarmSesi.otur]) => values.where((s) => s.anahtar == a).firstOrNull ?? yok;
}

/// Alarmın sesi ve hatırlatma bildirimlerinin saati (`app_meta` `alarm.ayar`, cihaza özel).
class AlarmAyarlari {
  const AlarmAyarlari({
    this.ses = AlarmSesi.otur,
    this.titresim = true,
    this.sesli = true,
    this.sessizdeCal = false,
    this.onceDk = 5,
    this.sureSn = 45,
    this.susBitis,
    this.hatirlat = true,
    this.odevDk = 18 * 60,
  });
  final AlarmSesi ses;
  final bool titresim;

  /// Kapalıyken alarm yalnız titrer.
  final bool sesli;

  /// Telefon sessizdeyken de ses çıkar.
  final bool sessizdeCal;

  /// Çalışma saatinden kaç dakika önce.
  final int onceDk;

  /// Kapatılmazsa bu kadar sonra kendiliğinden susar.
  final int sureSn;

  /// Bütün alarmlar bu ana kadar susar.
  final DateTime? susBitis;

  /// Alarmı olmayan çalışma saatinden [onceDk] önce bildirim.
  final bool hatirlat;

  /// Ödev ve görev hatırlatmalarının günlük saati (gün içi dakika).
  final int odevDk;

  bool susuyor(DateTime t) => susBitis != null && t.isBefore(susBitis!);

  AlarmAyarlari copyWith({AlarmSesi? ses, bool? titresim, bool? sesli, bool? sessizdeCal, int? onceDk, int? sureSn, DateTime? Function()? susBitis, bool? hatirlat, int? odevDk}) => AlarmAyarlari(
        ses: ses ?? this.ses,
        titresim: titresim ?? this.titresim,
        sesli: sesli ?? this.sesli,
        sessizdeCal: sessizdeCal ?? this.sessizdeCal,
        onceDk: onceDk ?? this.onceDk,
        sureSn: sureSn ?? this.sureSn,
        susBitis: susBitis == null ? this.susBitis : susBitis(),
        hatirlat: hatirlat ?? this.hatirlat,
        odevDk: odevDk ?? this.odevDk,
      );

  String toJson() => jsonEncode({
        'ses': ses.anahtar,
        'titresim': titresim,
        'sesli': sesli,
        'sessizde': sessizdeCal,
        'once': onceDk,
        'sure': sureSn,
        'hatirlat': hatirlat,
        'odev': odevDk,
        if (susBitis != null) 'sus': susBitis!.millisecondsSinceEpoch,
      });

  static AlarmAyarlari ayristir(String? s) {
    const d = AlarmAyarlari();
    if (s == null) return d;
    try {
      final j = jsonDecode(s);
      if (j is! Map) return d;
      int say(Object? v, int yok, int enAz, int enCok) => v is num ? v.toInt().clamp(enAz, enCok) : yok;
      return AlarmAyarlari(
        ses: AlarmSesi.coz(j['ses'] as String?),
        titresim: j['titresim'] != false,
        sesli: j['sesli'] != false,
        sessizdeCal: j['sessizde'] == true,
        onceDk: say(j['once'], d.onceDk, 0, 60),
        sureSn: say(j['sure'], d.sureSn, 10, 120),
        susBitis: j['sus'] is num ? DateTime.fromMillisecondsSinceEpoch((j['sus'] as num).toInt()) : null,
        hatirlat: j['hatirlat'] != false,
        odevDk: say(j['odev'], d.odevDk, 0, 1439),
      );
    } catch (_) {
      return d;
    }
  }
}

class Alarm {
  const Alarm({required this.id, this.anahtar, this.zaman, this.gunler = 0, this.dk = 0, this.metin = '', this.ses, this.durum = AlarmDurumu.bekliyor, this.kaynak = 'ben'});
  final String id;

  /// `etut:<takvimId>` | `plan:<planId>` | null (kendi saati var).
  final String? anahtar;
  final DateTime? zaman;
  final int gunler;
  final int dk;
  final String metin;
  final AlarmSesi? ses;
  final AlarmDurumu durum;
  final String kaynak;
}

/// Kurulacak tek bir çalış.
class AlarmCalisi {
  const AlarmCalisi({required this.zaman, required this.alarmId, required this.baslik, required this.metin, required this.ses, this.bas});
  final DateTime zaman;
  final String alarmId;
  final String baslik;
  final String metin;
  final AlarmSesi ses;

  /// Çalışma saatinin başlangıcı: o ana kadar oturum başladıysa alarm çalmaz.
  final DateTime? bas;
}

/// Bir çalışma saatinin alarm anahtarı: etütte haftalık (her gün için aynı), tek çalışmada kendisi.
String alarmAnahtari(CalismaSaati c) => c.takvimId == null ? 'plan:${c.plan!.id}' : 'etut:${c.takvimId}';

/// [simdi]den başlayarak [gun] günün çalışları. Yalnız [AlarmDurumu.acik] olanlar; sonucu yazılmış
/// çalışma saati çalmaz.
List<AlarmCalisi> alarmCalislari({
  required Iterable<Alarm> alarmlar,
  required Iterable<TakvimKalemi> takvim,
  required Iterable<OturumPlani> planlar,
  required DateTime simdi,
  required AlarmAyarlari ayar,
  int gun = 14,
}) {
  final acik = [for (final a in alarmlar) if (a.durum == AlarmDurumu.acik) a];
  if (acik.isEmpty) return const [];
  final saatler = calismaSaatleri(takvim, planlar, DateTime(simdi.year, simdi.month, simdi.day), gunSayisi: gun);
  final out = <AlarmCalisi>[];
  void ekle(AlarmCalisi c) {
    if (c.zaman.isAfter(simdi) && !ayar.susuyor(c.zaman)) out.add(c);
  }

  for (final a in acik) {
    final ses = a.ses ?? ayar.ses;
    if (a.anahtar case final anahtar?) {
      for (final c in saatler) {
        if (alarmAnahtari(c) != anahtar || c.durum != PlanDurumu.planli) continue;
        ekle(AlarmCalisi(
          zaman: c.bas.subtract(Duration(minutes: ayar.onceDk)),
          alarmId: a.id,
          baslik: ayar.onceDk == 0 ? '${c.baslik} başlıyor' : '${ayar.onceDk} dakika sonra: ${c.baslik}',
          metin: c.ne.isEmpty ? 'Ne çalışacağına karar ver ve otur.' : c.ne,
          ses: ses,
          bas: c.bas,
        ));
      }
    } else if (a.zaman != null) {
      ekle(AlarmCalisi(zaman: a.zaman!, alarmId: a.id, baslik: 'Alarm', metin: a.metin.isEmpty ? 'Kurduğun alarm.' : a.metin, ses: ses));
    } else {
      for (var i = 0; i < gun; i++) {
        final g = DateTime(simdi.year, simdi.month, simdi.day + i, a.dk ~/ 60, a.dk % 60);
        if (a.gunler & (1 << (g.weekday - 1)) == 0) continue;
        ekle(AlarmCalisi(zaman: g, alarmId: a.id, baslik: 'Alarm', metin: a.metin.isEmpty ? 'Kurduğun alarm.' : a.metin, ses: ses));
      }
    }
  }
  // Aynı dakikaya düşenler tek kez çalar.
  final gorulen = <int>{};
  return (out..sort((x, y) => x.zaman.compareTo(y.zaman))).where((c) => gorulen.add(c.zaman.millisecondsSinceEpoch ~/ 60000)).toList();
}

/// Çalışma saatinden önceki bildirimler: (zaman, başlık, metin). Alarmı açık olan saat hariç
/// (alarm zaten bildirim gösterir).
List<(DateTime, String, String)> calismaHatirlatmalari({required Iterable<CalismaSaati> saatler, required Iterable<Alarm> alarmlar, required DateTime simdi, required AlarmAyarlari ayar}) {
  if (!ayar.hatirlat) return const [];
  final alarmli = {for (final a in alarmlar) if (a.durum == AlarmDurumu.acik && a.anahtar != null) a.anahtar!};
  return [
    for (final c in saatler)
      if (c.durum == PlanDurumu.planli && (ayar.susuyor(c.bas) || !alarmli.contains(alarmAnahtari(c))))
        if (c.bas.subtract(Duration(minutes: ayar.onceDk)) case final t when t.isAfter(simdi))
          (t, ayar.onceDk == 0 ? '${c.baslik} başlıyor' : '${ayar.onceDk} dakika sonra: ${c.baslik}', c.ne.isEmpty ? 'Bu saatte ne çalışacağın yazılı değil. Koça söyle ya da takvimden yaz.' : c.ne),
  ];
}

/// Alarmı olmayan çalışma saatlerinin anahtarları (hazırlanacaklar). [hayir]: öğrencinin Hayır
/// dediği anahtarlar; onlar bir daha hazırlanmaz.
Set<String> alarmsizSaatler(Iterable<CalismaSaati> saatler, Iterable<Alarm> alarmlar, Set<String> hayir, DateTime simdi) {
  final var1 = {for (final a in alarmlar) if (a.anahtar != null) a.anahtar!};
  return {
    for (final c in saatler)
      if (c.bas.isAfter(simdi) && c.durum == PlanDurumu.planli && !var1.contains(alarmAnahtari(c)) && !hayir.contains(alarmAnahtari(c))) alarmAnahtari(c),
  };
}

/// Alarmın saati ve günleri, okunur biçimde ("Pzt, Çar 19:00 Akşam etüdü"). Saati kalmamışsa null.
String? alarmMetni(Alarm a, Iterable<TakvimKalemi> takvim, Iterable<OturumPlani> planlar) {
  String gunSaat(String gun, int dk) => '${gun.substring(8)}.${gun.substring(5, 7)} ${saatMetni(dk)}';
  final k = a.anahtar;
  if (k == null) {
    final z = a.zaman;
    final ne = a.metin.isEmpty ? '' : ' ${a.metin}';
    return z != null ? '${gunSaat(gunAnahtariYaz(z), z.hour * 60 + z.minute)}$ne' : '${gunlerMetni(a.gunler)} ${saatMetni(a.dk)}$ne';
  }
  if (k.startsWith('etut:')) {
    final t = takvim.where((x) => x.id == k.substring(5)).firstOrNull;
    return t == null ? null : '${gunlerMetni(t.gunler)} ${saatMetni(t.baslangicDk)} ${t.baslik}';
  }
  final p = planlar.where((x) => x.id == k.substring(5)).firstOrNull;
  return p == null ? null : '${gunSaat(p.gun, p.baslangicDk)}${p.ne.isEmpty ? '' : ' ${p.ne}'}';
}
