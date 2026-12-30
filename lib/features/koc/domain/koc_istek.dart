/// Koç isteğinin kurucusu (saf Dart): hangi mesajlar, hangi roller, hangi bloklar.
library;

import 'coach_model.dart';
import 'gun_raporu.dart' show kocRaporKaynagi, kocRaporKisaHali;
import 'koc_dosya.dart';
import 'koc_gizli.dart';
import 'koc_sicak.dart' show sicakPencere;
import 'koc_sistem_istemi.dart';
import 'koc_sohbet_ozeti.dart';
import 'koc_web.dart' show kaynaklariKisalt;
import 'koc_zaman.dart';

/// Koçun bir turda yaptıklarını gösteren mesajın kaynağı (`koc_sohbet.kaynak`).
const kocIslemKaynagi = 'islem';

class KocMesaj {
  const KocMesaj({required this.id, required this.rol, required this.metin, required this.zaman, this.kaynak = 'ben', this.model, this.kanal = anaKanal, this.ekler = const []});
  final String id;

  /// `ogrenci` | `koc` | `ikinci_gorus`.
  final String rol;
  final String metin;
  final DateTime zaman;
  final String kaynak;
  final String? model;

  /// Sohbet kanalı: [anaKanal] ya da `koc_kanallar.id`.
  final String kanal;

  /// Ekli fotoğraflar: medya köküne göre göreli yollar (`koc/…`).
  final List<String> ekler;
}

/// Ek yollarının metinde görünen biçimi: koç bunu `ek_soru_kaydet`/`not_ekle`/`dosya_ac`
/// araçlarına verir. Kaydı olan dosya ([dosyalar]) adı, türü ve boyutuyla yazılır.
String eklerMetni(List<String> ekler, [Map<String, KocDosya> dosyalar = const {}]) => [
      for (final e in ekler) dosyalar[e]?.etiket ?? '[Ekli fotoğraf: $e]',
    ].join('\n');

/// Ana kanalın kimliği (satırı yok; `koc_sohbet.kanal` varsayılanı).
const anaKanal = 'ana';

/// Sesli sohbetteki mesajın değişen bölümüne girer (duran kısma dokunmaz).
const sesliBaglam = 'Sesli konuşuyorsunuz: mesaj konuşmadan yazıya çevrildi, cevabın okunacak. Bir iki kısa cümle; liste, tablo, formül yok.';

class HakkimdaSatiri {
  const HakkimdaSatiri({required this.id, required this.metin, this.tur = 'olgu', this.sira = 0});
  final String id;
  final String metin;
  final String tur;
  final int sira;
}

String _hakkimdaBlogu(List<HakkimdaSatiri> h) {
  final s = [...h]..sort((a, b) => a.sira.compareTo(b.sira));
  if (s.isEmpty) return '## Hakkımda\n(henüz kayıt yok)';
  return '## Hakkımda\n${s.map((x) => '- ${x.metin}').join('\n')}';
}

/// Koça gösterilebilecek mesajlar, zaman sırasıyla: ikinci görüş, uygulamanın kendi yazdıkları ve
/// gizliler çıkar. Gizlenen öğrenci mesajının hemen ardından gelen koç yanıtları da atılır (soruyu
/// ele verir).
List<KocMesaj> uygunMesajlar(List<KocMesaj> gecmis, GizliKume gizli) => [
      for (final x in _uygun(gecmis, gizli))
        if (x.kaynak != kocIslemKaynagi) x,
    ];

/// [uygunMesajlar] ile aynı, koçun "yaptıklarım" satırlarıyla birlikte.
List<KocMesaj> _uygun(List<KocMesaj> gecmis, GizliKume gizli) {
  final sirali = [for (final (i, m) in gecmis.indexed) (i, m)]
    // Dart sıralaması kararlı değildir: aynı saniyedeki soru ve cevap yer değiştirmesin.
    ..sort((a, b) {
      final z = a.$2.zaman.compareTo(b.$2.zaman);
      return z != 0 ? z : a.$1.compareTo(b.$1);
    });
  final uygun = <KocMesaj>[];
  var gizliSoruSonrasi = false;
  for (final (_, m) in sirali) {
    if (m.rol != 'ogrenci' && m.rol != 'koc') continue;
    final gizli1 = gizli.gizliMi('koc_sohbet', m.id);
    if (m.rol == 'ogrenci') {
      gizliSoruSonrasi = gizli1;
      if (!gizli1) uygun.add(m);
    } else if (!gizli1 && !gizliSoruSonrasi && m.kaynak != 'yerel') {
      final metin = m.kaynak == kocRaporKaynagi ? kocRaporKisaHali : kaynaklariKisalt(m.metin);
      uygun.add(metin == m.metin ? m : KocMesaj(id: m.id, rol: m.rol, metin: metin, zaman: m.zaman, kaynak: m.kaynak, model: m.model, kanal: m.kanal, ekler: m.ekler));
    }
  }
  return uygun;
}

