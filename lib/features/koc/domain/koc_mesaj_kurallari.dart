/// Koçtan gelen bildirimlerin kuralları (saf Dart). Metin telefonda şablonla hazırlanır; LLM çağrısı
/// yok. Soru SAATTEN değil OLAYDAN doğar (v10.5): çalışma saati bitti, okul çıktı, oturum bitti ve
/// cevap gelmedi, koçun koyduğu takip zamanı geldi, uzun süredir konuşulmadı. Sorulacak bir şey yoksa
/// bildirim de yoktur. Uygulama açıkken aynı sorular ekranda görünür (koc_sorular.dart).
///
/// Koçun günlük görevleri de ana bağlıdır (uyanınca, dersler bitince, akşam: koc_gunluk_sorular.dart).
///
/// Kural sırası ([kocMesajKarari]): kapalı → sus → sessiz saat → yatma gecesi bitti mi → günlük
/// tavan → art arda [ardisikSinir] cevapsız (günde tek soru). Yatma hatırlatması soru değildir: cevapsız
/// sayılmaz, tavandan ve cevapsız kuralından etkilenmez; ama sessiz saat KESİNDİR. Çıkış soruları
/// ([cikisSablonlari]) tavana ve cevapsız kuralına takılmaz.
library;

import 'koc_mesaj_ayarlari.dart';

enum MesajSablonu {
  yatma('yatma'),
  suskunluk('anlik_yok'),
  okulDonusu('okul_donusu'),
  oturumSonrasi('oturum_sonrasi'),
  calismaSonrasi('calisma_sonrasi'),
  yapilacakSonrasi('yapilacak_sonrasi'),
  takip('takip'),
  uyku('uyku'),
  kurs('kurs'),
  bosZaman('bos_zaman'),
  gorev('gorev'),
  tablo('tablo'),

  /// Uygulama kapalıyken yapılan kontrolden doğan mesaj (koc_kontrol.dart).
  kontrol('kontrol'),

  /// Günün çalışma planı (gunluk_plan.dart): soru değildir, günde bir kez.
  plan('gunluk_plan'),

  /// Cevap bekleyen sorunun yinelenmesi: tavana ve cevapsız kuralına takılmaz.
  israr('israr');

  const MesajSablonu(this.anahtar);
  final String anahtar;

  static MesajSablonu? coz(String a) => values.where((s) => s.anahtar == a).firstOrNull;
}

/// Bir bildirim kaydı (`koc_bildirimler` satırının kural için gereken kısmı).
class KocBildirimKaydi {
  const KocBildirimKaydi({required this.zaman, required this.sablon, this.durum = 'gonderildi', this.cevaplandi, this.acildi, this.metin = '', this.neden = ''});
  final DateTime zaman;
  final String sablon;
  final String metin;

  /// Olayın anahtarı (`okul:2026-12-27`): aynı olay ikinci kez bildirilmez.
  final String neden;

  /// planli | iptal | gonderildi
  final String durum;
  final DateTime? cevaplandi;
  final DateTime? acildi;

  bool get yatmaMi => sablon == MesajSablonu.yatma.anahtar;
  bool get kontrolMu => sablon == MesajSablonu.kontrol.anahtar;
  bool get iptal => durum == 'iptal';

  /// Yatma hatırlatması ve günün planı soru değildir: tavana ve cevapsız kuralına SAYILMAZ.
  bool get soruMu => !yatmaMi && sablon != MesajSablonu.plan.anahtar && sablon != MesajSablonu.israr.anahtar;
  bool get cevapsiz => soruMu && !iptal && cevaplandi == null;
}

/// Bir ana bağlı soru.
class KocOlay {
  const KocOlay(this.zaman, this.sablon, this.metin, this.anahtar);
  final DateTime zaman;
  final MesajSablonu sablon;
  final String metin;
  final String anahtar;
}

class KocMesajGirdisi {
  const KocMesajGirdisi({
    required this.simdi,
    this.ayar = const KocMesajAyarlari(),
    this.gecmis = const [],
    this.olaylar = const [],
    this.sonTemas,
  });

  /// Kararın verildiği an (aday zaman).
  final DateTime simdi;
  final KocMesajAyarlari ayar;
  final List<KocBildirimKaydi> gecmis;

  /// Önümüzdeki olaylar (sırası önemsiz).
  final List<KocOlay> olaylar;

  /// Son temas: günlük notu ya da koça mesaj; hiç yoksa null (yeni kullanıcıya "konuşmadık" denmez).
  final DateTime? sonTemas;

  KocMesajGirdisi copyWith({DateTime? simdi, List<KocBildirimKaydi>? gecmis}) =>
      KocMesajGirdisi(simdi: simdi ?? this.simdi, ayar: ayar, gecmis: gecmis ?? this.gecmis, olaylar: olaylar, sonTemas: sonTemas);
}

