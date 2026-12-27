/// Koçun zaman farkındalığı (saf Dart): mesajların ne zaman yazıldığı ve arada ne kadar geçtiği.
///
/// Kurallar:
/// - Saat KAYITTA değil yalnız istekte metne eklenir; ekrandaki mesaj değişmez.
/// - Satır yalnız geçmişe bakar ("önceki mesajdan 3 saat sonra"), "şimdi"ye göre yazılmaz: aynı
///   mesaj her istekte aynı baytları verir ve Claude önbelleği bozulmaz.
/// - Koç mesajlarına saat KONMAZ (model kendi cevabına da saat yazmaya başlar); koçun kendi yazdığı
///   bildirimlerin saati, ardından gelen öğrenci mesajının satırında söylenir.
library;

const _gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const _gunKisa = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const _ayKisa = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];

/// Bir anı ekrandaki saate çevirir. Varsayılan telefonun saat dilimi; testte başka dilim verilir.
typedef YerelSaat = DateTime Function(DateTime an);

DateTime cihazSaati(DateTime an) => an.toLocal();

String _iki(int n) => n.toString().padLeft(2, '0');

/// "2026-12-26" (araçların beklediği biçim).
String gunMetni(DateTime yerel) => '${yerel.year}-${_iki(yerel.month)}-${_iki(yerel.day)}';

/// "21:45"
String saatEtiketi(DateTime yerel) => '${_iki(yerel.hour)}:${_iki(yerel.minute)}';

/// "2026-12-26 Cumartesi 21:45"
String tarihSaatMetni(DateTime yerel) => '${gunMetni(yerel)} ${_gunler[yerel.weekday - 1]} ${saatEtiketi(yerel)}';

/// İki anın TAKVİM günü farkı (saat değil): 23:50 ile 00:10 arası 1 gündür. Yaz saati geçişinden
/// etkilenmez.
int gunFarki(DateTime once, DateTime sonra) =>
    DateTime.utc(sonra.year, sonra.month, sonra.day).difference(DateTime.utc(once.year, once.month, once.day)).inDays;

/// "1 dakikadan az", "25 dk", "3 sa 10 dk", "2 gün 4 sa".
String gecenSure(Duration d) {
  if (d.inMinutes < 1) return '1 dakikadan az';
  if (d.inHours < 1) return '${d.inMinutes} dk';
  if (d.inDays < 1) {
    final dk = d.inMinutes % 60;
    return dk == 0 ? '${d.inHours} sa' : '${d.inHours} sa $dk dk';
  }
  final sa = d.inHours % 24;
  return sa == 0 ? '${d.inDays} gün' : '${d.inDays} gün $sa sa';
}

/// Bu kadar ya da daha kısa aralar yazılmaz (akan sohbet; saatler zaten görünür).
const _kisaAra = Duration(minutes: 10);

/// Öğrenci mesajının başına giden satır. [onceki]: öğrencinin bir önceki mesajı.
/// [bildirimler]: arada koçun kendiliğinden yazdıkları. [yapilanlar]: arada koçun uygulamada yaptıkları.
String zamanSatiri(
  DateTime an, {
  DateTime? onceki,
  List<DateTime> bildirimler = const [],
  List<String> yapilanlar = const [],
  YerelSaat yerel = cihazSaati,
}) {
  final y = yerel(an);
  final parcalar = <String>[tarihSaatMetni(y)];
  if (onceki != null) {
    final ara = an.difference(onceki);
    // Telefonun saati geri alındıysa fark eksi çıkar: uydurma ara yazılmaz.
    if (ara > _kisaAra) parcalar.add('öğrencinin önceki mesajından ${gecenSure(ara)} sonra');
  }
  if (bildirimler.isNotEmpty) {
    parcalar.add('arada sen kendiliğinden yazdın: ${[
      for (final b in bildirimler) gunFarki(yerel(b), y) == 0 ? saatEtiketi(yerel(b)) : tarihSaatMetni(yerel(b)),
    ].join(', ')}');
  }
  if (yapilanlar.isNotEmpty) parcalar.add('arada uygulamada yaptıkların: ${yapilanlar.join('; ')}');
  return '<zaman>${parcalar.join(' · ')}</zaman>';
}

final _kapali = RegExp(r'<\s*zaman\s*>.*?<\s*/\s*zaman\s*>[ \t]*\n?', dotAll: true, caseSensitive: false);
final _etiket = RegExp(r'<(\s*/?\s*(?:zaman|kayit|hakkimda))', caseSensitive: false);