/// Ana sohbet isteği. Gizli satırlar ve `ikinci_gorus` mesajları atılır; son mesajlar olduğu gibi
/// ([pencereBasi]), öncesi [ozetler] ile gider; [yavas] seyrek değişen, [ozet] her istekte değişen bağlamdır; ardışık aynı roller birleşir; ilk ve son tur `user`
/// olur (sondaki koç mesajları, ilk öğrenci mesajından öncekiler atılır). Her öğrenci mesajı ne zaman
/// yazıldığını taşır. [kurallar] verilirse koçun kuralları yerine o gider (genel sohbet).
/// [web]: kurallardaki okuma listesinde web araması var. [onbelleksiz]: [KocIstek.onbelleksiz].
/// [pencereIlk]: önbellek sıcakken son isteğin ilk mesajı; pencere kaymaz ([sicakPencere]).
/// [pencere]: yalnız son bu kadar mesaj gider, öncesinin özeti de gitmez (güçlü modele dar istek).
/// [sohbetAraci]: istekte `sohbet_oku` var; eski özetler ona yönlendirebilir.
KocIstek kocIstekKur({
  required List<KocMesaj> gecmis,
  required String ozet,
  String yavas = '',
  bool birSaat = false,
  List<HakkimdaSatiri> hakkimda = const [],
  GizliKume gizli = const GizliKume.bos(),
  String? ekBaglam,
  Map<String, KocDosya> dosyalar = const {},
  Map<String, String> ozetler = const {},
  String? proje,
  String? yonerge,
  String? kurallar,
  bool sohbetAraci = true,
  bool web = true,
  bool onbelleksiz = false,
  String? pencereIlk,
  bool kucuk = false,
  bool devredilir = false,
  int? pencere,
  YerelSaat yerel = cihazSaati,
}) {
  final hepsi = _uygun(gecmis, gizli);
  final uygun = [for (final m in hepsi) if (m.kaynak != kocIslemKaynagi) m];
  final bas = pencere != null
      ? (uygun.length > pencere ? uygun.length - pencere : 0)
      : sicakPencere(uygun, pencereIlk, adim: pencereAdimi) ?? pencereBasi(uygun);
  final ilkId = uygun.isEmpty ? null : uygun[bas].id;

  final turlar = <KocTur>[];
  void turEkle(String rol, String metin, [List<String> ekler = const []]) {
    if (turlar.isNotEmpty && turlar.last.rol == rol) {
      final onceki = turlar.removeLast();
      turlar.add(KocTur(rol, '${onceki.metin}\n\n$metin', ekler: [...onceki.ekler, ...ekler]));
    } else {
      turlar.add(KocTur(rol, metin, ekler: ekler));
    }
  }

  DateTime? oncekiOgrenci;
  final bildirimler = <DateTime>[];
  final yapilanlar = <String>[];
  var pencerede = false;
  for (final m in hepsi) {
    if (m.id == ilkId) pencerede = true;
    if (m.kaynak == kocIslemKaynagi) {
      yapilanlar.addAll([for (final s in m.metin.split('\n')) if (s.trim().isNotEmpty) s.replaceFirst(RegExp(r'^[•\s]+'), '').trim()]);
      continue;
    }
    if (m.rol == 'koc') {
      if (m.kaynak == 'bildirim') bildirimler.add(m.zaman);
      if (pencerede) turEkle('assistant', m.metin);
      continue;
    }
    if (pencerede) {
      final satir = zamanSatiri(m.zaman, onceki: oncekiOgrenci, bildirimler: bildirimler, yapilanlar: yapilanlar, yerel: yerel);
      // Ekler metinde yol olarak yazar; görselleri yalnız son kullanıcı turunda gider (çağıran yükler).
      final metin = [
        satir,
        if (m.metin.isNotEmpty) zamanTaklitsiz(m.metin),
        if (m.ekler.isNotEmpty) eklerMetni(m.ekler, dosyalar),
      ].join('\n');
      turEkle('user', metin, m.ekler);
    }
    oncekiOgrenci = m.zaman;
    bildirimler.clear();
    yapilanlar.clear();
  }
  while (turlar.isNotEmpty && turlar.first.rol != 'user') {
    turlar.removeAt(0);
  }
  while (turlar.isNotEmpty && turlar.last.rol != 'user') {
    turlar.removeLast();
  }
  final hak = [for (final h in hakkimda) if (!gizli.gizliMi('koc_hakkimda', h.id)) h];
  final ek = (ekBaglam ?? '').trim();
  final ogeler = pencere != null ? const <KocOzetOgesi>[] : ozetlenecekler(uygun, bas);
  final eski = pencere != null ? '' : ozetBolumu(ogeler, ozetler, dahaEski: bas - ogeler.length * pencereAdimi, arac: sohbetAraci, yerel: yerel);
  return KocIstek(
    kurallar: kurallar ?? (yonerge == null && web ? kocSistemIstemi : kocKurallari(yonerge, web)),
    proje: proje,
    birSaat: birSaat,
    yavas: [
      _hakkimdaBlogu(hak),
      if (yavas.isNotEmpty) yavas,
      if (eski.isNotEmpty) eski,
    ].join('\n\n'),
    degisken: [
      ozet,
      if (ek.isNotEmpty) '## Ek bağlam\n$ek',
    ].join('\n\n'),
    mesajlar: turlar,
    pencereIlk: ilkId,
    onbelleksiz: onbelleksiz,
    kucuk: kucuk,
    devredilir: devredilir,
  );
}

/// İkinci görüş: GEÇMİŞSİZ bağımsız istek (özet + öğrencinin son sorusu). Gizli olmayan olgular gider.
KocIstek kocIkinciGorusIstekKur({
  required String soru,
  required String ozet,
  List<HakkimdaSatiri> hakkimda = const [],
  GizliKume gizli = const GizliKume.bos(),
}) {
  final hak = [for (final h in hakkimda) if (!gizli.gizliMi('koc_hakkimda', h.id)) h];
  return KocIstek(
    kurallar: kocIkinciGorusIstemi,
    degisken: '${_hakkimdaBlogu(hak)}\n\n$ozet',
    mesajlar: [KocTur('user', soru)],
    tekSefer: true,
  );
}
