/// Koçun okuyabildiği MEB ders kitapları (saf Dart): yalnız ad, sınıf, sayfa sayısı ve sitedeki yeri.
///
/// Kitabın metni, soruları ve PDF'i ne depoda ne APK'da durur: künyesi "kısmen de olsa alınıp
/// yayımlanamaz" diyor. Telefon kitabı MEB'in kendi sitesinden indirir, okunan bölümden konu başına
/// kısa bir not çıkar, sonra PDF silinir.
library;

/// Kitapların geldiği tek adres; indirici başka sunucuya bağlanmaz.
const mebKitapSunucusu = 'tymm.meb.gov.tr';

class MebKitap {
  const MebKitap(this.no, this.yol, this.ders, this.sinif, this.sayfa, {this.cilt});

  /// Sitedeki kitap numarası.
  final int no;

  /// Kitap sayfasının adresindeki ad.
  final String yol;
  final String ders;
  final int sinif;

  /// 29 Aralık 2026'da sitenin görüntüleyicisinde görünen sayfa sayısı (tahmin için; gerçek sayı
  /// indirilen PDF'ten gelir).
  final int sayfa;
  final int? cilt;

  String get ad => '$ders $sinif${cilt == null ? '' : ' ($cilt. kitap)'}';

  Uri get adres => Uri.https(mebKitapSunucusu, '/kitap/$no/$yol');
}

/// YKS'de sorulan ortak derslerin yeni programdaki kitapları. 12. sınıfın öbür derslerinin yeni
/// kitabı henüz yok.
const mebKitaplari = [
  MebKitap(41, 'matematik-9sinif-ders-kitabi-1kitap', 'Matematik', 9, 204, cilt: 1),
  MebKitap(42, 'matematik-9sinif-ders-kitabi-2kitap', 'Matematik', 9, 237, cilt: 2),
  MebKitap(76, 'matematik-10sinif-ders-kitabi', 'Matematik', 10, 416),
  MebKitap(418, 'matematik-dersi-11sinif-ders-kitabi', 'Matematik', 11, 377),
  MebKitap(38, 'fizik-dersi-9sinif-ders-kitabi', 'Fizik', 9, 272),
  MebKitap(74, 'fizik-dersi-10sinif-ders-kitabi', 'Fizik', 10, 320),
  MebKitap(404, 'fizik-dersi-11sinif-ders-kitabi', 'Fizik', 11, 416),
  MebKitap(39, 'kimya-9sinif-ders-kitabi', 'Kimya', 9, 287),
  MebKitap(75, 'kimya-10sinif-ders-kitabi', 'Kimya', 10, 288),
  MebKitap(416, 'kimya-11sinif-ders-kitabi', 'Kimya', 11, 333),
  MebKitap(36, 'biyoloji-dersi-9sinif-ders-kitabi', 'Biyoloji', 9, 184),
  MebKitap(71, 'biyoloji-dersi-10sinif-ders-kitabi', 'Biyoloji', 10, 192),
  MebKitap(400, 'biyoloji-dersi-11sinif-ders-kitabi', 'Biyoloji', 11, 239),
  MebKitap(45, 'turk-dili-ve-edebiyati-9sinif-ders-kitabi', 'Türk Dili ve Edebiyatı', 9, 317),
  MebKitap(78, 'turk-dili-ve-edebiyati-10sinif-ders-kitabi', 'Türk Dili ve Edebiyatı', 10, 318),
  MebKitap(430, 'turk-dili-ve-edebiyati-11sinif-ders-kitabi', 'Türk Dili ve Edebiyatı', 11, 312),
  MebKitap(43, 'tarih-9sinif-ders-kitabi', 'Tarih', 9, 263),
  MebKitap(77, 'tarih-10sinif-ders-kitabi', 'Tarih', 10, 318),
  MebKitap(428, 'tarih-11sinif-ders-kitabi', 'Tarih', 11, 350),
  MebKitap(37, 'cografya-dersi-9sinif-ders-kitabi', 'Coğrafya', 9, 244),
  MebKitap(72, 'cografya-dersi-10sinif-ders-kitabi', 'Coğrafya', 10, 240),
  MebKitap(401, 'cografya-dersi-11sinif-ders-kitabi', 'Coğrafya', 11, 282),
  MebKitap(73, 'felsefe-dersi-10sinif-ders-kitabi', 'Felsefe', 10, 212),
  MebKitap(403, 'felsefe-dersi-11sinif-ders-kitabi', 'Felsefe', 11, 211),
  MebKitap(518, 'din-kulturu-ve-ahlak-bilgisi-9sinif-ders-kitabi', 'Din Kültürü', 9, 187),
  MebKitap(35, 'din-kulturu-ve-ahlak-bilgisi-10sinif-ders-kitabi', 'Din Kültürü', 10, 184),
  MebKitap(519, 'din-kulturu-ve-ahlak-bilgisi-11sinif-ders-kitabi', 'Din Kültürü', 11, 191),
  MebKitap(520, 'din-kulturu-ve-ahlak-bilgisi-12sinif-ders-kitabi', 'Din Kültürü', 12, 158),
];

MebKitap? mebKitabi(int no) {
  for (final k in mebKitaplari) {
    if (k.no == no) return k;
  }
  return null;
}

final _pdfYolu = RegExp(r'''(?:https://tymm\.meb\.gov\.tr)?(/assets/pdf/[A-Za-z0-9_\-.]+\.pdf)''');

/// Kitap sayfasının HTML'indeki PDF adresi; MEB kitabı yenileyince dosya adı değiştiği için koda
/// yazılmaz. Yalnız kendi sunucusundaki `/assets/pdf/` kabul edilir.
Uri? mebPdfAdresi(String html) {
  final m = _pdfYolu.firstMatch(html);
  final yol = m?[1];
  return yol == null || yol.contains('..') ? null : Uri.https(mebKitapSunucusu, yol);
}
