/// Koçtan gelen mesajların kuralları (saf Dart, G4). Mesajlar YEREL ve ŞABLONLA üretilir;
/// LLM çağrısı yok. Girdi: saat, uyku, çalışma, plan, Anlık, cevap geçmişi. Çıktı: var/yok.
///
/// Kural sırası ([kocMesajKarari]): kapalı → sus → sessiz saat → yatma gecesi bitti mi →
/// günlük tavan → art arda 2 cevapsız (24 saat) → (olay: okul dönüşü, oturum sonrası, takip) →
/// bugün cevapsız var mı → yatma adayı → tetikleyiciler (deneme_foto, anlik_yok, plan_engel,
/// uyku_kisa, hedef_gecti).
///
/// Olay mesajları (v10) belirli bir ana bağlıdır: takvimdeki son dersin bitişi, oturumun bitişi,
/// koçun koyduğu takip saati. Bunlar "bugün cevapsız var" kuralına takılmaz ama sessiz saat,
/// tavan ve art arda cevapsız kurallarına uyar. Koçun amacı sohbet değil, gizli çizelgeyi ve
/// okulda işlenenleri doldurmaktır; olay mesajları bunun için sorar.
///
/// Bilinçli kararlar: yatma hatırlatması soru değildir, "cevapsız" sayılmaz, "bugün cevapsız var" ve
/// "art arda 2 cevapsız" kurallarından etkilenmez; ama sessiz saat KESİNDİR (yatma saati sessiz saate
/// düşerse hatırlatma gelmez); kapalı, "sus", günlük tavan ve "o gece zaten gitti" de onu keser.
/// Yatma varken günlük tavandan bir yer ona ayrılır (en çok 3 mesaj).
library;

import 'koc_mesaj_ayarlari.dart';

enum MesajSablonu {
  yatma('yatma'),
  anlikYok('anlik_yok'),
  planEngel('plan_engel'),
  uykuKisa('uyku_kisa'),
  hedefGecti('hedef_gecti'),
  okulDonusu('okul_donusu'),
  oturumSonrasi('oturum_sonrasi'),
  denemeFoto('deneme_foto'),
  takip('takip');

  const MesajSablonu(this.anahtar);
  final String anahtar;

  static MesajSablonu? coz(String a) => values.where((s) => s.anahtar == a).firstOrNull;
}

/// Günde en çok bu kadar mesaj (sıklıktan bağımsız sert tavan).
const kocGunlukEnCok = 3;

/// Bir bildirim kaydı (`koc_bildirimler` satırının kural için gereken kısmı).
class KocBildirimKaydi {
  const KocBildirimKaydi({required this.zaman, required this.sablon, this.durum = 'gonderildi', this.cevaplandi, this.acildi, this.metin = ''});
  final DateTime zaman;
  final String sablon;

  /// Gönderilen metin (takip sorusunun aynı gün tekrarını önlemek için).
  final String metin;

  /// planli | iptal | gonderildi
  final String durum;
  final DateTime? cevaplandi;
  final DateTime? acildi;

  bool get yatmaMi => sablon == MesajSablonu.yatma.anahtar;
  bool get iptal => durum == 'iptal';

  /// Yatma hatırlatması soru değildir: cevapsız SAYILMAZ.
  bool get cevapsiz => !yatmaMi && !iptal && cevaplandi == null;
}

class KocMesajGirdisi {
  const KocMesajGirdisi({
    required this.simdi,
    this.ayar = const KocMesajAyarlari(),
    this.gecmis = const [],
    this.sonAnlik,
    this.bugunCalismaDk = 0,
    this.planKalan = 0,
    this.dunUykuDk,
    this.gunVerisiVar = true,
    this.okulBitisleri = const [],
    this.sonOturumBitis,
    this.takipler = const [],
    this.denemeFotoEksik,
  });

  /// Takvimdeki günlerin son dersinin bitişi (önümüzdeki günler dahil).
  final List<DateTime> okulBitisleri;

