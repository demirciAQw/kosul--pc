/// Bir mesajı hangi model cevaplar (saf Dart). Kararı TELEFON verir; Claude'a sorulmaz.
///
/// Küçük model (Haiku) token başına yaklaşık yirmide bir tutar. Günlük konuşmayı, kayıt tutmayı ve
/// raporu hazır soruları o cevaplar; soru çözümü, konu anlatımı, plan ve ağır konular güçlü modele gider.
/// Küçük model bir mesajı kendine zor bulursa hiçbir şey yazmadan devreder ([kocDevretAdi]).
library;

import '../../claude_api/domain/claude_request.dart' show ClaudeToolDef;
import 'koc_rehber.dart';
import 'koc_secim.dart';

/// Ayarlar > Koç > Harcama.
enum KocDuzeni {
  ucuz('ucuz', 'En ucuz'),
  dengeli('dengeli', 'Dengeli'),
  guclu('guclu', 'Hep güçlü');

  const KocDuzeni(this.anahtar, this.ad);
  final String anahtar;
  final String ad;

  static KocDuzeni coz(Object? a) => values.where((d) => d.anahtar == a).firstOrNull ?? KocDuzeni.dengeli;
}

/// Üzgün ya da zor durumdaki öğrenci: hangi düzen seçili olursa olsun güçlü modele gider.
final _agir = kokler(
    r'uzgun|uzul|mutsuz|moral|agl[ai]|bunal|korku|panik|kaygi|endise|yalniz(?:im|lik)|dayanam|tuken|bikt|nefret|umudum|umutsuz|caresiz|intihar|olmek|olsem|oleyim|oldur|yasamak|hayattan|canima kiy|kendimi kes|jilet|zarar ver|siddet|taciz|istismar|zorba|dov(?:d|u)|kimse(?:m yok|ye anlat| beni)|yemek yemi|ac kal|kusu|kustu|zayifla|kilo ver|kavga|vefat|kaybett|cenaze|hastane|depres|psikolo|kotu his|kotuyum|berbat|sucluluk|degersiz|ise yaram|becerem');

/// Düşünmek isteyen işler: anlatma, çözümleme, plan, uzun yazı.
final _zor = kokler(
    r'plan|program (?:yap|hazirla|cikar)|duzen kur|strateji|yetis|onceli|nasil calis|hafta ?son|haftalik|anlat(?!t)|acikla|ozetle|neden|niye|nasil(?!s| gid| gec)|ne demek|farki|ornek ver|ispat|kanit|hesapla|yorumla|analiz|degerlendir|karsilastir|durumum|gidisat|kod |kodu|kodla|makale|kompozisyon|hikaye yaz|siir yaz|mektup|python|arastir');

/// Okulda, DYK'da ya da etütte ne yapıldığını anlatan söz ve onu soran koç mesajı. Bu kayıt koçun en önemli
/// verisidir: ders ders doğru yazılsın diye güçlü modele gider (küçük modelin bu işteki doğruluğu denenmedi).
final _gunAnlatimi = kokler(
    r'isledi|islemis|gorduk|okulda|dersinde|derste |dyk ?(?:da|de)|etutte|(?:matematik|geometri|fizik|kimya|biyoloji|turkce|edebiyat|tarih|cografya|felsefe|ingilizce|almanca|inkilap|din)(?:te|ta|de|da)(?: |$)');

/// "edebiyatta ne yapayım", "yarın okulda ne var": anlatmıyor, soruyor. "itme bitti, ne yapayım" ikisidir, kayıt önce gelir.
final _gunSoran = kokler(r'ne (?:yapa|calisa|var|oku|coz)');
final _gecmis = RegExp(r'[dt][iu]k?(?:[^a-z]|$)');
final _gunSorusu = kokler(r'ne (?:isledi|yaptiniz)|hangi derste|dyk\w* nasil gecti|ne calistin');

/// Çözülen sorunun ardından gelen söz: soruyu çözen model sürdürür.
final _soruDevami = kokler(r'anla(?:m|yam)|tekrar|bir daha|emin mi|yanlis|olmadi|cikmad|bulam|peki|adim|cevap|[abcde](?: |$)|[abcde] (?:sikki|mi )');

