/// Günlük çizelge (saf Dart): bir günde yapılan her şey, saat sırasıyla tek yerde. Kendi deposu yoktur;
/// var olan kayıtların GÖRÜNÜMÜDÜR, aynı şey ikinci kez yazılmaz:
/// - okul ve DYK dersleri takvimden, işlenen konu `okulda_islenen`den,
/// - etüt ve planlı çalışma `oturum_planlari`ndan, oturumlar `study_sessions`tan,
/// - geri kalan her şey (uygulama dışında çalışma, yol, dinlenme) `koc_cizelge` bloklarından.
/// Aynı satırları öğrenci ekranda görür ve düzeltir, koç isteğinde okur ([cizelgeMetni]).
library;

import '../../../core/text/turkish_text.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import 'koc_cizelge.dart';
import 'koc_gunluk.dart';
import 'koc_tablo.dart' show bosDersEtiketi, bosDykEtiketi;
import 'konu_durumu.dart' show dersKoku;

/// Uygulamada başlatılıp biten oturum.
class BitenOturum {
  const BitenOturum({required this.id, required this.bas, required this.bit, this.dersler = const {}, this.bolumler = const []});
  final String id;
  final DateTime bas;
  final DateTime bit;
  final Set<String> dersler;

  /// Her bölüm sonucuyla: "Türev testi, 9 doğru 1 yanlış 0 boş".
  final List<String> bolumler;
}

/// Boş zaman tablosunun o günkü satırı.
class BosZamanSatiri {
  const BosZamanSatiri({required this.id, required this.ne, this.sure = '', this.etiketler = const []});
  final String id;
  final String ne;
  final String sure;
  final List<String> etiketler;
}

/// Bir satırdaki tek kayıt. Hangi alan doluysa dokununca o kaydın düzeltmesi açılır.
class CizelgeGirdisi {
  const CizelgeGirdisi(this.metin, {this.kaynak = '', this.okul, this.blok, this.not, this.bos});
  final String metin;
  final String kaynak;
  final OkulKaydi? okul;
  final CizelgeKaydi? blok;
  final GunlukNotu? not;
  final BosZamanSatiri? bos;
}

class CizelgeSatiri {
  const CizelgeSatiri({required this.tur, required this.baslik, this.bas, this.bit, this.ders = '', this.dyk = false, this.girdiler = const [], this.calisma, this.oturumId, this.programda = false, this.bekliyor = false});
  final CizelgeTuru tur;
  final String baslik;

  /// İkisi de boşsa saati bilinmiyordur; yalnız [bit] boşsa bitişi.
  final DateTime? bas;
  final DateTime? bit;
  final String ders;
  final bool dyk;
  final List<CizelgeGirdisi> girdiler;

  /// Etüt ya da planlı çalışma.
  final CalismaSaati? calisma;
  final String? oturumId;

  /// Ders programından gelen saat: orada olduğu varsayılır, doğrulanmış değildir.
  final bool programda;

  /// Saati geçmiş ama ne yapıldığı yazılmamış.
  final bool bekliyor;

  DateTime get sonu => bit ?? bas!;
}

const _teneffusDk = 20;

/// Ne yapıldığı yazılmamış program saatleri yalnız son günlerde görünür: eski günlerin programı bugünkünden
/// farklı olabilir.
const cizelgeProgramGunu = 7;

final _genel = RegExp(r'^\s*(okul|ders|dersler|okul saatleri|)\s*$', caseSensitive: false);

class _Ders {
  _Ders(this.ad, this.dyk, this.bas, this.bit);
  final String ad;
  final bool dyk;
  final int bas;
  int bit;
  final girdiler = <CizelgeGirdisi>[];
  bool get genel => _genel.hasMatch(ad);
}

/// Yalnız koça gider.
String _notEki(OkulKaydi o) => '${o.notAldi == null ? '' : o.notAldi! ? (o.notId == null ? ' (not aldı)' : ' (notu kayıtlı)') : ' (not almadı)'}';

