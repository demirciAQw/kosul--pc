/// Koçun kendiliğinden sorduğu sorular (saf Dart). İki tür:
/// - OLAY sorusu: az önce bir şey oldu (oturum bitti, çalışma saati geçti, iş işaretlendi, okul
///   çıktı). Olay başına bir kez.
/// - GÖREV sorusu (`koc_gorev.dart`): her gün öğrenilen şey (uyku, okul, DYK, boş zaman…). Cevap
///   gelene kadar o gün en çok iki kez sorulur ([gunlukAnahtar]).
/// - MERAK sorusu: koçun verisinde bir boşluk var (konu, öğretmen, okul saati) ya da onu tanımak
///   istiyor. Günde en çok [merakGunluk], araları en az [merakArasi].
/// Metin burada hazırlanır, Claude'a istek gitmez. Tek soru, kısa, suçlamasız. [SoruOlayi.form] olanların
/// cevabı telefonda kaydedilir; öbürleri sohbete gider.
library;

import '../../../core/text/turkish_text.dart';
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
  merak('merak'),
  uyku('uyku'),
  kurs('kurs'),
  bosZaman('bos_zaman'),
  ekran('ekran'),
  gorev('gorev'),
  tablo('tablo'),

  /// Etütten sonra: yanlış ya da takıldığı soru çıktı mı.
  yanlis('yanlis'),

  /// Çalışmadan sonra: yapılanın fotoğrafı.
  kanit('kanit');

  const SoruOlayi(this.anahtar);
  final String anahtar;

  /// Cevabı küçük bir formla telefonda kaydedilir: Claude'a istek gitmez, sohbete mesaj düşmez.
  bool get form => const {uyku, okul, kurs, calisma, bosZaman, tablo, kanit}.contains(this);

  /// Okuldan, DYK'dan ya da etütten çıkınca sorulan ve ardından gelen soru: uygulama açıkken penceresi
  /// kendiliğinden açılır.
  bool get cikis => const {okul, kurs, calisma, yanlis, kanit}.contains(this);

  /// Cevaplanmadan koç başka mesaj yanıtlamaz (koc_kilit.dart).
  bool get kilitler => form || this == yanlis;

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
      SoruOlayi.yapilacak => const ['Kolaydı', 'Zorlandım', 'Yanlışlarım var'],
      SoruOlayi.oturum => const ['İyi geçti', 'Zorlandım', 'Yanlışlarım var'],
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

/// Bir çalışma saatinin sorusunun anahtarı `calisma:etut:<takvimId>:<gun>` ya da `calisma:plan:<id>`.
/// [okulda]: bugün okulda işlenen konular ("Türev"); etütte onlara bakılıp bakılmadığı sorulur.
KocSoru calismaSorusu(CalismaSaati c, {List<String> okulda = const []}) {
  final a = 'calisma:${c.anahtar}';
  return KocSoru(
    olay: SoruOlayi.calisma,
    anahtar: a,
    metin: c.ne.isEmpty
        ? '${c.baslik} bitti. Ne çalıştın, ne kadarı tamam?${okulda.isEmpty ? '' : ' Bugün işlediğiniz ${listeMetni(okulda.take(2).toList())} konusuna baktın mı?'}'
        : _sec(a, ['${c.baslik} bitti. "${c.ne}" tamam mı, ne kadarı kaldı?', '"${c.ne}" nasıl gitti? Takıldığın soru varsa fotoğrafını at.']),
  );
}

/// Biten çalışmanın kanıtı. [anahtar]: `kanit:oturum:<id>` ya da `kanit:calisma:…`.
KocSoru kanitSorusu(String anahtar, String baslik) => KocSoru(
      olay: SoruOlayi.kanit,
      anahtar: anahtar,
      metin: '$baslik bitti. Kanıtını göster: çözdüğün sayfanın fotoğrafını çek.',
    );

