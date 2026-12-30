/// Önbelleğin sıcak tutulması (saf Dart).
///
/// Claude bir isteğin başını (araçlar, kurallar, seyrek bağlam, konuşma) en çok bir saat saklar ve
/// saklanan kısmı yirmide bir ücretle okur. Öğrenci gün içinde seyrek yazınca bu süre doluyor, her
/// oturumun ilk mesajı aynı başı yeniden yükletir.
/// Bunun yerine son isteğin başı süre dolmadan, cevap istemeden (`max_tokens: 0`) yeniden gönderilir:
/// okuma ücretiyle süre tazelenir (baştan yüklemenin yaklaşık yirmide biri).
///
/// Son sohbetten [sicakSonSohbet] sonra bırakılır. Telefon tazelemeyi [sicakKacanSinir] kez üst üste
/// kaçırırsa ya da Claude isteği kabul etmezse denenmez; o zaman yalnız
/// [onbellekSec]'in seçtiği kısa ömürlü önbellek kullanılır.
///
/// Varsayılan KAPALI: öğrenci açarsa çalışır. Kısa kurallarla kazancı küçüldü ama gün içinde dağınık
/// yazan öğrencide hâlâ ucuzlatır.
library;

import 'coach_model.dart';
import 'koc_istek.dart' show KocMesaj;

/// Son istekten bu kadar sonra tazelenir.
const sicakAralik = Duration(minutes: 50);

/// Bundan eski önbellek ölmüş sayılır (sunucuda bir saat; telefon saati ve yol payı düşülür).
const sicakOmur = Duration(minutes: 58);

/// Beş dakikalık önbellekte aynı pay.
const ilikOmur = Duration(minutes: 5);

/// Son sohbetten bu kadar sonra tazeleme biter: sonrası baştan yüklemekten ucuz değildir.
const sicakSonSohbet = Duration(hours: 16);

const sicakKacanSinir = 3;

/// Kaçırılınca bu kadar gün denenmez.
const sicakMola = Duration(days: 3);

/// Önbellekte duran son istek. Aynen saklanır: tek harf değişse önbellek tutmaz.
class KocSicak {
  const KocSicak({
    required this.surum,
    required this.model,
    required this.effort,
    required this.anahtar,
    required this.kanal,
    required this.mesajId,
    required this.zaman,
    required this.sohbet,
    required this.kurallar,
    required this.yavas,
    required this.turlar,
    this.pencereIlk,
    this.proje,
    this.web = false,
    this.birSaat = true,
    this.gizli = const {},
    this.paylasim = const {},
  });

  final String surum;
  final String model;
  final String effort;

  /// Sohbet, proje, gizli kayıtlar ve sağlık paylaşımı: biri değişince seyrek bağlam baştan yazılır.
  final String anahtar;
  final String kanal;
  final String mesajId;

  /// Önbelleğin son kullanıldığı an (istek gönderilirken) ve son sohbetin zamanı.
  final DateTime zaman;
  final DateTime sohbet;
  final String kurallar;
  final String? proje;
  final String yavas;

  /// Önbellek işaretine kadar olan konuşma (görselsiz).
  final List<KocTur> turlar;

  /// Olduğu gibi giden ilk mesaj: önbellek sıcakken pencere kaymaz.
  final String? pencereIlk;
  final bool web;
  final bool birSaat;
  final Set<String> gizli;
  final Set<String> paylasim;

  bool sicak(DateTime simdi) => !simdi.isBefore(zaman) && simdi.difference(zaman) < (birSaat ? sicakOmur : ilikOmur);

  KocSicak tazelendi(DateTime an) => KocSicak(
        surum: surum, model: model, effort: effort, anahtar: anahtar, kanal: kanal, mesajId: mesajId, zaman: an, sohbet: sohbet, //
        kurallar: kurallar, proje: proje, yavas: yavas, turlar: turlar, pencereIlk: pencereIlk, web: web, birSaat: birSaat, gizli: gizli, paylasim: paylasim,
      );

  Map<String, Object?> toJson() => {
        'surum': surum,
        'model': model,
        'effort': effort,
        'anahtar': anahtar,
        'kanal': kanal,
        'mesaj': mesajId,
        'zaman': zaman.millisecondsSinceEpoch,
        'sohbet': sohbet.millisecondsSinceEpoch,
        'kurallar': kurallar,
        'yavas': yavas,
        'turlar': [for (final t in turlar) {'rol': t.rol, 'metin': t.metin}],
        if (proje != null) 'proje': proje,
        if (pencereIlk != null) 'ilk': pencereIlk,
        'web': web,
        'birSaat': birSaat,
        'gizli': [...gizli],
        'paylasim': [...paylasim],
      };