  /// Son biten çalışma oturumunun bitişi.
  final DateTime? sonOturumBitis;

  /// Koçun açık takip soruları: (sorulacak zaman, soru).
  final List<(DateTime, String)> takipler;

  /// Son 3 günde yanlışı olup tek soru fotoğrafı bile kaydedilmemiş denemenin adı.
  final String? denemeFotoEksik;

  /// Kararın verildiği an (aday zaman).
  final DateTime simdi;
  final KocMesajAyarlari ayar;
  final List<KocBildirimKaydi> gecmis;

  /// Son temas: son (uyku dışı) günlük notu ya da öğrencinin koça son mesajı, hangisi yeniyse; hiç
  /// yoksa null (yeni kullanıcıya "konuşmadık" denmez).
  final DateTime? sonAnlik;
  final int bugunCalismaDk;

  /// Süren planlardaki bitmemiş görev sayısı.
  final int planKalan;

  /// Dün gece uyku süresi (dk); veri yoksa null.
  final int? dunUykuDk;

  /// false: bugünkü çalışma/plan/uyku verisi bu anın gününü kapsamaz (gelecek günler);
  /// bu durumda yalnız takvime bağlı kurallar (anlik_yok, yatma) çalışır.
  final bool gunVerisiVar;

  KocMesajGirdisi copyWith({DateTime? simdi, List<KocBildirimKaydi>? gecmis, bool? gunVerisiVar}) => KocMesajGirdisi(
        simdi: simdi ?? this.simdi,
        ayar: ayar,
        gecmis: gecmis ?? this.gecmis,
        sonAnlik: sonAnlik,
        bugunCalismaDk: bugunCalismaDk,
        planKalan: planKalan,
        dunUykuDk: dunUykuDk,
        gunVerisiVar: gunVerisiVar ?? this.gunVerisiVar,
        okulBitisleri: okulBitisleri,
        sonOturumBitis: sonOturumBitis,
        takipler: takipler,
        denemeFotoEksik: denemeFotoEksik,
      );
}

class KocMesajKarari {
  const KocMesajKarari.gonder(MesajSablonu this.sablon, String this.metin, this.neden);
  const KocMesajKarari.yok(this.neden)
      : sablon = null,
        metin = null;
  final MesajSablonu? sablon;
  final String? metin;

  /// Neden (testler ve önizleme için): kapali, sus, sessiz, yatma_sonrasi, tavan, ardisik_cevapsiz,
  /// bugun_cevapsiz, tetikleyici_yok ya da seçilen şablon.
  final String neden;
  bool get varMi => sablon != null;
}

class PlanlananMesaj {
  const PlanlananMesaj({required this.zaman, required this.sablon, required this.metin, required this.neden});
  final DateTime zaman;
  final MesajSablonu sablon;
  final String metin;
  final String neden;
}

// --- Şablonlar: tek cümle, merak eden, suçlamasız ------------------------------------------

const yatmaMetni = 'Yatma saatin geldi, yarın devam ederiz.';
const planEngelMetni = 'Bugünkü planda ne engelledi?';
const hedefGectiMetni = 'Bugünkü çalışma hedefin tamam, nasıl geçti?';

String anlikYokMetni(int gun) => '$gun gündür konuşmadık; bu günlerde neler yaptın?';

const okulDonusuMetni = 'Okul bittiyse bugün hangi derste ne işlendiğini ve not alıp almadığını yazar mısın?';
const oturumSonrasiMetni = 'Oturum nasıl geçti, yanlış yaptığın soruların fotoğrafını atar mısın?';
String denemeFotoMetni(String deneme) => '$deneme denemesindeki yanlışların fotoğrafını çekip atarsan birlikte bakarız.';