/// [gun] gününün satırları: önce saatliler, sonra saati bilinmeyenler. [okul], [notlar] ve [bosZaman] yalnız o
/// günün kayıtları; [bloklar] ve [oturumlar] o güne değenlerdir. Başlamamış saat yazılmaz.
List<CizelgeSatiri> gunCizelgesi({
  required DateTime gun,
  required DateTime simdi,
  List<TakvimKalemi> takvim = const [],
  List<OkulKaydi> okul = const [],
  List<CalismaSaati> calismalar = const [],
  List<BitenOturum> oturumlar = const [],
  List<CizelgeKaydi> bloklar = const [],
  List<GunlukNotu> notlar = const [],
  List<BosZamanSatiri> bosZaman = const [],
  Map<String, String> kanitlar = const {},
}) {
  final bas0 = DateTime(gun.year, gun.month, gun.day), son0 = DateTime(gun.year, gun.month, gun.day + 1);
  DateTime an(int dk) => DateTime(gun.year, gun.month, gun.day, dk ~/ 60, dk % 60);
  final yakin = !bas0.isBefore(DateTime(simdi.year, simdi.month, simdi.day - cizelgeProgramGunu));

  // Art arda gelen aynı ders tek satırdır.
  final dersler = <_Ders>[];
  for (final k in gununKalemleri(takvim, gun)) {
    if (k.tur != TakvimTuru.ders || k.geceyiGecer || an(k.baslangicDk).isAfter(simdi)) continue;
    final dyk = kursMu(k), ad = dyk ? kursDersi(k.baslik) : k.baslik.trim();
    final son = dersler.lastOrNull;
    if (son != null && son.dyk == dyk && normalizeTr(son.ad) == normalizeTr(ad) && k.baslangicDk - son.bit <= _teneffusDk) {
      if (k.bitisDk > son.bit) son.bit = k.bitisDk;
    } else {
      dersler.add(_Ders(ad, dyk, k.baslangicDk, k.bitisDk));
    }
  }

  final satirlar = <CizelgeSatiri>[], saatsiz = <CizelgeSatiri>[];
  for (final o in okul) {
    final girdi = CizelgeGirdisi(o.konu, kaynak: 'sen söyledin', okul: o);
    final kok = dersKoku(o.ders);
    bool saatinde(_Ders d) => d.dyk == o.dyk && (o.basDk == null || (o.basDk! < d.bit && (o.bitDk ?? o.basDk! + 1) > d.bas));
    final yer = dersler.where((d) => saatinde(d) && dersKoku(d.ad) == kok).firstOrNull ?? dersler.where((d) => saatinde(d) && d.genel).firstOrNull;
    if (yer != null) {
      yer.girdiler.add(yer.genel ? CizelgeGirdisi('${o.ders}: ${girdi.metin}', kaynak: girdi.kaynak, okul: o) : girdi);
      continue;
    }
    (o.basDk == null ? saatsiz : satirlar).add(CizelgeSatiri(
      tur: CizelgeTuru.ders,
      baslik: '${o.dyk ? 'DYK ' : ''}${o.ders}',
      ders: o.ders,
      dyk: o.dyk,
      bas: o.basDk == null ? null : an(o.basDk!),
      bit: o.bitDk == null ? null : an(o.bitDk!),
      girdiler: [girdi],
    ));
  }
  for (final b in bosZaman) {
    if (b.etiketler.contains(bosDersEtiketi)) {
      final ne = normalizeTr(b.ne);
      final adayi = [for (final d in dersler) if (!d.genel && ne.startsWith(normalizeTr('Boş ${d.ad} dersi'))) d];
      final dyk = b.etiketler.contains(bosDykEtiketi);
      // Saat etiketi varsa o ders; yoksa türü uyan ilk ders (eski kayıtlarda tür de yazılmamıştır).
      final d = adayi.where((d) => b.etiketler.contains(saatMetni(d.bas)) && d.dyk == dyk).firstOrNull ?? adayi.where((d) => d.dyk == dyk).firstOrNull ?? (dyk ? null : adayi.firstOrNull);
      if (d != null) {
        final i = b.ne.indexOf(':');
        d.girdiler.add(CizelgeGirdisi('boş geçti${i < 0 ? '' : b.ne.substring(i)}', kaynak: 'sen söyledin', bos: b));
        continue;
      }
    }
    saatsiz.add(CizelgeSatiri(tur: CizelgeTuru.serbest, baslik: 'Boş zaman', girdiler: [
      CizelgeGirdisi('${b.ne}${b.sure.isEmpty ? '' : ', ${b.sure}'}', kaynak: 'sen söyledin', bos: b),
    ]));
  }
  for (final d in dersler) {
    if (d.girdiler.isEmpty && !yakin) continue;
    satirlar.add(CizelgeSatiri(
      tur: CizelgeTuru.ders,
      baslik: d.genel ? (d.dyk ? 'DYK' : 'Okul') : '${d.dyk ? 'DYK ' : ''}${d.ad}',
      ders: d.genel ? '' : d.ad,
      dyk: d.dyk,
      bas: an(d.bas),
      bit: an(d.bit),
      girdiler: d.girdiler,
      programda: true,
      // Aynı ders günün başka saatinde yazılmışsa bu saat için ayrıca beklenmez.
      bekliyor: d.girdiler.isEmpty && !an(d.bit).isAfter(simdi) && !dersler.any((x) => x.dyk == d.dyk && x.girdiler.isNotEmpty && dersKoku(x.ad) == dersKoku(d.ad)),
    ));
  }
  for (final c in calismalar) {
    final p = c.plan;
    if (c.bas.isAfter(simdi) || (p == null && !yakin)) continue;
    final m = [if (c.ne.isNotEmpty) c.ne, if (c.durum != PlanDurumu.planli) c.durum.ad, if ((p?.sonuc ?? '').isNotEmpty) p!.sonuc!].join(', ');
    satirlar.add(CizelgeSatiri(
      tur: c.takvimId == null ? CizelgeTuru.calisma : CizelgeTuru.etut,
      baslik: c.baslik,
      ders: p?.ders ?? '',
      bas: c.bas,
      bit: c.bit,
      girdiler: [if (m.isNotEmpty) CizelgeGirdisi(m, kaynak: p?.kaynak == 'koc' && c.durum == PlanDurumu.planli ? 'koç planladı' : 'sen söyledin')],
      calisma: c,
      programda: true,
      bekliyor: c.durum == PlanDurumu.planli && !c.bit.isAfter(simdi),
    ));
  }
  for (final o in oturumlar) {
    if (!o.bas.isBefore(son0) || !o.bit.isAfter(bas0)) continue;
    satirlar.add(CizelgeSatiri(
      tur: CizelgeTuru.calisma,
      baslik: o.dersler.isEmpty ? 'Oturum' : 'Oturum: ${o.dersler.join(', ')}',
      ders: o.dersler.length == 1 ? o.dersler.single : '',
      bas: o.bas,
      bit: o.bit,
      girdiler: [
        for (final (i, b) in o.bolumler.indexed) CizelgeGirdisi(b, kaynak: i == o.bolumler.length - 1 ? 'uygulama ölçtü' : ''),
        if (o.bolumler.isEmpty) const CizelgeGirdisi('', kaynak: 'uygulama ölçtü'),
        if (kanitlar['kanit:oturum:${o.id}'] case final k?) CizelgeGirdisi(k.startsWith('foto:') ? 'Kanıt fotoğrafı var' : 'Kanıt yok'),
      ],
      oturumId: o.id,
    ));
  }
  for (final b in bloklar) {
    // Kaynağından okunan kopyalar (`oturum:…`, `ekran:…`) burada yinelenmez.
    if (b.id.contains(':') || !b.baslangic.isBefore(son0) || b.sonu.isBefore(bas0) || (b.bitis != null && !b.sonu.isAfter(bas0))) continue;
    satirlar.add(CizelgeSatiri(
      tur: b.tur,
      baslik: '${b.tur.ad}${(b.ders ?? '').isEmpty ? '' : ': ${b.ders}'}',
      ders: b.ders ?? '',
      bas: b.baslangic,
      bit: b.bitis,
      girdiler: [CizelgeGirdisi(b.aciklama, kaynak: b.kaynak.ekranda, blok: b)],
    ));
  }
  for (final n in notlar) {
    saatsiz.add(CizelgeSatiri(
      tur: CizelgeTuru.diger,
      baslik: n.tur == GunlukTuru.gun ? 'Günün notu' : [if (n.ders != null) n.ders!, n.tur.ad, if (n.konu != null) n.konu!].join(' · '),
      ders: n.ders ?? '',
      girdiler: [CizelgeGirdisi(n.metin, kaynak: n.kaynak.ad, not: n)],
    ));
  }
  final sirali = satirlar.indexed.toList()
    ..sort((a, b) {
      final z = a.$2.bas!.compareTo(b.$2.bas!);
      return z != 0 ? z : a.$1.compareTo(b.$1);
    });
  return [for (final (_, s) in sirali) s, ...saatsiz];
}

