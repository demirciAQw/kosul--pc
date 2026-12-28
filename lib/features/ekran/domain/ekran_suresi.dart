/// Ekran süresi: telefonun kendi kullanım kaydından, gün boyu ve ayrıca etüt ile çalışma oturumu
/// sırasında hangi uygulamaya kaç dakika bakıldığı. Saf Dart. Platforma özgü okuma
/// [EkranSuresiKaynagi] arkasındadır (Android: UsageStats; iOS'ta şimdilik yok).
library;

import 'dart:convert';

import '../../takvim/domain/takvim.dart';

class UygulamaSuresi {
  const UygulamaSuresi({required this.ad, required this.dk, this.paket});
  final String ad;
  final int dk;
  final String? paket;

  Map<String, Object?> toJson() => {'ad': ad, 'dk': dk};
}

abstract interface class EkranSuresiKaynagi {
  /// Bu cihazda ölçülebilir mi (Android).
  bool get destekleniyor;
  Future<bool> izinVarMi();

  /// Kullanım erişimi ayarını açar (öğrenci izni orada verir).
  Future<bool> izinAc();

  /// Koçum'un "Uygulama bilgisi" sayfasını açar (Android 13+ kısıtlı ayarlar buradan açılır).
  Future<bool> uygulamaBilgisiAc();

  /// Aralıktaki ön plan süreleri (30 sn altı ve Koçum hariç). İzin yoksa null.
  Future<List<UygulamaSuresi>?> kullanim(DateTime bas, DateTime bit);
}

/// Desteklenmeyen platform (iOS, masaüstü, test).
class OlcumsuzEkranSuresi implements EkranSuresiKaynagi {
  const OlcumsuzEkranSuresi();
  @override
  bool get destekleniyor => false;
  @override
  Future<bool> izinVarMi() async => false;
  @override
  Future<bool> izinAc() async => false;
  @override
  Future<bool> uygulamaBilgisiAc() async => false;
  @override
  Future<List<UygulamaSuresi>?> kullanim(DateTime bas, DateTime bit) async => null;
}

/// Ölçülecek aralık. [baglam]: etut | oturum | gun.
class OlcumAraligi {
  const OlcumAraligi({required this.bas, required this.bit, required this.baglam, required this.etiket});
  final DateTime bas;
  final DateTime bit;
  final String baglam;
  final String etiket;

  /// Kayıt kimliği: aynı aralık yeniden ölçülünce üstüne yazılır.
  String get id => '$baglam:${bas.millisecondsSinceEpoch ~/ 1000}';
}

/// Android ayrıntılı kullanım kaydını yalnız birkaç gün tutar: daha eskisi eksik çıkar, ölçülmez.
const olculenGecmisGun = 3;

/// Bugün (şimdiye kadar) ve ölçülmemiş son günler. [olculen]: kayıtlı gün ölçümleri (kimlik →
/// bitiş); tamamı ölçülmüş gün yeniden okunmaz.
List<OlcumAraligi> gunAraliklari({required DateTime simdi, required Map<String, DateTime> olculen}) => [
      for (var i = olculenGecmisGun; i >= 0; i--)
        if (_gunAraligi(simdi, i) case final a when a.bit.isAfter(a.bas) && !(i > 0 && olculen[a.id] == a.bit)) a,
    ];

OlcumAraligi _gunAraligi(DateTime simdi, int once) {
  final son = DateTime(simdi.year, simdi.month, simdi.day - once + 1);
  return OlcumAraligi(
      bas: DateTime(simdi.year, simdi.month, simdi.day - once), bit: once == 0 ? simdi : son, baglam: 'gun', etiket: 'Gün');
}

/// Bugünün ve dünün etütleri (başlamış olanlar, şimdiye kadar) ve verilen oturumlar.
List<OlcumAraligi> olcumAraliklari({
  required List<TakvimKalemi> takvim,
  required List<(DateTime, DateTime)> oturumlar,
  required DateTime simdi,
}) {
  final out = <OlcumAraligi>[];
  for (final gunFarki in [1, 0]) {
    final gun = DateTime(simdi.year, simdi.month, simdi.day - gunFarki);
    for (final k in takvim) {
      if (k.tur != TakvimTuru.etut || !k.gunde(gun.weekday)) continue;
      final bas = gun.add(Duration(minutes: k.baslangicDk));
      var bit = gun.add(Duration(minutes: k.baslangicDk + k.sureDk));
      if (!bas.isBefore(simdi)) continue;
      if (bit.isAfter(simdi)) bit = simdi;
      if (bit.difference(bas).inMinutes < 5) continue;
      out.add(OlcumAraligi(bas: bas, bit: bit, baglam: 'etut', etiket: k.baslik));
    }
  }
  for (final (b, e) in oturumlar) {
    if (e.difference(b).inMinutes < 5) continue;
    out.add(OlcumAraligi(bas: b, bit: e, baglam: 'oturum', etiket: 'Çalışma oturumu'));
  }
  return out;
}