/// Olay mesajı: belirli bir ana bağlı soru (okul dönüşü, oturum sonrası, takip).
class KocOlay {
  const KocOlay(this.zaman, this.sablon, this.metin);
  final DateTime zaman;
  final MesajSablonu sablon;
  final String metin;
}

/// Okul dönüşü sorusu son dersten bu kadar sonra; oturum sorusu oturum bitince bu kadar sonra.
const okulDonusuGecikme = Duration(minutes: 20);
const oturumSonrasiGecikme = Duration(minutes: 7);

/// Girdiden olay adayları (zamanı [g.simdi]'den sonra ve [son]'dan önce olanlar).
List<KocOlay> kocOlaylari(KocMesajGirdisi g, DateTime son) {
  bool aralikta(DateTime t) => t.isAfter(g.simdi) && !t.isAfter(son);
  return [
    for (final b in g.okulBitisleri)
      if (b.add(okulDonusuGecikme) case final t when aralikta(t)) KocOlay(t, MesajSablonu.okulDonusu, okulDonusuMetni),
    if (g.sonOturumBitis?.add(oturumSonrasiGecikme) case final t? when aralikta(t)) KocOlay(t, MesajSablonu.oturumSonrasi, oturumSonrasiMetni),
    for (final (t, soru) in g.takipler)
      if (aralikta(t) && soru.trim().isNotEmpty) KocOlay(t, MesajSablonu.takip, soru.trim()),
  ]..sort((a, b) => a.zaman.compareTo(b.zaman));
}

/// SAĞLIK türevi: sayı (uyku süresi) İÇERMEZ; sohbete/isteğe de yalnız bu sabit metin girer.
const uykuKisaMetni = 'Dün gece kısa uyumuşsun, bugün nasılsın?';

/// Sağlık verisinden türeyen şablonlar: `saglik.rapora_dahil` kapalıyken Claude'a giden isteğe girmez.
const saglikTurevSablonlari = {'uyku_kisa'};

/// Şablon koduna göre sabit metin (eski kayıtlarda sayı olsa da sohbete bu yazılır); bilinmeyen: null.
String? sabitSablonMetni(String sablon) => switch (sablon) {
      'yatma' => yatmaMetni,
      'plan_engel' => planEngelMetni,
      'hedef_gecti' => hedefGectiMetni,
      'uyku_kisa' => uykuKisaMetni,
      _ => null,
    };

/// Şablonlarda geçmemesi gereken sözcükler (suçlama/baskı dili). Testle denetlenir.
const yasakSozcukler = ['yine', 'hiç', 'neden yapmadın', 'tembel', 'başarısız'];

// --- Zaman yardımcıları ----------------------------------------------------------------------

