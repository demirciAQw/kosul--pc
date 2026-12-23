/// Koça sohbetten gelen dosyalar (saf Dart): tür, sınırlar ve isteğe giren etiket.
///
/// Her tür SAKLANIR. Claude'un içeriğini okuyabildiği türler: fotoğraf (jpg, png, webp, gif),
/// PDF ve düz metin (txt, md, csv, json…). Word, Excel, PowerPoint, ses, video, zip ve öbürleri
/// yalnız saklanır: koç adını, türünü ve boyutunu bilir, içini okuyamaz.
library;

enum KocDosyaTuru {
  gorsel('fotoğraf'),
  pdf('PDF'),
  metin('metin'),
  diger('dosya');

  const KocDosyaTuru(this.ad);
  final String ad;

  /// Koç içeriğini okuyabilir mi.
  bool get okunur => this != diger;

  static KocDosyaTuru coz(String? ad) => values.firstWhere((t) => t.name == ad, orElse: () => diger);
}

/// Bir dosyada en çok bu kadar bayt saklanır (yedek ZIP'i bellekte kurulur).
const kocDosyaEnBuyukBayt = 25 * 1024 * 1024;

/// Koça giden PDF'in en büyüğü (base64 ile istek ~4/3 büyür; istek sınırı 32 MB).
const kocPdfEnBuyukBayt = 10 * 1024 * 1024;

/// Metin dosyasından koça giden en çok karakter.
const kocMetinEnCokKarakter = 120000;

const _metinUzantilari = {
  'txt', 'md', 'markdown', 'csv', 'tsv', 'json', 'xml', 'html', 'htm', 'log', 'yaml', 'yml', 'tex', 'srt', 'ini', 'rtf',
  'dart', 'py', 'js', 'ts', 'java', 'kt', 'c', 'h', 'cpp', 'cs', 'go', 'rs', 'sh', 'sql',
};

String uzantisi(String ad) {
  final i = ad.lastIndexOf('.');
  if (i < 0 || i == ad.length - 1) return '';
  return ad.substring(i + 1).toLowerCase();
}

KocDosyaTuru dosyaTuru(String ad) {
  final u = uzantisi(ad);
  if (const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(u)) return KocDosyaTuru.gorsel;
  if (u == 'pdf') return KocDosyaTuru.pdf;
  if (_metinUzantilari.contains(u)) return KocDosyaTuru.metin;
  return KocDosyaTuru.diger;
}

/// Dosya adı medya yoluna girmez; görünen ad için temizlenir (yol ayırıcı ve denetim karakteri yok).
String temizDosyaAdi(String ad) {
  final t = ad.replaceAll(RegExp(r'[\\/\x00-\x1F]'), '_').trim();
  if (t.isEmpty) return 'dosya';
  return t.length > 120 ? t.substring(t.length - 120) : t;
}

String boyutMetni(int bayt) {
  if (bayt < 1024) return '$bayt B';
  if (bayt < 1024 * 1024) return '${(bayt / 1024).round()} KB';
  return '${(bayt / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

class KocDosya {
  const KocDosya({required this.yol, required this.ad, required this.tur, required this.boyut, required this.zaman});
  final String yol;
  final String ad;
  final KocDosyaTuru tur;
  final int boyut;
  final DateTime zaman;

  /// İstekte mesajın altına giden satır.
  String get etiket => '[Ekli dosya: $yol · $ad · ${tur.ad}, ${boyutMetni(boyut)}${tur.okunur ? '' : ' · içeriği okunamıyor, yalnız saklandı'}]';
}
