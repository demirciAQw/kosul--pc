/// Koça sohbetten gelen dosyalar (saf Dart): tür, sınırlar ve isteğe giren etiket.
///
/// Her tür SAKLANIR. İçeriği koça giden türler: fotoğraf (jpg, png, webp, gif) ve PDF olduğu gibi;
/// düz metin, web sayfası ve belgeler (Word, Excel, PowerPoint, OpenDocument, EPUB) telefonda metne
/// çevrilerek; zip ise dosya listesi olarak (içindekiler tek tek açılır). Ses, video, eski .doc/.xls
/// ve öbürleri yalnız saklanır: koç adını, türünü ve boyutunu bilir, içini okuyamaz.
library;

enum KocDosyaTuru {
  gorsel('fotoğraf'),
  pdf('PDF'),
  metin('metin'),
  belge('belge'),
  arsiv('arşiv'),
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

/// Metin ve belgeden koça bir kerede giden en çok karakter; gerisi `dosya_ac` ile parça parça.
const kocMetinEnCokKarakter = 60000;

const _metinUzantilari = {
  'txt', 'md', 'markdown', 'csv', 'tsv', 'json', 'xml', 'html', 'htm', 'log', 'yaml', 'yml', 'tex', 'srt', 'ini', 'rtf',
  'xhtml', 'jsonl', 'vtt', 'ics', 'vcf', 'bib', 'rst', 'org', 'toml', 'cfg', 'conf', 'properties', 'ipynb', 'svg', 'css', 'gpx', 'kml',
  'dart', 'py', 'js', 'ts', 'jsx', 'tsx', 'php', 'rb', 'r', 'swift', 'bat', 'ps1', 'java', 'kt', 'c', 'h', 'cpp', 'cs', 'go', 'rs', 'sh', 'sql',
};

/// Telefonda metne çevrilen belgeler (hepsi ZIP içinde XML'dir).
const belgeUzantilari = {
  'docx', 'docm', 'dotx', 'xlsx', 'xlsm', 'xltx', 'pptx', 'pptm', 'ppsx', 'odt', 'ods', 'odp', 'epub', //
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
  if (belgeUzantilari.contains(u)) return KocDosyaTuru.belge;
  if (u == 'zip') return KocDosyaTuru.arsiv;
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
  const KocDosya({required this.yol, required this.ad, required this.tur, required this.boyut, required this.zaman, this.rafta = false});
  final String yol;
  final String ad;
  final KocDosyaTuru tur;
  final int boyut;
  final DateTime zaman;

  /// Öğrenci "Koçun dosyaları"na kendisi koydu.
  final bool rafta;

  /// İstekte mesajın altına giden satır.
  String get etiket => '[Ekli dosya: $yol · $ad · ${tur.ad}, ${boyutMetni(boyut)}${tur.okunur ? '' : ' · içeriği okunamıyor, yalnız saklandı'}]';
}

/// Koça her istekte giden raf dizini: yol, ad, tür ve varsa özeti. Dosyanın içi GİTMEZ; koç gerekince
/// `dosya_ac` ile açar. [ozetler]: işlenmiş dosyaların özeti (yol → özet).
String rafDizini(Iterable<KocDosya> dosyalar, Map<String, String> ozetler, {int enCok = 20}) {
  final l = [for (final d in dosyalar) if (d.rafta) d]..sort((a, b) => b.zaman.compareTo(a.zaman));
  String kisa(String s) => s.length > 100 ? '${s.substring(0, 100)}…' : s;
  return [
    for (final d in l.take(enCok)) '- ${d.yol} · ${d.ad} (${d.tur.ad}): ${ozetler[d.yol] == null ? (d.tur.okunur ? 'OKUNMADI' : 'içi okunamıyor') : kisa(ozetler[d.yol]!)}',
    if (l.length > enCok) '(${l.length - enCok} dosya daha; dosya_listele)',
  ].join('\n');
}

/// Uzun metnin [parca]. bölümü (1'den başlar) ve kaç bölüm olduğu. Bölüm satır sonunda biter.
({String metin, int parca, int toplam}) metinParcasi(String metin, {int parca = 1, int boy = kocMetinEnCokKarakter}) {
  final baslar = <int>[0];
  while (metin.length - baslar.last > boy) {
    final son = baslar.last + boy;
    final satir = metin.lastIndexOf('\n', son - 1);
    baslar.add(satir > baslar.last + boy ~/ 2 ? satir + 1 : son);
  }
  final i = (parca < 1 ? 1 : (parca > baslar.length ? baslar.length : parca)) - 1;
  return (metin: metin.substring(baslar[i], i + 1 < baslar.length ? baslar[i + 1] : metin.length), parca: i + 1, toplam: baslar.length);
}