int _dk(DateTime t) => t.hour * 60 + t.minute;
bool _ayniGun(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// [dk] sessiz aralıkta mı? Başlangıç bitişten büyükse gece yarısını aşar.
bool sessizMi(int dk, int basla, int bit) {
  if (basla == bit) return false;
  return basla < bit ? (dk >= basla && dk < bit) : (dk >= basla || dk < bit);
}

/// Aday zamanlar (gün içi dakika): az 19:00; normal 13:00, 19:30; sık 10:00, 15:00, 20:00.
List<int> adayDakikalari(MesajSikligi s) => switch (s) {
      MesajSikligi.az => const [19 * 60],
      MesajSikligi.normal => const [13 * 60, 19 * 60 + 30],
      MesajSikligi.sik => const [10 * 60, 15 * 60, 20 * 60],
    };

/// Yatma mesajının "gecesi" ne zaman biter: [zaman]'dan sonraki ilk sessiz bitiş.
DateTime _geceBitisi(DateTime zaman, int sessizBit) {
  var b = DateTime(zaman.year, zaman.month, zaman.day, sessizBit ~/ 60, sessizBit % 60);
  if (!b.isAfter(zaman)) b = DateTime(zaman.year, zaman.month, zaman.day + 1, sessizBit ~/ 60, sessizBit % 60);
  return b;
}

// --- Karar -------------------------------------------------------------------------------------

/// [g.simdi] anında mesaj gönderilmeli mi? [olay] verilirse (okul dönüşü, oturum sonrası, takip)
/// kapılardan geçerse o olayın mesajı gider; "bugün cevapsız" kuralı olaya uygulanmaz.
KocMesajKarari kocMesajKarari(KocMesajGirdisi g, {KocOlay? olay}) {
  final a = g.ayar;
  final simdi = g.simdi;
  final dk = _dk(simdi);
  final yatmaAdayi = a.yatma != null && dk == a.yatma;

  if (!a.acik) return const KocMesajKarari.yok('kapali');
  if (a.susuyor(simdi)) return const KocMesajKarari.yok('sus');
  if (sessizMi(dk, a.sessizBasla, a.sessizBit)) return const KocMesajKarari.yok('sessiz');

  final onceki = [for (final r in g.gecmis) if (!r.iptal && r.zaman.isBefore(simdi)) r];

  // O gecenin yatma mesajı gittiyse sabaha kadar hiçbir şey yok (yatma tekrarı da dahil).
  for (final r in onceki) {
    if (r.yatmaMi && simdi.isBefore(_geceBitisi(r.zaman, a.sessizBit))) return const KocMesajKarari.yok('yatma_sonrasi');
  }

  // Günlük tavan: sert 3; yatma varken ona bir yer ayrılır.
  final bugun = [for (final r in onceki) if (_ayniGun(r.zaman, simdi)) r];
  final tavan = [kocGunlukEnCok, a.siklik.deger + 1].reduce((x, y) => x < y ? x : y);
  final yatmaPayi = a.yatma != null && !sessizMi(a.yatma!, a.sessizBasla, a.sessizBit) && a.yatma! > dk && !bugun.any((r) => r.yatmaMi) ? 1 : 0;
  final sinir = yatmaAdayi ? kocGunlukEnCok : tavan - yatmaPayi;
  if (bugun.length >= sinir) return const KocMesajKarari.yok('tavan');

  // Art arda 2 cevapsız mesajdan sonra son mesajdan itibaren 24 saat sus (yatma soru olmadığı için kesilmez).
  final sorular = [for (final r in onceki) if (!r.yatmaMi) r]..sort((x, y) => y.zaman.compareTo(x.zaman));
  var ardisik = 0;
  for (final r in sorular) {
    if (r.cevaplandi != null) break;
    ardisik++;
  }
  if (!yatmaAdayi && ardisik >= 2 && simdi.isBefore(sorular.first.zaman.add(const Duration(hours: 24)))) {
    return const KocMesajKarari.yok('ardisik_cevapsiz');
  }

  if (yatmaAdayi) return const KocMesajKarari.gonder(MesajSablonu.yatma, yatmaMetni, 'yatma');

  if (olay != null) {
    // Okul dönüşü günde bir kez; aynı takip sorusu aynı gün iki kez sorulmaz.
    final ayni = bugun.any((r) => r.sablon == olay.sablon.anahtar && (olay.sablon != MesajSablonu.takip || r.metin == olay.metin));
    if (olay.sablon != MesajSablonu.oturumSonrasi && ayni) return const KocMesajKarari.yok('olay_tekrar');
    return KocMesajKarari.gonder(olay.sablon, olay.metin, olay.sablon.anahtar);
  }

  // Cevapsız mesajdan sonra aynı gün tekrar sorma.
  if (bugun.any((r) => r.cevapsiz)) return const KocMesajKarari.yok('bugun_cevapsiz');

  final deneme = g.denemeFotoEksik;
  if (deneme != null && !onceki.any((r) => r.sablon == MesajSablonu.denemeFoto.anahtar && simdi.difference(r.zaman) < const Duration(hours: 72))) {
    return KocMesajKarari.gonder(MesajSablonu.denemeFoto, denemeFotoMetni(deneme), 'deneme_foto');
  }

  if (g.sonAnlik != null && simdi.difference(g.sonAnlik!) >= const Duration(hours: 48)) {
    final gun = simdi.difference(g.sonAnlik!).inHours ~/ 24;
    return KocMesajKarari.gonder(MesajSablonu.anlikYok, anlikYokMetni(gun), 'anlik_yok');
  }
  if (g.gunVerisiVar) {
    if (dk >= 17 * 60 && g.planKalan > 0 && g.bugunCalismaDk * 2 < a.gunlukHedefDk) {
      return const KocMesajKarari.gonder(MesajSablonu.planEngel, planEngelMetni, 'plan_engel');
    }
    final uyku = g.dunUykuDk;
    if (dk < 13 * 60 && uyku != null && uyku > 0 && uyku < 360) {
      return const KocMesajKarari.gonder(MesajSablonu.uykuKisa, uykuKisaMetni, 'uyku_kisa');
    }
    if (g.bugunCalismaDk >= a.gunlukHedefDk) {
      return const KocMesajKarari.gonder(MesajSablonu.hedefGecti, hedefGectiMetni, 'hedef_gecti');
    }
  }
  return const KocMesajKarari.yok('tetikleyici_yok');
}

/// Önümüzdeki [saat] saat için planlanacak mesajlar (varsayılan 48). Planlanan mesaj da
/// cevapsız sayılır: aynı gün ikinci soru ve art arda cevapsız kuralları planı kısıtlar.
List<PlanlananMesaj> kocMesajPlani(KocMesajGirdisi g, {int saat = 48}) {
  if (!g.ayar.acik) return const [];
  final son = g.simdi.add(Duration(hours: saat));
  final dakikalar = {...adayDakikalari(g.ayar.siklik), if (g.ayar.yatma != null) g.ayar.yatma!};
  final adaylar = <DateTime>[
    for (var gun = 0; gun <= (saat ~/ 24) + 1; gun++)
      for (final dk in dakikalar)
        if (DateTime(g.simdi.year, g.simdi.month, g.simdi.day + gun, dk ~/ 60, dk % 60) case final t when t.isAfter(g.simdi) && !t.isAfter(son)) t,
  ]..sort();

  // Olay adayları da aynı zaman çizgisine girer: önce gelen sonrakini (tavan, cevapsız) kısıtlar.
  final hepsi = <(DateTime, KocOlay?)>[
    for (final t in adaylar) (t, null),
    for (final o in kocOlaylari(g, son)) (o.zaman, o),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  final gecmis = [...g.gecmis];
  final plan = <PlanlananMesaj>[];
  for (final (t, olay) in hepsi) {
    final k = kocMesajKarari(g.copyWith(simdi: t, gecmis: gecmis, gunVerisiVar: _ayniGun(t, g.simdi)), olay: olay);
    if (!k.varMi) continue;
    plan.add(PlanlananMesaj(zaman: t, sablon: k.sablon!, metin: k.metin!, neden: k.neden));
    gecmis.add(KocBildirimKaydi(zaman: t, sablon: k.sablon!.anahtar, durum: 'planli', metin: k.metin!));
  }
  return plan;
}

/// Sohbette uyku saati geçmişse koça eklenen bağlam; değilse null. [yatmaDk], [sessizBitDk]: gün içi dakika.
String? gecSaatBaglami(DateTime simdi, int? yatmaDk, int sessizBitDk) {
  if (yatmaDk == null) return null;
  final dk = _dk(simdi);
  final gecti = yatmaDk <= sessizBitDk ? (dk >= yatmaDk && dk < sessizBitDk) : (dk >= yatmaDk || dk < sessizBitDk);
  if (!gecti) return null;
  return 'Saat ${dkMetni(dk)}; öğrencinin yatma saati (${dkMetni(yatmaDk)}) geçti. Yanıtını bir iki cümleyle kısa kes ve yatmasını söyle.';
}