  factory KocSicak.fromJson(Map<String, Object?> j) => KocSicak(
        surum: j['surum'] as String,
        model: j['model'] as String,
        effort: j['effort'] as String,
        anahtar: j['anahtar'] as String,
        kanal: j['kanal'] as String,
        mesajId: j['mesaj'] as String,
        zaman: DateTime.fromMillisecondsSinceEpoch(j['zaman'] as int),
        sohbet: DateTime.fromMillisecondsSinceEpoch(j['sohbet'] as int),
        kurallar: j['kurallar'] as String,
        yavas: j['yavas'] as String,
        turlar: [for (final t in (j['turlar'] as List).cast<Map<String, Object?>>()) KocTur(t['rol'] as String, t['metin'] as String)],
        proje: j['proje'] as String?,
        pencereIlk: j['ilk'] as String?,
        web: j['web'] == true,
        birSaat: j['birSaat'] == true,
        gizli: {...(j['gizli'] as List).cast<String>()},
        paylasim: {...(j['paylasim'] as List).cast<String>()},
      );
}

/// Tazelemenin bu telefonda çalışıp çalışmadığı.
class SicakDurum {
  const SicakDurum({this.kacan = 0, this.kacanZaman, this.ret});

  /// Üst üste kaç kez vaktinde tazelenemedi ve sonuncusu ne zamandı.
  final int kacan;
  final DateTime? kacanZaman;

  /// Claude'un tazelemeyi kabul etmediği uygulama sürümü.
  final String? ret;

  bool calisir(DateTime simdi, String surum) =>
      ret != surum && (kacan < sicakKacanSinir || kacanZaman == null || simdi.difference(kacanZaman!) >= sicakMola);

  /// Moladan sonra tek deneme hakkı verilir: yine kaçarsa yeniden mola.
  SicakDurum kacti(DateTime simdi) => SicakDurum(kacan: (kacan + 1).clamp(0, sicakKacanSinir), kacanZaman: simdi, ret: ret);
  SicakDurum tuttu() => SicakDurum(ret: ret);
  SicakDurum reddedildi(String surum) => SicakDurum(kacan: kacan, kacanZaman: kacanZaman, ret: surum);

  Map<String, Object?> toJson() => {'kacan': kacan, if (kacanZaman != null) 'zaman': kacanZaman!.millisecondsSinceEpoch, if (ret != null) 'ret': ret};

  factory SicakDurum.fromJson(Map<String, Object?> j) => SicakDurum(
        kacan: j['kacan'] as int? ?? 0,
        kacanZaman: j['zaman'] is int ? DateTime.fromMillisecondsSinceEpoch(j['zaman'] as int) : null,
        ret: j['ret'] as String?,
      );
}

/// Sıradaki tazelemenin anı; gerekmiyorsa null.
DateTime? sonrakiTazeleme(KocSicak? s, DateTime simdi) {
  if (s == null || !s.birSaat || !s.sicak(simdi)) return null;
  final t = s.zaman.add(sicakAralik);
  if (t.difference(s.sohbet) > sicakSonSohbet) return null;
  if (t.isAfter(simdi)) return t;
  // Vakti geçti ama önbellek ölmedi: ağ yoktu ya da telefon gecikti, bir dakika sonra yeniden.
  final birazdan = simdi.add(const Duration(minutes: 1));
  return birazdan.difference(s.zaman) < sicakOmur ? birazdan : null;
}

/// Sohbet uzarken kaymayan pencerenin sınırları: sıcak önbellekte eski mesaj neredeyse bedavadır,
/// pencereyi kaydırmak ise bütün konuşmayı baştan yazdırır.
const pencereSicakEnCok = 60;
const pencereSicakKarakter = 40000;

/// [ilk] kimlikli mesajdan başlayan pencere hâlâ kullanılabiliyorsa sırası; değilse null.
int? sicakPencere(List<KocMesaj> uygun, String? ilk, {required int adim}) {
  if (ilk == null) return null;
  final i = uygun.indexWhere((m) => m.id == ilk);
  if (i < 0 || i % adim != 0 || uygun.length - i > pencereSicakEnCok) return null;
  var harf = 0;
  for (final m in uygun.skip(i)) {
    harf += m.metin.length;
  }
  return harf > pencereSicakKarakter ? null : i;
}