/// Koç yanıtına sızan saat satırını siler (kapanmamış olan da: akış yarıda).
String zamanSatirsiz(String metin) {
  if (!metin.contains('<')) return metin;
  return metin.replaceAll(_kapali, '').replaceAll(RegExp(r'<zaman\b[^\n]*\n?', caseSensitive: false), '');
}

/// Öğrencinin yazdığı ya da bir dosyadan gelen metin uygulamanın etiketlerini (saat satırı, kayıt,
/// öneri) TAKLİT edemez.
String zamanTaklitsiz(String metin) => metin.contains('<') ? metin.replaceAllMapped(_etiket, (m) => '‹${m[1]}') : metin;

/// "Şu an" bölümüne giren sohbet zamanları.
String sohbetZamani({
  required DateTime simdi,
  DateTime? oncekiMesaj,
  DateTime? ilkMesaj,
  int bugunkuMesaj = 0,
  YerelSaat yerel = cihazSaati,
  Duration? dilim,
}) {
  final y = yerel(simdi);
  final kayma = dilim ?? y.timeZoneOffset;
  final isaret = kayma.isNegative ? '-' : '+';
  final satirlar = <String>[
    'UTC$isaret${_iki(kayma.inHours.abs())}:${_iki(kayma.inMinutes.abs() % 60)}, bütün saatler yerel.',
  ];
  if (oncekiMesaj == null) {
    satirlar.add('Bu, bu sohbetteki ilk mesajı.');
  } else {
    final o = yerel(oncekiMesaj);
    final ara = simdi.difference(oncekiMesaj);
    final gun = gunFarki(o, y);
    satirlar.add('Bu sohbetteki önceki mesajı: ${tarihSaatMetni(o)}'
        '${ara.isNegative ? '' : ' (${gecenSure(ara)} önce${gun == 1 ? ', dün' : gun > 1 ? ', $gun gün önce' : ''})'}. Bugün bu sohbete $bugunkuMesaj mesaj yazdı.');
    if (ilkMesaj != null && gunFarki(yerel(ilkMesaj), y) > 0) satirlar.add('Sohbet ${gunMetni(yerel(ilkMesaj))} günü başladı.');
  }
  return satirlar.join('\n');
}

/// Önbellek bir saat mi tutulsun: bir saatlik yazma 2, beş dakikalık 1,25 kat ücretlidir. Mesaj
/// araları genelde 5 dakika ile 1 saat arasındaysa bir saat ucuzdur; ya hep çok sık ya da hep çok
/// seyrek yazan öğrencide beş dakika. [mesajlar]: öğrencinin son mesajlarının zamanları, sırayla.
bool birSaatOnbellek(List<DateTime> mesajlar) {
  if (mesajlar.length < 6) return true;
  var bes = 0, saat = 0;
  for (var i = 1; i < mesajlar.length; i++) {
    final a = mesajlar[i].difference(mesajlar[i - 1]);
    if (a > const Duration(minutes: 5)) bes++;
    if (a > const Duration(minutes: 60)) saat++;
  }
  return saat < 0.615 * bes;
}

// --- Ekrandaki etiketler ---

/// Gün ayırıcı: "Bugün", "Dün", "22 Aralık Salı", başka yılda "3 Mart 2025".
String gunEtiketi(DateTime yerel, DateTime simdi) {
  final fark = gunFarki(yerel, simdi);
  if (fark == 0) return 'Bugün';
  if (fark == 1) return 'Dün';
  if (yerel.year != simdi.year) return '${yerel.day} ${_aylar[yerel.month - 1]} ${yerel.year}';
  return '${yerel.day} ${_aylar[yerel.month - 1]} ${_gunler[yerel.weekday - 1]}';
}

/// Sohbet listesindeki kısa zaman: bugün "21:45", dün "Dün", bu hafta "Sal", sonra "22 Ara".
String listeZamani(DateTime yerel, DateTime simdi) {
  final fark = gunFarki(yerel, simdi);
  if (fark <= 0) return saatEtiketi(yerel);
  if (fark == 1) return 'Dün';
  if (fark < 7) return _gunKisa[yerel.weekday - 1];
  if (yerel.year != simdi.year) return '${yerel.day} ${_ayKisa[yerel.month - 1]} ${yerel.year}';
  return '${yerel.day} ${_ayKisa[yerel.month - 1]}';
}

/// Sohbet listesinin öbekleri.
String listeObegi(DateTime yerel, DateTime simdi) {
  final fark = gunFarki(yerel, simdi);
  if (fark <= 0) return 'Bugün';
  if (fark == 1) return 'Dün';
  if (fark < 7) return 'Son 7 gün';
  if (fark < 30) return 'Son 30 gün';
  return 'Daha eski';
}