/// Etütte ne yaptığı yazıldıktan sonra. [calismaAnahtari]: o çalışma saatinin sorusunun anahtarı.
KocSoru yanlisSorusu(String calismaAnahtari) => KocSoru(
      olay: SoruOlayi.yanlis,
      anahtar: 'yanlis:$calismaAnahtari',
      metin: 'Yanlış çıkan ya da takıldığın soru oldu mu? Fotoğrafını çek, yanlışlarına ekleyelim.',
    );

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

/// Günlük bir sorunun bugün kullanılacak anahtarı: hiç sorulmadıysa [taban]; sorulup cevaplanmadıysa
/// [tekrarSorma] sonra bir kez daha (`<taban>:2`); cevaplandıysa ya da iki kez sorulduysa null.
String? gunlukAnahtar(String taban, Iterable<SorulmusSoru> gecmis, DateTime simdi) {
  final ilk = gecmis.where((s) => s.anahtar == taban).firstOrNull;
  if (ilk == null) return taban;
  if (ilk.cevaplandi || simdi.difference(ilk.zaman) < tekrarSorma) return null;
  final iki = '$taban:2';
  return gecmis.any((s) => s.anahtar == iki) ? null : iki;
}

const tekrarSorma = Duration(hours: 3);

/// Okul çıkışı: günü, ders ders ne işlendi, boş geçen ders ve ödev. [dersler] boşsa program girilmemiştir.
/// [sinavlar]: o günün okul sınavları.
KocSoru okulSorusu(String anahtar, List<String> dersler, {List<String> sinavlar = const []}) {
  final bas = sinavlar.isEmpty ? 'Günün nasıl geçti?' : '${listeMetni(sinavlar)} nasıl geçti, hangi konular çıktı?';
  final l = listeMetni(dersler.length > 5 ? dersler.sublist(0, 5) : dersler);
  return KocSoru(
    olay: SoruOlayi.okul,
    anahtar: anahtar,
    metin: l.isEmpty
        ? '$bas Hangi derste ne işlediniz, ödev verildi mi?'
        : '$bas Bugün $l vardı; hangisinde ne işlediniz, ödev verildi mi?',
  );
}

KocSoru kursSorusu(String anahtar, List<String> dersler) => KocSoru(
      olay: SoruOlayi.kurs,
      anahtar: anahtar,
      metin: dersler.isEmpty ? 'DYK nasıl geçti, ne işlediniz?' : 'DYK nasıl geçti? ${listeMetni(dersler)} dersinde ne işlediniz?',
    );

KocSoru uykuSorusu(String anahtar) =>
    KocSoru(olay: SoruOlayi.uyku, anahtar: anahtar, metin: _sec(anahtar, ['Dün gece kaç saat uyudun?', 'Günaydın. Bu gece kaç saat uyudun?', 'Bu gece uykun kaç saat sürdü?']));

KocSoru bosZamanSorusu(String anahtar) => KocSoru(
      olay: SoruOlayi.bosZaman,
      anahtar: anahtar,
      metin: _sec(anahtar, ['Bugün boş zamanın neye gitti?', 'Bugün ders dışında ne yaptın?', 'Bugünkü boş vaktini nasıl geçirdin?']),
    );

/// Bir günün ekran ölçümü (dakika) ve en çok kullanılan uygulamalar.
typedef EkranGunu = ({String gun, int dk, List<({String ad, int dk})> uygulamalar});

String _sure(int dk) => dk < 60 ? '$dk dk' : dk % 60 == 0 ? '${dk ~/ 60} sa' : '${dk ~/ 60} sa ${dk % 60} dk';

/// Bu kadar dakikadan az kullanım sorulmaz.
const ekranSormaEsigi = 150;