/// Kaydedilmiş ölçüm.
class EkranOlcumu {
  const EkranOlcumu({required this.id, required this.bas, required this.bit, required this.toplamDk, required this.uygulamalar, required this.baglam});
  final String id;
  final DateTime bas;
  final DateTime bit;
  final int toplamDk;
  final List<UygulamaSuresi> uygulamalar;
  final String baglam;

  static List<UygulamaSuresi> uygulamaAyristir(String s) {
    try {
      final j = jsonDecode(s);
      if (j is! List) return const [];
      return [
        for (final x in j)
          if (x is Map && x['ad'] is String && x['dk'] is num) UygulamaSuresi(ad: x['ad'] as String, dk: (x['dk'] as num).toInt()),
      ];
    } on FormatException {
      return const [];
    }
  }
}

String _saat(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String ekranSureMetni(int dk) => dk < 60 ? '$dk dk' : dk % 60 == 0 ? '${dk ~/ 60} sa' : '${dk ~/ 60} sa ${dk % 60} dk';

/// Bir günün toplamı: "27.12 (00:00–11:46, gün sürüyor): 1 sa 52 dk; Instagram 45 dk, …"
String _gunSatiri(EkranOlcumu o, int uygulama, DateTime simdi) {
  final bitti = !o.bit.isBefore(DateTime(o.bas.year, o.bas.month, o.bas.day + 1));
  final bugun = o.bas.year == simdi.year && o.bas.month == simdi.month && o.bas.day == simdi.day;
  return '- ${o.bas.day}.${o.bas.month}${bitti ? '' : ' (${bugun ? '00:00–${_saat(o.bit)}, gün sürüyor' : 'yalnız ${_saat(o.bit)} saatine kadar ölçüldü'})'}: ${ekranSureMetni(o.toplamDk)}'
      '${o.uygulamalar.isEmpty ? '' : '; ${o.uygulamalar.take(uygulama).map((u) => '${u.ad} ${ekranSureMetni(u.dk)}').join(', ')}'}';
}

/// İzin kapalıyken ve ölçüm henüz yokken koça giden satırlar: koç "veri yok" deyip süreyi
/// öğrenciye yazdırmasın, nedenini söylesin.
const ekranIzinYokMetni = 'Kullanım erişimi izni KAPALI; hangi uygulamada ne kadar kaldığını göremiyorsun. Sorarsa bunu söyle: '
    'Koçum\'da Ayarlar > Ekran süresi > Aç ile izin verince görürsün.';
const ekranOlcumYokMetni = 'İzin açık ama telefon henüz kullanım kaydı vermedi. Sorarsa bunu söyle; biraz sonra yeniden denesin.';

/// Koç bağlamı: bugün ve dün, son günlerin ortalaması, sonra etüt ve oturum ölçümleri (en çok
/// [sinir]). Eski günler `tablo_oku` ile (boş zaman tablosu). Ölçüm yoksa boş metin.
String ekranOzeti(List<EkranOlcumu> l, {required DateTime simdi, int sinir = 5}) {
  if (l.isEmpty) return '';
  final hepsi = l.toList()..sort((a, b) => b.bas.compareTo(a.bas));
  final gunler = [for (final o in hepsi) if (o.baglam == 'gun') o];
  final s = [for (final o in hepsi) if (o.baglam != 'gun') o];
  return [
    if (gunler.isNotEmpty) 'Gün toplamı ve en çok kullanılan uygulamalar (Koçum ve ana ekran hariç):',
    for (final o in gunler.take(2)) _gunSatiri(o, 4, simdi),
    if ([for (final o in gunler.take(7)) if (o.bas.day != simdi.day) o.toplamDk] case final l when l.length >= 3)
      '- önceki ${l.length} günün ortalaması: ${ekranSureMetni(l.reduce((a, b) => a + b) ~/ l.length)}',
    if (gunler.isNotEmpty && s.isNotEmpty) 'Etüt ve oturum sırasında:',
    for (final o in s.take(sinir))
      '- ${o.baglam == 'etut' ? 'Etüt' : 'Oturum'} ${o.bas.day}.${o.bas.month} ${_saat(o.bas)}–${_saat(o.bit)} '
          '(${o.bit.difference(o.bas).inMinutes} dk): telefonda ${o.toplamDk} dk'
          '${o.uygulamalar.isEmpty ? '' : ' (${o.uygulamalar.take(3).map((u) => '${u.ad} ${u.dk} dk').join(', ')})'}',
  ].join('\n');
}
