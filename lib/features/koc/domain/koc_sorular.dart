/// Koçun kendiliğinden sorduğu sorular (saf Dart). İki tür:
/// - OLAY sorusu: az önce bir şey oldu (oturum bitti, çalışma saati geçti, iş işaretlendi, okul
///   çıktı). Olay başına bir kez.
/// - MERAK sorusu: koçun verisinde bir boşluk var (konu, öğretmen, okul saati). Yalnız cevap bekleyen
///   soru yokken, günde en çok [merakGunluk], araları en az [merakArasi].
/// Metin burada hazırlanır, Claude'a istek gitmez. Tek soru, kısa, suçlamasız.
library;

import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../uzun/domain/uzun_gorev.dart';
import 'koc_bilgi.dart' show BilgiTuru;
import 'konu_durumu.dart';

enum SoruOlayi {
  koc('koc'),
  oturum('oturum'),
  calisma('calisma'),
  yapilacak('yapilacak'),
  okul('okul'),
  deneme('deneme'),
  merak('merak');

  const SoruOlayi(this.anahtar);
  final String anahtar;

  static SoruOlayi coz(String? a) {
    for (final o in values) {
      if (o.anahtar == a) return o;
    }
    return SoruOlayi.koc;
  }
}

class KocSoru {
  const KocSoru({required this.olay, required this.anahtar, required this.metin, this.id = '', this.zaman});
  final String id;
  final SoruOlayi olay;

  /// Aynı olay ikinci kez sorulmasın diye (`oturum:<id>`).
  final String anahtar;
  final String metin;

  /// Sorulduğu an (yalnız kayıtlı soruda).
  final DateTime? zaman;
}

/// Tek dokunuşluk cevaplar: öğrencinin mesajı olarak gider.
List<String> hizliCevaplar(KocSoru s) => switch (s.olay) {
      SoruOlayi.calisma => const ['Bitirdim', 'Yarım kaldı', 'Yapamadım'],
      SoruOlayi.yapilacak => const ['Kolaydı', 'Zorlandım', 'Yanlışlarım var'],
      SoruOlayi.oturum => const ['İyi geçti', 'Zorlandım', 'Yanlışlarım var'],
      SoruOlayi.okul when s.metin.toLowerCase().contains('ödev') => const ['Bugün ödev yok'],
      _ => const [],
    };

/// "Fizik, Kimya ve Matematik"
String listeMetni(List<String> l) => l.length < 2 ? l.join() : '${l.sublist(0, l.length - 1).join(', ')} ve ${l.last}';

/// Aynı kalıp her gün yinelenmesin: anahtardan sabit bir seçim (yeniden hesaplanınca değişmez).
String _sec(String anahtar, List<String> l) => l[anahtar.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x7fffffff) % l.length];

/// Biten çalışma oturumu.
class BitenOturum {
  const BitenOturum({required this.id, required this.bas, required this.bit, required this.baslik, this.yanlis, this.bos});
  final String id;
  final DateTime bas;
  final DateTime bit;

  /// İlk bölümün kısa adı ("Türev testi").
  final String baslik;

  /// Girildiyse yanlış ve boş sayısı.
  final int? yanlis;
  final int? bos;
}

KocSoru oturumSorusu(BitenOturum o) {
  final a = 'oturum:${o.id}';
  final hata = (o.yanlis ?? 0) + (o.bos ?? 0);
  return KocSoru(
    olay: SoruOlayi.oturum,
    anahtar: a,
    metin: hata > 0
        ? _sec(a, [
            '${o.baslik}: ${o.yanlis} yanlış, ${o.bos ?? 0} boş. En çok hangisi zorladı? Fotoğrafını at, birlikte bakalım.',
            '${o.baslik} bitti, $hata soru takılmış. Birinin fotoğrafını at da nerede kaydığına bakalım.',
          ])
        : o.yanlis != null
            ? _sec(a, ['${o.baslik} tertemiz çıkmış. Kolay mı geldi, yoksa uğraştırdı mı?', '${o.baslik}: yanlış yok. Emin olmadan işaretlediğin var mıydı?'])
            : _sec(a, [
                '${o.baslik} nasıl geçti? Yanlış yaptığın soru olduysa fotoğrafını at.',
                '${o.baslik} bitti. Ne kadarını tamamladın, nerede takıldın?',
                'Oturum bitti. ${o.baslik} için aklında kalan ne, zorlayan ne?',
              ]),
  );
}