/// Dünün ekran süresi göze çarpıyorsa soru, yoksa null. Göze çarpan: önceki günlerin ortalamasını bir
/// saat aşan ya da ([uzunSuredirSorulmadi] iken) üç saati geçen gün. [gunler] yeniden eskiye, dün başta.
KocSoru? ekranSorusu(String anahtar, List<EkranGunu> gunler, {bool uzunSuredirSorulmadi = false}) {
  if (gunler.isEmpty || gunler.first.dk < ekranSormaEsigi) return null;
  final dun = gunler.first, onceki = gunler.skip(1).take(6).toList();
  final ort = onceki.length < 3 ? null : onceki.fold(0, (t, g) => t + g.dk) ~/ onceki.length;
  final artti = ort != null && dun.dk >= ort + 60;
  if (!artti && !(uzunSuredirSorulmadi && dun.dk >= 180)) return null;
  final u = dun.uygulamalar.firstOrNull;
  return KocSoru(
    olay: SoruOlayi.ekran,
    anahtar: anahtar,
    metin: 'Dün telefonda ${_sure(dun.dk)} geçmiş${artti ? ', önceki günlerin ortalaması ${_sure(ort)}' : ''}${u == null ? '' : '; en çok ${u.ad}, ${_sure(u.dk)}'}. '
        '${_sec(anahtar, ['Ne yapıyordun?', 'Dinlenmek için miydi, yoksa ders içinde de baktın mı?'])}',
  );
}

/// Merak sorusunu besleyen durum.
class MerakGirdisi {
  const MerakGirdisi({
    required this.simdi,
    this.takvim = const [],
    this.konular = const [],
    this.varOlanBilgi = const {},
    this.fotosuzDeneme,
    this.uzun = const [],
    this.bilinenOgretmenler = const {},
    this.hedefVar = false,
    this.ekranOlcumuVar = true,
  });
  final DateTime simdi;
  final List<TakvimKalemi> takvim;
  final List<KonuDurumu> konular;

  /// Bilgi deposunda en az bir bilgisi olan türler.
  final Set<BilgiTuru> varOlanBilgi;

  /// Yanlışı olup soru fotoğrafı kaydedilmemiş son deneme: (kimlik, ad).
  final (String, String)? fotosuzDeneme;

  /// Bir süredir ilerlemeyen uzun vadeli görevler ([uzunSorulur]).
  final List<UzunGorev> uzun;

  /// Bilgi deposunda öğretmeni anlatılan konular ([normalizeTr] ile).
  final Set<String> bilinenOgretmenler;
  final bool hedefVar;

  /// Telefonun ölçümü var mı (izin verilmiş ve en az bir gün ölçülmüş).
  final bool ekranOlcumuVar;
}

String _konuAnahtari(KonuDurumu k) => 'merak:konu:${dersKoku(k.ders)}:${k.konu.toLowerCase()}:${k.hal.name}';

/// Öğrenciyi tanımak için sorulanlar: kısa, tek soru, cevabı zor olmayan. Her biri [tanimaTekrarGunu]nde
/// en çok bir kez sorulur.
const _tanima = [
  ('sevdigi_ders', 'En sevdiğin ders hangisi, onu sevdiren ne?'),
  ('zor_ders', 'En çok hangi derse oturmak zor geliyor, neresi zorluyor?'),
  ('verimli_saat', 'Günün hangi saatinde kafan en iyi çalışıyor?'),
  ('ortam', 'Nerede daha rahat çalışıyorsun: sessiz bir yerde mi, arkadaşlarının yanında mı?'),
  ('dinlenme', 'Yorulunca seni en çabuk ne toparlıyor?'),
  ('bos_vakit', 'Tamamen boş bir günün olsa ne yapardın?'),
  ('bolen', 'Çalışırken seni en çok ne bölüyor?'),
  ('baslama', 'Çalışmaya başlamak mı zor, devam etmek mi?'),
  ('deneme_hali', 'Denemede süre yetmediğinde ne yapıyorsun?'),
  ('gurur', 'Son zamanlarda başardığın ve hoşuna giden bir şey ne?'),
  ('endise', 'Sınavla ilgili aklını en çok ne kurcalıyor?'),
  ('not_tutma', 'Derste nasıl not tutuyorsun, sonra dönüp bakıyor musun?'),
  ('tekrar', 'Bir konuyu bitirdikten sonra tekrarını ne zaman yapıyorsun?'),
  ('yanlis', 'Yanlış çıkan soruyla ne yapıyorsun: çözümüne mi bakıyorsun, yeniden mi deniyorsun?'),
  ('soru_sorma', 'Anlamadığın bir şeyi kime soruyorsun?'),
  ('ders_disi', 'Ders dışında uğraştığın bir proje ya da hobi var mı, ne durumda?'),
  ('haftasonu', 'Hafta sonların genelde nasıl geçiyor?'),
  ('ezber', 'Ezber gereken şeyleri nasıl aklında tutuyorsun?'),
  ('koc_beklenti', 'Benden en çok ne konuda yardım istersin?'),
  ('koc_sikayet', 'Koçluğumda değiştirmemi istediğin bir şey var mı?'),
  ('gecen_ay', 'Geçen aya göre çalışma düzeninde ne değişti?'),
  ('odul', 'Zor bir haftayı bitirince kendine ne yaparsın?'),
  ('telefon', 'Telefonu elinden bırakmakta en çok ne zaman zorlanıyorsun?'),
  ('erteleme', 'Bu ara hep yarına bıraktığın bir iş var mı?'),
];

