/// Koçun görevleri (saf Dart): düzenli olarak öğrenmesi gerekenler. Asıl işi öğrenciyi tanımaktır.
///
/// "Her gün" ile "sabit saat olmasın" birlikte şöyle yaşar: görevin SAATİ yoktur, ANI vardır
/// ([GorevAni]). Soru o andan sonra uygulama ilk açıldığında gelir; açılmazsa günde birkaç bildirim
/// hatırlatır. Cevaplanan bir daha sorulmaz, geçilen o gün en çok bir kez daha sorulur.
///
/// Soruları telefon yazar, cevapların çoğunu da telefon kaydeder (Claude'a istek gitmez).
library;

import '../../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;
import '../../takvim/domain/takvim.dart' show gunlerMetni, herGun;

enum GorevAni {
  sabah('sabah', 'Sabah'),
  dersSonrasi('ders_sonrasi', 'Dersten sonra'),
  aksam('aksam', 'Akşam'),
  gun('gun', 'Gün içinde');

  const GorevAni(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static GorevAni? coz(Object? a) => values.where((x) => x.anahtar == a).firstOrNull;
}

enum GorevDurumu {
  acik('acik'),
  kapali('kapali'),
  bitti('bitti');

  const GorevDurumu(this.anahtar);
  final String anahtar;

  static GorevDurumu? coz(Object? a) => values.where((x) => x.anahtar == a).firstOrNull;
}

const gorevUyku = 'gorev-uyku',
    gorevOkul = 'gorev-okul',
    gorevKurs = 'gorev-kurs',
    gorevEtut = 'gorev-etut',
    gorevBos = 'gorev-bos',
    gorevEkran = 'gorev-ekran',
    gorevMerak = 'gorev-merak';

/// Koçun kendi açabildiği en çok açık görev: sorular yağmasın.
const enCokKocGorevi = 8;

class KocGorev {
  const KocGorev({
    required this.id,
    required this.baslik,
    this.aciklama = '',
    this.soru = '',
    this.an = GorevAni.gun,
    this.gunler = herGun,
    this.durum = GorevDurumu.acik,
    this.kaynak = 'koc',
    this.tabloId,
    this.bitis,
    this.beklet,
    this.sonYapilan,
  });
  final String id;
  final String baslik;

  /// Hazır görevde ekranda görünen açıklama.
  final String aciklama;
  final String soru;
  final GorevAni an;
  final int gunler;
  final GorevDurumu durum;
  final String kaynak;
  final String? tabloId;

  /// YYYY-AA-GG.
  final String? bitis;
  final String? beklet;
  final String? sonYapilan;

  bool get hazir => id.startsWith('gorev-');

  /// Telefon mu soruyor, yoksa koçun kendi işi mi.
  bool get sorulur => hazir || soru.isNotEmpty || tabloId != null;

  bool bekliyor(String gun) => beklet != null && gun.compareTo(beklet!) <= 0;

  /// O gün geçerli mi (açık, günü uyuyor, süresi dolmamış, duraklatılmamış).
  bool gunde(DateTime t) {
    final g = gunAnahtariYaz(t);
    return durum == GorevDurumu.acik && gunler & (1 << (t.weekday - 1)) != 0 && (bitis == null || g.compareTo(bitis!) <= 0) && !bekliyor(g);
  }

