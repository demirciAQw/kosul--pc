/// Ekran süresi: telefonun kendi kullanım kaydından, etüt ve çalışma oturumu sırasında
/// hangi uygulamaya kaç dakika bakıldığı. Saf Dart. Platforma özgü okuma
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

/// Ölçülecek aralık. [baglam]: etut | oturum.
class OlcumAraligi {
  const OlcumAraligi({required this.bas, required this.bit, required this.baglam, required this.etiket});
  final DateTime bas;
  final DateTime bit;
  final String baglam;
  final String etiket;

  /// Kayıt kimliği: aynı aralık yeniden ölçülünce üstüne yazılır.
  String get id => '$baglam:${bas.millisecondsSinceEpoch ~/ 1000}';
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

/// Koç bağlamı: son ölçümler (en çok [sinir]). Ölçüm yoksa boş metin.
String ekranOzeti(List<EkranOlcumu> l, {int sinir = 8}) {
  if (l.isEmpty) return '';
  final s = l.toList()..sort((a, b) => b.bas.compareTo(a.bas));
  return [
    for (final o in s.take(sinir))
      '- ${o.baglam == 'etut' ? 'Etüt' : 'Oturum'} ${o.bas.day}.${o.bas.month} ${_saat(o.bas)}–${_saat(o.bit)} '
          '(${o.bit.difference(o.bas).inMinutes} dk): telefonda ${o.toplamDk} dk'
          '${o.uygulamalar.isEmpty ? '' : ' (${o.uygulamalar.take(3).map((u) => '${u.ad} ${u.dk} dk').join(', ')})'}',
  ].join('\n');
}