/// Sıra her gün değişir ama aynı gün içinde sabittir: hep aynı konudan başlanmasın.
List<KocSoru> _karistir(List<KocSoru> l, DateTime simdi) {
  if (l.length < 2) return l;
  final gun = DateTime.utc(simdi.year, simdi.month, simdi.day).difference(DateTime.utc(2026)).inDays;
  int puan(KocSoru s) => s.anahtar.codeUnits.fold(gun * 7919 + 17, (a, c) => (a * 31 + c) & 0x3fffffff);
  return [...l]..sort((a, b) => puan(a).compareTo(puan(b)));
}

/// Merak edilenler, önem sırasıyla.
List<KocSoru> merakAdaylari(MerakGirdisi g) {
  KocSoru m(String anahtar, String metin, [SoruOlayi olay = SoruOlayi.merak]) => KocSoru(olay: olay, anahtar: anahtar, metin: metin);
  String test(KonuDurumu k) {
    final t = k.siradakiTest;
    return t == null ? '' : ' ${t.kitap} kitabında ${t.siradaki} duruyor${t.sayfa == null ? '' : ' (s. ${t.sayfa})'}; oradan beş soru denesen?';
  }

  final okulVar = [for (var i = 0; i < 7; i++) okulCikisi(g.takvim, DateTime(g.simdi.year, g.simdi.month, g.simdi.day + i))].any((t) => t != null);
  final kursVar = g.takvim.any(kursMu);
  final dersler = {for (final k in g.takvim) if (k.tur == TakvimTuru.ders && !kursMu(k)) k.baslik.trim()};
  return [
    if (g.fotosuzDeneme case (final id, final ad)) m('deneme:$id', '$ad denemesindeki yanlışların fotoğrafını at, puanın nereden gittiğine bakalım.', SoruOlayi.deneme),
    for (final g1 in g.uzun) m('merak:uzun:${g1.id}:${gunAnahtariYaz(g1.sonHareket)}', uzunSoruMetni(g1)),
    if (!okulVar) m('merak:okul_saati', 'Haftalık ders programının fotoğrafını atar mısın? Çıkışta hangi derste ne işlediğinizi tek tek sorarım.'),
    if (!kursVar) m('merak:dyk', 'DYK\'ya ya da kursa gidiyor musun? Hangi günler, hangi saatlerde ve hangi dersler?'),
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
    if (g.takvim.isNotEmpty && !g.takvim.any((k) => k.tur == TakvimTuru.uyku)) m('merak:uyku', 'Hafta içi genelde kaçta yatıp kaçta kalkıyorsun?'),
    if (!g.ekranOlcumuVar) m('merak:ekran_izni', 'Ekran süreni göremiyorum. Ayarlar\'daki "Ekran süresi" kartından izin verir misin? Vermek istemezsen de söyle, bir daha sormam.'),
    // Tanıma soruları: veride boşluk kalmayınca da merak bitmez.
    ..._karistir([
      if (!g.hedefVar) m('tanima:hedef', 'Hangi bölümü istiyorsun, orayı sana çeken ne?'),
      for (final d in dersler)
        if (!g.bilinenOgretmenler.any((o) => o.contains(dersKoku(d)))) m('tanima:ogretmen:${dersKoku(d)}', '$d öğretmenin dersi nasıl işliyor, sınavda ne tür soruyor?'),
      for (final (a, t) in _tanima) m('tanima:$a', t),
    ], g.simdi),
  ].whereType<KocSoru>().toList();
}