class KocMesajKarari {
  const KocMesajKarari.gonder(MesajSablonu this.sablon, String this.metin, this.neden);
  const KocMesajKarari.yok(this.neden)
      : sablon = null,
        metin = null;
  final MesajSablonu? sablon;
  final String? metin;

  /// Gidiyorsa olayın anahtarı; gitmiyorsa neden: kapali, sus, sessiz, yatma_sonrasi, tavan,
  /// ardisik_cevapsiz, tekrar, yakin.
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

const yatmaMetni = 'Yatma saatin geldi, yarın devam ederiz.';
String suskunlukMetni(int gun) => '$gun gündür konuşmadık; bu günlerde neler yaptın?';

/// Bu kadar konuşulmayınca bir kez sorulur.
const suskunlukSuresi = Duration(hours: 48);

/// Art arda bu kadar cevapsız sorudan sonra günde tek soruya inilir (uyku sorusu hiç gitmez). Büsbütün
/// susulmaz: öğrenci düzenli sorulmasını istedi.
const ardisikSinir = 3;

/// Kontrol mesajı ile öbür koç bildirimleri arasında en az bu kadar boşluk olur.
const kontrolArasi = Duration(minutes: 45);

/// Çıkış soruları (okul, DYK, etüt): öğrencinin asıl istediği sorular. Günlük tavan, cevapsız kuralı ve az
/// önce giden kontrol mesajı bunları kesmez; sessiz saat ve "sus" keser.
const cikisSablonlari = {MesajSablonu.okulDonusu, MesajSablonu.kurs, MesajSablonu.calismaSonrasi};

/// Sağlık verisinden türeyen şablonlar (10.4 ve öncesinin kayıtları): paylaşım kapalıyken Claude'a
/// giden isteğe girmez.
const saglikTurevSablonlari = {'uyku_kisa'};

/// Eski kayıtların sabit metinleri; bilinmeyen: null.
String? sabitSablonMetni(String sablon) => switch (sablon) {
      'yatma' => yatmaMetni,
      'uyku_kisa' => 'Dün gece kısa uyumuşsun, bugün nasılsın?',
      _ => null,
    };

/// Koçun sorularında geçmemesi gereken sözcükler (suçlama/baskı dili). Testle denetlenir.
/// Alarmın sesli sözleri ayrıdır: onları öğrenci kendisi seçer.
const yasakSozcukler = ['yine', 'hiç', 'neden yapmadın', 'tembel', 'başarısız'];

// --- Zaman yardımcıları ----------------------------------------------------------------------

int _dk(DateTime t) => t.hour * 60 + t.minute;
bool _ayniGun(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// [dk] sessiz aralıkta mı? Başlangıç bitişten büyükse gece yarısını aşar.
bool sessizMi(int dk, int basla, int bit) {
  if (basla == bit) return false;
  return basla < bit ? (dk >= basla && dk < bit) : (dk >= basla || dk < bit);
}

/// Yatma mesajının "gecesi" ne zaman biter: [zaman]'dan sonraki ilk sessiz bitiş.
DateTime _geceBitisi(DateTime zaman, int sessizBit) {
  var b = DateTime(zaman.year, zaman.month, zaman.day, sessizBit ~/ 60, sessizBit % 60);
  if (!b.isAfter(zaman)) b = DateTime(zaman.year, zaman.month, zaman.day + 1, sessizBit ~/ 60, sessizBit % 60);
  return b;
}

// --- Karar -------------------------------------------------------------------------------------

/// [g.simdi] anında [olay] bildirilmeli mi?
KocMesajKarari kocMesajKarari(KocMesajGirdisi g, KocOlay olay) {
  final a = g.ayar;
  final simdi = g.simdi;
  final yatma = olay.sablon == MesajSablonu.yatma;

  if (!a.acik) return const KocMesajKarari.yok('kapali');
  if (a.susuyor(simdi)) return const KocMesajKarari.yok('sus');
  if (sessizMi(_dk(simdi), a.sessizBasla, a.sessizBit)) return const KocMesajKarari.yok('sessiz');

  final onceki = [for (final r in g.gecmis) if (!r.iptal && !r.zaman.isAfter(simdi)) r];
  // O gecenin yatma mesajı gittiyse sabaha kadar hiçbir şey yok.
  for (final r in onceki) {
    if (r.yatmaMi && simdi.isBefore(_geceBitisi(r.zaman, a.sessizBit))) return const KocMesajKarari.yok('yatma_sonrasi');
  }
  if (yatma) return KocMesajKarari.gonder(olay.sablon, olay.metin, olay.anahtar);
  if (onceki.any((r) => r.neden == olay.anahtar)) return const KocMesajKarari.yok('tekrar');

  if (olay.sablon == MesajSablonu.plan || olay.sablon == MesajSablonu.israr || cikisSablonlari.contains(olay.sablon)) return KocMesajKarari.gonder(olay.sablon, olay.metin, olay.anahtar);

  final sorular = [for (final r in onceki) if (r.soruMu) r]..sort((x, y) => y.zaman.compareTo(x.zaman));
  if (sorular.where((r) => _ayniGun(r.zaman, simdi)).length >= a.siklik.gunlukTavan) return const KocMesajKarari.yok('tavan');
  final kontrol = olay.sablon == MesajSablonu.kontrol;
  if (sorular.any((r) => (kontrol || r.kontrolMu) && simdi.difference(r.zaman) < kontrolArasi)) return const KocMesajKarari.yok('yakin');
  // Kontrol mesajı soru değildir: cevapsız kuralını ne besler ne de ona takılır.
  final cevaplik = [for (final r in sorular) if (!r.kontrolMu) r];
  if (!kontrol && cevaplik.takeWhile((r) => r.cevapsiz).length >= ardisikSinir && (olay.sablon == MesajSablonu.uyku || _ayniGun(cevaplik.first.zaman, simdi))) {
    return const KocMesajKarari.yok('ardisik_cevapsiz');
  }
  return KocMesajKarari.gonder(olay.sablon, olay.metin, olay.anahtar);
}

/// Önümüzdeki [saat] saatte gidecek bildirimler. Planlanan soru da cevapsız sayılır: ardından
/// gelenleri kısıtlar.
List<PlanlananMesaj> kocMesajPlani(KocMesajGirdisi g, {int saat = 72}) {
  final a = g.ayar;
  if (!a.acik) return const [];
  final son = g.simdi.add(Duration(hours: saat));
  final olaylar = [
    ...g.olaylar,
    if (a.yatma != null)
      for (var i = 0; i <= saat ~/ 24 + 1; i++)
        if (DateTime(g.simdi.year, g.simdi.month, g.simdi.day + i, a.yatma! ~/ 60, a.yatma! % 60) case final t) KocOlay(t, MesajSablonu.yatma, yatmaMetni, 'yatma'),
    if (g.sonTemas != null) ...[
      if (_uygunSaat(g.sonTemas!.add(suskunlukSuresi)) case final t) KocOlay(t, MesajSablonu.suskunluk, suskunlukMetni(2), 'suskunluk:${g.sonTemas!.millisecondsSinceEpoch ~/ 1000}'),
    ],
  ].where((o) => o.zaman.isAfter(g.simdi) && !o.zaman.isAfter(son)).toList()
    ..sort((x, y) => x.zaman.compareTo(y.zaman));

  final gecmis = [...g.gecmis];
  final plan = <PlanlananMesaj>[];
  for (var o in olaylar) {
    var k = kocMesajKarari(g.copyWith(simdi: o.zaman, gecmis: gecmis), o);
    if (k.neden == 'yakin') {
      // Az önce kontrol mesajı gitti: soru düşmez, biraz sonraya kayar.
      final son = [for (final r in gecmis) if (r.kontrolMu && !r.iptal && !r.zaman.isAfter(o.zaman)) r.zaman].reduce((a, b) => a.isAfter(b) ? a : b);
      final t = son.add(kontrolArasi);
      if (!_ayniGun(t, o.zaman)) continue;
      o = KocOlay(t, o.sablon, o.metin, o.anahtar);
      k = kocMesajKarari(g.copyWith(simdi: o.zaman, gecmis: gecmis), o);
    }
    if (!k.varMi) continue;
    plan.add(PlanlananMesaj(zaman: o.zaman, sablon: k.sablon!, metin: k.metin!, neden: k.neden));
    gecmis.add(KocBildirimKaydi(zaman: o.zaman, sablon: k.sablon!.anahtar, durum: 'planli', metin: k.metin!, neden: k.neden));
  }
  return plan;
}

/// Konuşmayı açan mesaj gece ya da sabahın köründe gitmez: 16:00–21:00 arasına çekilir.
DateTime _uygunSaat(DateTime t) => t.hour < 16 ? DateTime(t.year, t.month, t.day, 16) : t.hour >= 21 ? DateTime(t.year, t.month, t.day + 1, 16) : t;

/// Sohbette uyku saati geçmişse koça eklenen bağlam; değilse null. [yatmaDk], [sessizBitDk]: gün içi dakika.
String? gecSaatBaglami(DateTime simdi, int? yatmaDk, int sessizBitDk) {
  if (yatmaDk == null) return null;
  final dk = _dk(simdi);
  final gecti = yatmaDk <= sessizBitDk ? (dk >= yatmaDk && dk < sessizBitDk) : (dk >= yatmaDk || dk < sessizBitDk);
  if (!gecti) return null;
  return 'Saat ${dkMetni(dk)}; öğrencinin yatma saati (${dkMetni(yatmaDk)}) geçti. Yanıtını bir iki cümleyle kısa kes ve yatmasını söyle.';
}