  String get zamanMetni => '${gunlerMetni(gunler)}, ${an.ad.toLowerCase()}';
}

const hazirGorevler = [
  KocGorev(id: gorevUyku, baslik: 'Kaç saat uyuduğunu sormak', aciklama: 'Uyku tablosuna sayı olarak yazar', an: GorevAni.sabah, kaynak: 'uygulama', tabloId: 'uyku'),
  KocGorev(id: gorevOkul, baslik: 'Okulda ne işlendiğini sormak', aciklama: 'Ders programına göre ders ders; boş geçen dersi ve ödevi de', an: GorevAni.dersSonrasi, kaynak: 'uygulama', tabloId: 'okul'),
  KocGorev(id: gorevKurs, baslik: 'DYK\'da ne işlendiğini sormak', aciklama: 'DYK ya da kurs olan günlerde', an: GorevAni.dersSonrasi, kaynak: 'uygulama', tabloId: 'dyk_etut'),
  KocGorev(id: gorevEtut, baslik: 'Etütte ne yaptığını sormak', aciklama: 'Çalışma saati bitince', an: GorevAni.gun, kaynak: 'uygulama', tabloId: 'dyk_etut'),
  KocGorev(id: gorevBos, baslik: 'Boş zamanını neye harcadığını sormak', aciklama: 'Telefonun ölçümüyle yan yana yazar', an: GorevAni.aksam, kaynak: 'uygulama', tabloId: 'bos_zaman'),
  KocGorev(id: gorevEkran, baslik: 'Ekran süresine bakmak', aciklama: 'Her gün bakar, göze çarpan bir şey varsa sorar', kaynak: 'uygulama'),
  KocGorev(id: gorevMerak, baslik: 'Merak ettiğini sormak', aciklama: 'Seni tanımak için günde bir iki küçük soru', kaynak: 'uygulama'),
];

/// Hazır görevler (öğrencinin değiştirdiği hâliyle) ve ardından açılan görevler.
List<KocGorev> gorevleriBirlestir(Iterable<KocGorev> kayitli) {
  final k = {for (final g in kayitli) g.id: g};
  return [
    for (final h in hazirGorevler)
      if (k[h.id] case final d?)
        KocGorev(id: h.id, baslik: h.baslik, aciklama: h.aciklama, an: h.an, gunler: d.gunler, durum: d.durum, kaynak: h.kaynak, tabloId: h.tabloId, beklet: d.beklet)
      else
        h,
    for (final g in kayitli) if (!g.hazir) g,
  ];
}

/// Görevin bugünkü hâli.
enum GunHali {
  yapildi('yapıldı'),
  kartta('cevabını bekliyor'),
  sirada('sırası gelecek'),
  gecildi('bugün geçildi'),
  yok('bugün yok'),
  duraklatildi('duraklatıldı'),
  kapali('kapalı'),
  bitti('bitti');

  const GunHali(this.ad);
  final String ad;
}

class GorevHali {
  const GorevHali(this.gorev, this.hal, [this.not = '']);
  final KocGorev gorev;
  final GunHali hal;

  /// Kısa sonuç ("7 sa 30 dk").
  final String not;
}

/// Gece bu saatten önce gün daha başlamadı: önceki günün görevleri sorulmaz, yenisi de.
const gorevGunBasi = 5;

/// [an] geldi mi. [dersBitisi]: o günün dersinin bitişi (yoksa null).
bool gorevAniGeldi(GorevAni an, DateTime simdi, {DateTime? dersBitisi}) =>
    simdi.hour >= gorevGunBasi &&
    switch (an) {
      GorevAni.sabah => true,
      GorevAni.gun => simdi.hour >= 9,
      GorevAni.dersSonrasi => !simdi.isBefore(dersBitisi?.add(const Duration(minutes: 10)) ?? DateTime(simdi.year, simdi.month, simdi.day, 16)),
      GorevAni.aksam => simdi.hour >= 19,
    };

const _kisaAd = {
  gorevUyku: 'uyku',
  gorevOkul: 'okul',
  gorevKurs: 'DYK',
  gorevEtut: 'etüt',
  gorevBos: 'boş zaman',
  gorevEkran: 'ekran süresi',
  gorevMerak: 'merak',
};

/// Koça her istekte giden kısa bölüm: hazır görevler tek satırda, kendi görevleri birer satır.
String gorevOzeti(List<GorevHali> l) {
  final hazir = [
    for (final h in l)
      if (h.gorev.hazir && h.hal != GunHali.yok && h.hal != GunHali.bitti) '${_kisaAd[h.gorev.id]} ${h.hal == GunHali.yapildi && h.not.isNotEmpty ? h.not : h.hal.ad}',
  ];
  return [
    if (hazir.isNotEmpty) 'Bugün: ${hazir.join(' · ')}',
    for (final h in l)
      if (!h.gorev.hazir && h.gorev.durum == GorevDurumu.acik)
        '- [${h.gorev.id}] ${h.gorev.baslik} (${h.gorev.zamanMetni}${h.gorev.bitis == null ? '' : ', son ${h.gorev.bitis}'}): '
            '${!h.gorev.sorulur && h.hal == GunHali.sirada ? 'BUGÜN YAP' : h.hal.ad}',
  ].join('\n');
}
