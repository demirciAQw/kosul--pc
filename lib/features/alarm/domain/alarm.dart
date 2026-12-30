/// Alarmlar (saf Dart). Uygulamanın ya da koçun KENDİ önerdiği alarm hazırlanır ([AlarmDurumu.bekliyor]);
/// öğrenci küçük Evet/Hayır'a basmadan çalmaz. Öğrencinin "kur" dediği alarm hemen açılır. Evet açar, Hayır siler; ikisi de telefonda olur, Claude'a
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

enum AlarmTuru {
  ders('ders', 'Ders alarmı'),
  uyanma('uyanma', 'Uyanma alarmı'),
  diger('diger', 'Alarm');

  const AlarmTuru(this.anahtar, this.ad);
  final String anahtar;
  final String ad;
  static AlarmTuru coz(String? a) => values.where((t) => t.anahtar == a).firstOrNull ?? AlarmTuru.diger;
}

/// Alarm sesi bir metin anahtarıdır: [sesYok] (varsayılan: yalnız titreşim ve flaş), [dosyaOnEki] +
/// medya yolu (öğrencinin kendi dosyası) ya da bir [AlarmSesi] anahtarı.
const sesYok = 'yok';
const dosyaOnEki = 'dosya:';

/// Hazır sesler (kendiliğinden hiçbiri seçili gelmez). Kayıtlar bu depoda üretildi (docs/SESLER.md);
/// [okuma] telefonun kendi Türkçe sesiyle çalışma adını okur.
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
  static AlarmSesi? coz(String? a) => values.where((s) => s.anahtar == a).firstOrNull;
}

/// Bilinmeyen anahtar sessiz sayılır.
String sesCoz(Object? a) => a is String && (a.startsWith(dosyaOnEki) || AlarmSesi.coz(a) != null) ? a : sesYok;

/// Öğrencinin eklediği ses dosyası: medya köküne göre yol ve özgün adı.
typedef AlarmSesDosyasi = ({String yol, String ad});

String sesAdi(String ses, List<AlarmSesDosyasi> dosyalar) {
  if (ses.startsWith(dosyaOnEki)) {
    final y = ses.substring(dosyaOnEki.length);
    return dosyalar.where((d) => d.yol == y).firstOrNull?.ad ?? 'Dosya bulunamadı';
  }
  return AlarmSesi.coz(ses)?.ad ?? 'Ses yok: titrer, flaş yakar';
}

/// Uyanma alarmı bu kadar, öbürleri [AlarmAyarlari.sureSn] kadar sürer.
const uyanmaSureSn = 300;

/// Varsayılan uyanma alarmının satır kimliği: silinmez, yalnız kapatılır. Sesi, kendi sesi olmayan
/// öbür uyanma alarmlarının da sesidir.
const uyanmaAlarmId = 'alarm-uyanma';

/// Alarmların nasıl çalacağı ve hatırlatma bildirimlerinin saati (`app_meta` `alarm.ayar`, cihaza özel).
class AlarmAyarlari {
  const AlarmAyarlari({
    this.dersAcik = true,
    this.ses = sesYok,
    this.titresim = true,
    this.flas = true,
    this.sessizdeCal = false,
    this.onceDk = 5,
    this.sureSn = 45,
    this.susBitis,
    this.hatirlat = true,
    this.odevDk = 18 * 60,
  });

  /// Ders alarmı: kapalıyken çalışma saatleri için alarm hazırlanmaz ve çalmaz, yalnız bildirim gelir.
  final bool dersAcik;

  /// Ders alarmının (ve kendi sesi olmayan öbür alarmların) sesi.
  final String ses;
  final bool titresim;

  /// Kamera flaşı yanıp söner.
  final bool flas;

  /// Telefon sessizdeyken de ses çıkar. Uyanma alarmının seçilmiş sesi buna bakmadan çalar.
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

  AlarmAyarlari copyWith({bool? dersAcik, String? ses, bool? titresim, bool? flas, bool? sessizdeCal, int? onceDk, int? sureSn, DateTime? Function()? susBitis, bool? hatirlat, int? odevDk}) => AlarmAyarlari(
        dersAcik: dersAcik ?? this.dersAcik,
        ses: ses ?? this.ses,
        titresim: titresim ?? this.titresim,
        flas: flas ?? this.flas,
        sessizdeCal: sessizdeCal ?? this.sessizdeCal,
        onceDk: onceDk ?? this.onceDk,
        sureSn: sureSn ?? this.sureSn,
        susBitis: susBitis == null ? this.susBitis : susBitis(),
        hatirlat: hatirlat ?? this.hatirlat,
        odevDk: odevDk ?? this.odevDk,
      );