// --- Koça giden metin ---

String _iki(int n) => n.toString().padLeft(2, '0');
String _saat(DateTime t) => '${_iki(t.hour)}:${_iki(t.minute)}';
String _gunSaat(DateTime t, DateTime bugun) =>
    t.year == bugun.year && t.month == bugun.month && t.day == bugun.day ? _saat(t) : '${gunKisaAdlari[t.weekday - 1]} ${_saat(t)}';

const _guvenAdi = {1: 'zayıf', 2: 'orta', 3: 'güçlü'};

/// Çalışma ile etüt aynı ailedir: etüt içindeki oturum çelişki değildir.
CizelgeTuru _aile(CizelgeTuru t) => t == CizelgeTuru.etut ? CizelgeTuru.calisma : t;

bool _kesisir(CizelgeSatiri a, CizelgeSatiri b) => a.bas!.isBefore(b.sonu) && b.bas!.isBefore(a.sonu);

/// Aynı anda olamayacak iki satır. Telefon her şeyle çakışabilir (derste telefon kullanmak çelişki değil, bilgidir).
bool _celisir(CizelgeSatiri a, CizelgeSatiri b) =>
    _aile(a.tur) != _aile(b.tur) && a.tur != CizelgeTuru.telefon && b.tur != CizelgeTuru.telefon && _kesisir(a, b);