KocSoru calismaSorusu(CalismaSaati c) {
  final a = 'calisma:${c.anahtar}';
  return KocSoru(
    olay: SoruOlayi.calisma,
    anahtar: a,
    metin: c.ne.isEmpty
        ? _sec(a, ['${c.baslik} bitti. Ne çalıştın, ne kadarı tamam?', '${c.baslik} nasıl geçti, hangi derse baktın?'])
        : _sec(a, ['${c.baslik} bitti. "${c.ne}" tamam mı, ne kadarı kaldı?', '"${c.ne}" nasıl gitti? Takıldığın soru varsa fotoğrafını at.']),
  );
}

/// İşaretlenen iş. [gun]: her günkü işte aynı iş yarın yeniden sorulabilsin.
KocSoru yapilacakSorusu({required String id, required String baslik, required bool odev, String? gun}) {
  final a = 'yapilacak:$id${gun == null ? '' : ':$gun'}';
  return KocSoru(
    olay: SoruOlayi.yapilacak,
    anahtar: a,
    metin: odev
        ? _sec(a, ['"$baslik" tamam. Nasıl geçti, yanlış çıkan soru var mı?', '"$baslik" bitmiş. En çok hangi kısmı uğraştırdı?'])
        : _sec(a, ['"$baslik" tamam. Nasıl geçti?', '"$baslik" bitmiş. Ne yaptın, aklında kalan var mı?']),
  );
}

/// Okul çıkışı: önce ödev (ne, ne zamana), sonra işlenen konu. [konuVar], [odevVar]: bugün için zaten
/// yazılmış olan bir daha sorulmaz; ikisi de varsa soru yoktur (null).
KocSoru? okulSorusu(String gun, List<String> dersler, {bool konuVar = false, bool odevVar = false}) {
  if (konuVar && odevVar) return null;
  final a = 'okul:$gun';
  final l = listeMetni(dersler.length > 5 ? dersler.sublist(0, 5) : dersler);
  return KocSoru(
    olay: SoruOlayi.okul,
    anahtar: a,
    metin: odevVar
        ? (l.isEmpty ? 'Okul bitti. Bugün hangi derste ne işlediniz?' : _sec(a, ['Okul bitti. Bugün $l vardı; hangisinde ne işlediniz?', 'Bugün $l vardı. Yeni konuya geçen oldu mu, not aldın mı?']))
        : l.isEmpty
            ? 'Okul bitti. Bugün ödev verildi mi, ne zamana?'
            : _sec(a, ['Okul bitti. Bugün $l vardı; hangisinden ödev verildi, ne zamana?', 'Bugün $l vardı. Ödev veren oldu mu, son günü ne zaman?']),
  );
}

/// Merak sorusunu besleyen durum.
class MerakGirdisi {
  const MerakGirdisi({required this.simdi, this.takvim = const [], this.konular = const [], this.varOlanBilgi = const {}, this.fotosuzDeneme, this.uzun = const []});
  final DateTime simdi;
  final List<TakvimKalemi> takvim;
  final List<KonuDurumu> konular;

  /// Bilgi deposunda en az bir bilgisi olan türler.
  final Set<BilgiTuru> varOlanBilgi;

  /// Yanlışı olup soru fotoğrafı kaydedilmemiş son deneme: (kimlik, ad).
  final (String, String)? fotosuzDeneme;

  /// Bir süredir ilerlemeyen uzun vadeli görevler ([uzunSorulur]).
  final List<UzunGorev> uzun;
}

String _konuAnahtari(KonuDurumu k) => 'merak:konu:${dersKoku(k.ders)}:${k.konu.toLowerCase()}:${k.hal.name}';