  /// 2: ses seçilmeden sessizdir. 1 (10.5) "Otur, çalış"ı kendiliğinden seçiyordu: yalnız o taşınmaz,
  /// öğrencinin seçtiği başka ses kalır.
  static const _surum = 2;

  String toJson() => jsonEncode({
        'v': _surum,
        'ders': dersAcik,
        'ses': ses,
        'titresim': titresim,
        'flas': flas,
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
        dersAcik: j['ders'] != false,
        ses: j['v'] == _surum || (j['ses'] != AlarmSesi.otur.anahtar && j['sesli'] != false) ? sesCoz(j['ses']) : sesYok,
        titresim: j['titresim'] != false,
        flas: j['flas'] != false,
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
  const Alarm({
    required this.id,
    this.anahtar,
    this.zaman,
    this.gunler = 0,
    this.dk = 0,
    this.metin = '',
    this.ses,
    this.durum = AlarmDurumu.bekliyor,
    this.kaynak = 'ben',
    AlarmTuru tur = AlarmTuru.diger,
  }) : tur = anahtar != null ? AlarmTuru.ders : tur;
  final String id;

  /// `etut:<takvimId>` | `plan:<planId>` | null (kendi saati var).
  final String? anahtar;
  final DateTime? zaman;
  final int gunler;
  final int dk;
  final String metin;

  /// Kendi sesi; null: türünün sesi ([alarmSesi]).
  final String? ses;
  final AlarmDurumu durum;
  final String kaynak;

  /// Çalışma saatine bağlı alarm hep ders alarmıdır.
  final AlarmTuru tur;
}

/// Alarmın çalacağı ses: kendi sesi, yoksa uyanma alarmında varsayılan uyanma alarmının, öbürlerinde
/// ders alarmının sesi.
String alarmSesi(Alarm a, Iterable<Alarm> hepsi, AlarmAyarlari ayar) =>
    a.ses ?? (a.tur == AlarmTuru.uyanma ? hepsi.where((x) => x.id == uyanmaAlarmId).firstOrNull?.ses ?? sesYok : ayar.ses);

/// Kurulacak tek bir çalış.
class AlarmCalisi {
  const AlarmCalisi({required this.zaman, required this.alarmId, required this.baslik, required this.metin, required this.ses, this.bas, this.tur = AlarmTuru.ders, this.sureSn = 45});
  final DateTime zaman;
  final String alarmId;
  final String baslik;
  final String metin;
  final String ses;

  /// Çalışma saatinin başlangıcı: o ana kadar oturum başladıysa alarm çalmaz.
  final DateTime? bas;
  final AlarmTuru tur;
  final int sureSn;

  AlarmCalisi sesle(String s) => AlarmCalisi(zaman: zaman, alarmId: alarmId, baslik: baslik, metin: metin, ses: s, bas: bas, tur: tur, sureSn: sureSn);

  /// Aynı dakikadaki öbür alarmla tek çalış olur: sesi yoksa onunkini alır.
  AlarmCalisi birlestir(AlarmCalisi o) => ses == sesYok ? sesle(o.ses) : this;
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
  final hepsi = alarmlar.toList();
  final acik = [for (final a in hepsi) if (a.durum == AlarmDurumu.acik && (a.anahtar == null || ayar.dersAcik)) a];
  if (acik.isEmpty) return const [];
  final saatler = calismaSaatleri(takvim, planlar, DateTime(simdi.year, simdi.month, simdi.day), gunSayisi: gun);
  final out = <AlarmCalisi>[];
  void ekle(AlarmCalisi c) {
    if (c.zaman.isAfter(simdi) && !ayar.susuyor(c.zaman)) out.add(c);
  }

  for (final a in acik) {
    final ses = alarmSesi(a, hepsi, ayar);
    AlarmCalisi kendi(DateTime t) => AlarmCalisi(
          zaman: t,
          alarmId: a.id,
          baslik: a.tur.ad,
          metin: a.metin.isEmpty ? saatMetni(t.hour * 60 + t.minute) : a.metin,
          ses: ses,
          tur: a.tur,
          sureSn: a.tur == AlarmTuru.uyanma ? uyanmaSureSn : ayar.sureSn,
        );
    if (a.anahtar case final anahtar?) {
      for (final c in saatler) {
        if (alarmAnahtari(c) != anahtar || c.durum != PlanDurumu.planli) continue;
        ekle(AlarmCalisi(
          // Ders ya da DYK sürerken çalmaz: ders bitince çalar.
          zaman: _dersSonrasi(takvim, c.bas.subtract(Duration(minutes: ayar.onceDk)), c.bas),
          alarmId: a.id,
          baslik: ayar.onceDk == 0 ? '${c.baslik} başlıyor' : '${ayar.onceDk} dakika sonra: ${c.baslik}',
          metin: c.ne.isEmpty ? 'Ne çalışacağına karar ver ve otur.' : c.ne,
          ses: ses,
          bas: c.bas,
          sureSn: ayar.sureSn,
        ));
      }
    } else if (a.zaman != null) {
      ekle(kendi(a.zaman!));
    } else {
      for (var i = 0; i < gun; i++) {
        final g = DateTime(simdi.year, simdi.month, simdi.day + i, a.dk ~/ 60, a.dk % 60);
        if (a.gunler & (1 << (g.weekday - 1)) == 0) continue;
        ekle(kendi(g));
      }
    }
  }
  // Aynı dakikaya düşenler tek kez çalar. Uyanma alarmı ve oturum sürerken susmayan alarm (saati
  // çalışma saatine bağlı olmayan) kazanır; kazananın sesi yoksa öbürününkiyle çalar.
  int oncelik(AlarmCalisi c) => c.tur == AlarmTuru.uyanma ? 0 : c.bas == null ? 1 : 2;
  int dakika(AlarmCalisi c) => c.zaman.millisecondsSinceEpoch ~/ 60000;
  out.sort((x, y) {
    final z = dakika(x).compareTo(dakika(y));
    return z != 0 ? z : oncelik(x).compareTo(oncelik(y));
  });
  final tek = <AlarmCalisi>[];
  for (final c in out) {
    if (tek.isNotEmpty && dakika(tek.last) == dakika(c)) {
      tek.last = tek.last.birlestir(c);
    } else {
      tek.add(c);
    }
  }
  return tek;
}

/// [t] ders ya da DYK içindeyse o dersin bitişi (en geç [enGec]).
DateTime _dersSonrasi(Iterable<TakvimKalemi> takvim, DateTime t, DateTime enGec) {
  var z = t;
  while (z.isBefore(enGec) && dersteMi(takvim, z)) {
    z = z.add(const Duration(minutes: 1));
  }
  return z;
}

/// Çalışma saatinden önceki bildirimler: (zaman, başlık, metin). Alarmı açık olan saat hariç
/// (alarm zaten bildirim gösterir).
List<(DateTime, String, String)> calismaHatirlatmalari({required Iterable<CalismaSaati> saatler, required Iterable<Alarm> alarmlar, required DateTime simdi, required AlarmAyarlari ayar, Iterable<TakvimKalemi> takvim = const []}) {
  if (!ayar.hatirlat) return const [];
  final alarmli = {if (ayar.dersAcik) for (final a in alarmlar) if (a.durum == AlarmDurumu.acik && a.anahtar != null) a.anahtar!};
  return [
    for (final c in saatler)
      if (c.durum == PlanDurumu.planli && (ayar.susuyor(c.bas) || !alarmli.contains(alarmAnahtari(c))))
        if (_dersSonrasi(takvim, c.bas.subtract(Duration(minutes: ayar.onceDk)), c.bas) case final t when t.isAfter(simdi) && !dersteMi(takvim, t))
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
    final ne = a.metin.isNotEmpty ? ' ${a.metin}' : (a.tur == AlarmTuru.uyanma ? ' uyanma' : '');
    return z != null ? '${gunSaat(gunAnahtariYaz(z), z.hour * 60 + z.minute)}$ne' : '${gunlerMetni(a.gunler)} ${saatMetni(a.dk)}$ne';
  }
  if (k.startsWith('etut:')) {
    final t = takvim.where((x) => x.id == k.substring(5)).firstOrNull;
    return t == null ? null : '${gunlerMetni(t.gunler)} ${saatMetni(t.baslangicDk)} ${t.baslik}';
  }
  final p = planlar.where((x) => x.id == k.substring(5)).firstOrNull;
  return p == null ? null : '${gunSaat(p.gun, p.baslangicDk)}${p.ne.isEmpty ? '' : ' ${p.ne}'}';
}