/// Dakika.
const _uzunBosluk = 45;
const _ogleArasi = 90;

/// [bas]–[son] arasının çizelgesi: satırlar, çelişkiler ve 45 dakikadan uzun bilinmeyen aralıklar. Ne işlendiği
/// yazılmamış dersler tek satıra iner (adları haftalık takvimde zaten gider); üstünde başka kayıt olan program
/// dersi yinelenmez. [planAyrintisi] false: [son] gününün etütleri içeriğiyle başka bölümde gidiyordur.
/// [bosluk] false: bilinmeyen aralıklar yazılmaz (eski gün sorulmaz).
String cizelgeMetni(List<CizelgeSatiri> satirlar, {required DateTime bas, required DateTime son, bool planAyrintisi = true, bool bosluk = true}) {
  final saatli = [for (final s in satirlar) if (s.bas != null && s.sonu.isAfter(bas) && !s.bas!.isAfter(son)) s]..sort((a, b) => a.bas!.compareTo(b.bas!));
  final saatsiz = [for (final s in satirlar) if (s.bas == null) s];
  final out = <String>[];
  String aralik(DateTime a, DateTime? b) => '${_gunSaat(a, son)}–${b == null ? '?' : _gunSaat(b, son)}';
  // Yazılmamış dersler: (ilk başlangıç, son bitiş, kaç satır).
  (DateTime, DateTime, int)? bos;
  void bosBitir() {
    if (bos case final b?) out.add('- ${aralik(b.$1, b.$2)} programda ${b.$3} ders, ne işlendiği yazılmadı');
    bos = null;
  }

  for (final s in saatli) {
    final celisen = [for (final o in saatli) if (!identical(o, s) && _celisir(s, o)) o];
    if (s.programda && s.calisma == null && s.girdiler.isEmpty && saatli.any((o) => !o.programda && _aile(o.tur) == _aile(s.tur) && _kesisir(o, s))) continue;
    if (s.tur == CizelgeTuru.ders && s.programda && s.girdiler.isEmpty && celisen.isEmpty) {
      if (bos != null && s.bas!.difference(bos!.$2).inMinutes > _ogleArasi) bosBitir();
      bos = bos == null ? (s.bas!, s.sonu, 1) : (bos!.$1, s.sonu, bos!.$3 + 1);
      continue;
    }
    bosBitir();
    final bugunku = s.calisma != null && !planAyrintisi && !s.bas!.isBefore(DateTime(son.year, son.month, son.day));
    final g = [
      for (final x in s.girdiler)
        if (!bugunku)
          [
            if (x.okul != null) '[${x.okul!.id}]' else if (x.blok != null) '[${x.blok!.id}]',
            if (x.metin.isNotEmpty) '${x.metin}${x.okul == null ? '' : _notEki(x.okul!)}',
            if (x.blok != null) '(${x.blok!.kaynak.ad}, ${_guvenAdi[x.blok!.guven] ?? 'orta'})',
          ].join(' '),
    ].where((x) => x.isNotEmpty).join('; ');
    out.add('- ${aralik(s.bas!, s.bit)} ${s.baslik}${g.isEmpty ? '' : ': $g'}'
        '${bugunku ? '' : s.calisma != null && s.bekliyor ? ' (planlıydı, sonucu belli değil)' : s.programda && s.girdiler.isEmpty ? ' (programda)' : ''}'
        '${celisen.isEmpty ? '' : ' · ÇELİŞKİ: ${celisen.map((o) => '${_saat(o.bas!)} ${o.baslik}').join(', ')}'}');
  }
  bosBitir();
  for (final s in saatsiz) {
    for (final x in s.girdiler) {
      final o = x.okul;
      if (o != null) out.add('- ${o.tarih.day == son.day && o.tarih.month == son.month ? '' : '${gunKisaAdlari[o.tarih.weekday - 1]} '}saati yok, ${s.baslik}: [${o.id}] ${x.metin}${_notEki(o)}');
    }
  }

  if (!bosluk) return out.join('\n');
  // Bilinmeyen aralıklar. Telefon kullanımı "ne yapıyordu" sorusunu cevaplamaz, boşluğu kapatmaz.
  final bosluklar = <String>[];
  var imlec = bas;
  for (final s in saatli) {
    if (s.tur == CizelgeTuru.telefon || s.calisma?.durum == PlanDurumu.yapilmadi) continue;
    if (s.bas!.difference(imlec).inMinutes > _uzunBosluk) bosluklar.add(aralik(imlec, s.bas));
    if (s.sonu.isAfter(imlec)) imlec = s.sonu;
  }
  if (son.difference(imlec).inMinutes > _uzunBosluk) bosluklar.add(aralik(imlec, son));
  return [...out, if (bosluklar.isNotEmpty) 'Bilinmeyen aralıklar (uydurma, uygun anda sor): ${bosluklar.join(', ')}'].join('\n');
}