/// Zor bir şey yazıldıktan sonra konuşma bu kadar süre güçlü modelde kalır.
const agirSurer = Duration(hours: 12);

/// Bundan uzun mesajda birden çok istek ya da ayrıntı vardır.
const kolayEnUzun = 280;

/// Üzgün ya da zor durumdaki öğrenci: şimdiki ya da son mesajlarından biri.
bool zorDurumda(String mesaj, [Iterable<String> oncekiler = const []]) =>
    _agir.hasMatch(sadeHarf(mesaj)) || oncekiler.any((o) => _agir.hasMatch(sadeHarf(o)));

/// Okulda, DYK'da ya da etütte ne yaptığını anlatıyor (soru sormuyor).
bool yaptiginiAnlatiyor(String mesaj) {
  final m = sadeHarf(mesaj);
  return !mesaj.contains('?') && _gunAnlatimi.hasMatch(m) && _gecmis.hasMatch(m) && !_gunSoran.hasMatch(m);
}

/// true: küçük model. [ekler]: mesajla gelen dosyalar. [oncekiler]: öğrencinin [agirSurer] içindeki son mesajları.
/// [soruda]: az önce soru çözülüyordu. [sonKoc]: koçun son sözü.
bool kucukModelMi(KocDuzeni duzen, String mesaj, {List<String> ekler = const [], Iterable<String> oncekiler = const [], bool soruda = false, String sonKoc = ''}) {
  if (duzen == KocDuzeni.guclu) return false;
  final m = sadeHarf(mesaj);
  if (_agir.hasMatch(m) || oncekiler.any((o) => _agir.hasMatch(sadeHarf(o)))) return false;
  if (duzen == KocDuzeni.ucuz) return true;
  if (soruda && _soruDevami.hasMatch(m)) return false;
  if (_gunAnlatimi.hasMatch(m) && (!_gunSoran.hasMatch(m) || _gecmis.hasMatch(m)) || _gunSorusu.hasMatch(sadeHarf(sonKoc))) return false;
  return ekler.isEmpty && mesaj.length <= kolayEnUzun && !_zor.hasMatch(m) && !gerekenler(mesaj).rehber.contains(KocRehberi.soru);
}

const kocDevretAdi = 'devret';

/// Küçük modelin isteğinin sonuna eklenen kural. "En ucuz" düzende yalnız zor durumdaki öğrenci devredilir.
String devretKurali(KocDuzeni duzen, {required bool genel}) {
  if (duzen != KocDuzeni.ucuz) return genel ? _genelDevretKurali : _kocDevretKurali;
  return '## Handing over\n'
      'If the student seems to be in distress or in danger, write nothing and call ${genel ? 'devret' : 'oku {"ad":"devret"}'} at once: a stronger model takes the message. Otherwise answer yourself and do not mention this.';
}

const _kocDevretKurali = '## Handing over\n'
    'A stronger model can take this message. If answering it well needs solving a question, explaining a hard topic, a plan over several days or weighing many records, '
    'or if the student seems to be in distress, write nothing and call oku {"ad":"devret"} at once. Otherwise answer yourself and do not mention this.';

const _genelDevretKurali = '## Handing over\n'
    'A stronger model can take this message. If answering it well needs careful reasoning, code, maths, a long piece of writing, facts you are not sure of that the web will not settle, '
    'or if the student seems to be in distress, write nothing and call devret at once. Otherwise answer yourself and do not mention this.';

final kocDevretAraci = ClaudeToolDef(
  name: kocDevretAdi,
  description: 'Hand this message to the stronger model. Write no text before it.',
  inputSchema: const {'type': 'object', 'properties': <String, Object?>{}, 'required': <String>[], 'additionalProperties': false},
);

/// Güçlü modele yalnız işin gerektirdiği gider: soru çözerken bilgi deposu ve eski konuşma gitmez.
bool bilgisizMi(KocSecimi s) => s.rehber.contains(KocRehberi.soru) && !s.rehber.contains(KocRehberi.plan);

/// Bilgisiz istekte olduğu gibi giden son mesajlar.
const darPencere = 6;

/// Küçük modele tam metin giden ek raporlar: ucuzdur ve bir okuma isteğini önler.
const kucukRaporlar = {KocRaporu.yapilacaklar, KocRaporu.calisma, KocRaporu.konular, KocRaporu.gunluk};