const merakGunluk = 2;
const merakArasi = Duration(hours: 3);

/// Aynı merak bu kadar gün sonra yeniden sorulabilir (cevap veride görünmediyse).
const merakTekrarGunu = 10;
const tanimaTekrarGunu = 90;
int merakTekrari(String anahtar) => anahtar.startsWith('tanima:') ? tanimaTekrarGunu : merakTekrarGunu;

/// Daha önce sorulan. [cevaplandi]: cevap geldi. [form]: cevabı telefonda kaydedildi.
typedef SorulmusSoru = ({String anahtar, SoruOlayi olay, DateTime zaman, bool bekliyor, bool cevaplandi, bool form});

/// Cevap bekleyen soru bu kadar taze ise yeni olay onu ekrandan düşürmez.
const bekleyenTaze = Duration(hours: 2);

/// Sohbete giden bir sorudan (cevaplansa da geçilse de) sonra en az bu kadar beklenir. Formla
/// cevaplanan soru sayılmaz: öğrenci hazır cevaplarken sıradaki hemen gelir.
const olayArasi = Duration(minutes: 20);

/// Günde en çok bu kadar koç görevi sohbette sorulur (tablo ve hazır görevler sayılmaz).
const gorevSorusuGunluk = 3;

/// Şimdi sorulacak tek soru; yoksa null. [olaylar]: önem sırasıyla olay ve görev soruları. Az önce biten
/// oturum hemen sorulur; öbürleri sırasını bekler ki sorular üst üste yağmasın.
KocSoru? siradakiSoru({required DateTime simdi, required List<KocSoru> olaylar, required List<KocSoru> meraklar, required List<SorulmusSoru> gecmis}) {
  bool bugun(DateTime t) => t.year == simdi.year && t.month == simdi.month && t.day == simdi.day;
  final sorulan = {for (final s in gecmis) s.anahtar};
  final son = gecmis.where((s) => !(s.form && s.cevaplandi)).fold<DateTime?>(null, (a, s) => a == null || s.zaman.isAfter(a) ? s.zaman : a);
  final mesgul = gecmis.any((s) => s.bekliyor && simdi.difference(s.zaman) < bekleyenTaze) || (son != null && simdi.difference(son) < olayArasi);
  final gorevDolu = gecmis.where((s) => s.olay == SoruOlayi.gorev && bugun(s.zaman)).length >= gorevSorusuGunluk;
  for (final o in olaylar) {
    if (o.olay == SoruOlayi.gorev && gorevDolu) continue;
    // Çıkış sorusunu yalnız cevap bekleyen başka bir çıkış sorusu bekletir: araya giren merak sorusu onu saklamaz.
    final serbest = o.olay == SoruOlayi.oturum || (o.olay.cikis && !gecmis.any((s) => s.bekliyor && s.olay.cikis && simdi.difference(s.zaman) < bekleyenTaze));
    if (!sorulan.contains(o.anahtar) && (!mesgul || serbest)) return o;
  }
  if (mesgul) return null;
  final sorulanMerak = [for (final s in gecmis) if (s.olay == SoruOlayi.merak || s.olay == SoruOlayi.deneme) s];
  if (sorulanMerak.any((s) => simdi.difference(s.zaman) < merakArasi) || sorulanMerak.where((s) => bugun(s.zaman)).length >= merakGunluk) return null;
  for (final m in meraklar) {
    if (!gecmis.any((s) => s.anahtar == m.anahtar && simdi.difference(s.zaman).inDays < merakTekrari(m.anahtar))) return m;
  }
  return null;
}