/// Merak edilenler, önem sırasıyla.
List<KocSoru> merakAdaylari(MerakGirdisi g) {
  KocSoru m(String anahtar, String metin, [SoruOlayi olay = SoruOlayi.merak]) => KocSoru(olay: olay, anahtar: anahtar, metin: metin);
  String test(KonuDurumu k) {
    final t = k.siradakiTest;
    return t == null ? '' : ' ${t.kitap} kitabında ${t.siradaki} duruyor${t.sayfa == null ? '' : ' (s. ${t.sayfa})'}; oradan beş soru denesen?';
  }

  final okulVar = [for (var i = 0; i < 7; i++) okulCikisi(g.takvim, g.simdi.add(Duration(days: i)))].any((t) => t != null);
  return [
    if (g.fotosuzDeneme case (final id, final ad)) m('deneme:$id', '$ad denemesindeki yanlışların fotoğrafını at, puanın nereden gittiğine bakalım.', SoruOlayi.deneme),
    for (final g1 in g.uzun) m('merak:uzun:${g1.id}:${gunAnahtariYaz(g1.sonHareket)}', uzunSoruMetni(g1)),
    if (!okulVar) m('merak:okul_saati', 'Okuldan genelde kaçta çıkıyorsun? Bilirsem çıkışta o gün ne işlediğinizi sorarım.'),
    for (final k in g.konular)
      switch (k.hal) {
        KonuHali.hataSuruyor => m(_konuAnahtari(k), '${k.konu} işlendi ama ardından yanlışlar sürüyor. Sence takıldığın yer tam olarak ne?'),
        KonuHali.yanlisBirikti => m(_konuAnahtari(k), '${k.konu} konusunda ${k.yanlis} yanlış birikmiş. Konu mu eksik, yoksa dikkat mi?'),
        KonuHali.calisilmadi => m(_konuAnahtari(k), '${k.konu} işlendikten sonra çalıştığın görünmüyor. Çalışıp yazmadın mı, yoksa sırası mı gelmedi?${test(k)}'),
        KonuHali.soruYok when k.sonIslendi != null =>
          m(_konuAnahtari(k), '${k.konu} için soru kaydın yok. Çözmüyor musun, yoksa hepsi doğru mu çıkıyor?${test(k)}'),
        KonuHali.soruYok => m(_konuAnahtari(k), '${k.konu} testlerine dokunulmamış. Bu konuyu daha görmediniz mi, yoksa sonraya mı bıraktın?'),
        _ => null,
      },
    if (!g.varOlanBilgi.contains(BilgiTuru.sinav)) m('merak:sinav', 'Sıradaki okul sınavların hangi günlerde?'),
    if (!g.varOlanBilgi.contains(BilgiTuru.calisma)) m('merak:calisma', 'Yeni bir konuya nasıl başlıyorsun: önce video mu, kitap mı, doğrudan test mi?'),
    if (!g.varOlanBilgi.contains(BilgiTuru.ogretmen)) m('merak:ogretmen', 'En çok zorlandığın dersin öğretmeni dersi nasıl işliyor?'),
    if (!g.varOlanBilgi.contains(BilgiTuru.okul)) m('merak:okul', 'Okulun dışında kurs ya da dershane var mı, hangi günler?'),
    if (g.takvim.isNotEmpty && !g.takvim.any((k) => k.tur == TakvimTuru.uyku)) m('merak:uyku', 'Hafta içi genelde kaçta yatıp kaçta kalkıyorsun?'),
  ].whereType<KocSoru>().toList();
}

const merakGunluk = 2;
const merakArasi = Duration(hours: 3);

/// Aynı merak bu kadar gün sonra yeniden sorulabilir (cevap veride görünmediyse).
const merakTekrarGunu = 10;

/// Daha önce sorulan: (anahtar, ne zaman, cevaplandı mı ya da geçildi mi).
typedef SorulmusSoru = ({String anahtar, SoruOlayi olay, DateTime zaman, bool bekliyor});

/// Cevap bekleyen soru bu kadar taze ise yeni olay onu ekrandan düşürmez.
const bekleyenTaze = Duration(hours: 2);

/// Bir sorudan (cevaplansa da geçilse de) sonra en az bu kadar beklenir.
const olayArasi = Duration(minutes: 20);

/// Şimdi sorulacak tek soru; yoksa null. [olaylar]: önem sırasıyla olay soruları. Az önce biten
/// oturum hemen sorulur; öbür olaylar sırasını bekler ki sorular üst üste yağmasın.
KocSoru? siradakiSoru({required DateTime simdi, required List<KocSoru> olaylar, required List<KocSoru> meraklar, required List<SorulmusSoru> gecmis}) {
  final sorulan = {for (final s in gecmis) s.anahtar};
  final son = gecmis.fold<DateTime?>(null, (a, s) => a == null || s.zaman.isAfter(a) ? s.zaman : a);
  final mesgul = gecmis.any((s) => s.bekliyor && simdi.difference(s.zaman) < bekleyenTaze) || (son != null && simdi.difference(son) < olayArasi);
  for (final o in olaylar) {
    if (!sorulan.contains(o.anahtar) && (!mesgul || o.olay == SoruOlayi.oturum)) return o;
  }
  if (mesgul || gecmis.any((s) => s.bekliyor)) return null;
  if (son != null && simdi.difference(son) < merakArasi) return null;
  bool bugun(DateTime t) => t.year == simdi.year && t.month == simdi.month && t.day == simdi.day;
  if (gecmis.where((s) => (s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme) && bugun(s.zaman)).length >= merakGunluk) return null;
  for (final m in meraklar) {
    if (!gecmis.any((s) => s.anahtar == m.anahtar && simdi.difference(s.zaman).inDays < merakTekrarGunu)) return m;
  }
  return null;
}
