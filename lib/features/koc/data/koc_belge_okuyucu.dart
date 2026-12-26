import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../../core/export/zip_reader.dart';
import '../domain/koc_belge_metni.dart';
import '../domain/koc_dosya.dart';

/// Belge okunamadı (bozuk, şifreli, çok büyük). [mesaj] koça ve ekrana gider.
class BelgeOkunamadi implements Exception {
  const BelgeOkunamadi(this.mesaj);
  final String mesaj;
  @override
  String toString() => mesaj;
}

/// Açılmış tek bir XML parçasının sınırı ("zip bombası" belleği doldurmasın).
const _parcaSiniri = 40 * 1024 * 1024;

/// Bir belgeden çıkarılan en çok metin; gerisi okunmaz.
const belgeMetinSiniri = 1500000;

/// Word, Excel, PowerPoint, OpenDocument ya da EPUB dosyasının yazısı. Telefonda, ayrı iş parçasında
/// çalışır: dosya hiçbir yere yüklenmez, ekran takılmaz.
Future<String> belgeMetniOku(String yol, String ad) => _hatasizla(() => Isolate.run(() => _belge(yol, uzantisi(ad))));

/// Arşivdeki dosyaların listesi.
Future<List<({String ad, int boyut})>> arsivListesi(String yol) => _hatasizla(() => Isolate.run(() => _acik(File(yol), (z) async => [
      for (final e in z.entries)
        if (!e.isDirectory && isSafeZipPath(e.name) && !e.name.startsWith('__MACOSX/') && !e.name.endsWith('.DS_Store')) (ad: e.name, boyut: e.size),
    ])));

/// Arşivdeki bir dosyanın baytları.
Future<Uint8List> arsivdenOku(String yol, String icYol) => _hatasizla(() => Isolate.run(() => _acik(File(yol), (z) async {
      final e = isSafeZipPath(icYol) ? z.find(icYol) : null;
      if (e == null || e.isDirectory) throw BelgeOkunamadi('Arşivde böyle bir dosya yok: $icYol');
      return z.read(e, enCok: kocDosyaEnBuyukBayt);
    })));

Future<T> _hatasizla<T>(Future<T> Function() is_) async {
  try {
    return await is_();
  } on BelgeOkunamadi {
    rethrow;
  } on ZipFormatException catch (e) {
    throw BelgeOkunamadi(e.message);
  } catch (_) {
    throw const BelgeOkunamadi('dosya bozuk ya da desteklenmeyen biçimde');
  }
}

/// Düz metin dosyasının okunan en büyük kısmı.
const metinDosyasiSiniri = 16 * 1024 * 1024;

/// Düz metin, web sayfası ya da RTF. Büyük dosya ayrı yalıtımda çözülür: ekran donmaz.
Future<String> metinDosyasiOku(String yol, String ad) async {
  final u = uzantisi(ad);
  return await File(yol).length() < 64 * 1024 ? _metin(yol, u) : Isolate.run(() => _metin(yol, u));
}

Future<String> _metin(String yol, String uzanti) async {
  final f = await File(yol).open();
  final Uint8List bayt;
  var kesik = false;
  try {
    final b = await f.read(metinDosyasiSiniri);
    kesik = await f.length() > b.length;
    // Yarım kalan karakter bütün dosyanın kodlamasını yanlış okutmasın: son satır sonunda kesilir.
    final son = kesik ? b.lastIndexOf(10) : -1;
    bayt = son > 0 ? Uint8List.sublistView(b, 0, son) : b;
  } finally {
    await f.close();
  }
  final ham = metinCoz(bayt);
  final m = switch (uzanti) { 'html' || 'htm' || 'xhtml' => htmlMetni(ham), 'rtf' => rtfMetni(ham), _ => ham };
  if (!kesik && m.length <= belgeMetinSiniri) return m;
  return '${m.length > belgeMetinSiniri ? m.substring(0, belgeMetinSiniri) : m}\n…(dosya çok uzun, gerisi okunmadı)';
}

/// Bir hücrenin en uzun yazısı (Excel'in kendi sınırı).
const _hucreSiniri = 32767;
String _hucreKes(String s) => s.length > _hucreSiniri ? s.substring(0, _hucreSiniri) : s;

Future<T> _acik<T>(File f, Future<T> Function(ZipFileReader z) is_) async {
  final z = await ZipFileReader.open(f);
  try {
    return await is_(z);
  } finally {
    await z.close();
  }
}

Future<String> _belge(String yol, String uzanti) => _acik(File(yol), (z) async {
      final o = _Okuyucu(z);
      final m = switch (uzanti) {
        'docx' || 'docm' || 'dotx' => await o.word(),
        'xlsx' || 'xlsm' || 'xltx' => await o.excel(),
        'pptx' || 'pptm' || 'ppsx' => await o.sunum(),
        'odt' || 'ods' || 'odp' => await o.openDocument(),
        'epub' => await o.epub(),
        _ => throw const BelgeOkunamadi('bu tür okunamıyor'),
      };
      return m.length > belgeMetinSiniri ? '${m.substring(0, belgeMetinSiniri)}\n…(belge çok uzun, gerisi okunmadı)' : m;
    });

class _Okuyucu {
  _Okuyucu(this.z);
  final ZipFileReader z;

  Future<String?> _xml(String ad) async {
    final e = z.find(ad);
    return e == null ? null : metinCoz(await z.read(e, enCok: _parcaSiniri));
  }

  Future<String> _zorunlu(String ad) async => await _xml(ad) ?? (throw const BelgeOkunamadi('dosya bozuk ya da beklenen biçimde değil'));

  /// `a/b/c.xml` + `../d.xml` → `a/d.xml`; `/x/y.xml` kökten sayılır.
  static String _coz(String temelDosya, String hedef) {
    if (hedef.startsWith('/')) return hedef.substring(1);
    final parcalar = temelDosya.split('/')..removeLast();
    for (final p in hedef.split('/')) {
      if (p == '..') {
        if (parcalar.isNotEmpty) parcalar.removeLast();
      } else if (p != '.' && p.isNotEmpty) {
        parcalar.add(p);
      }
    }
    return parcalar.join('/');
  }

  /// Parçanın ilişkileri: kimlik → (tür, hedef yol).
  Future<Map<String, (String, String)>> _iliskiler(String parca) async {
    final i = parca.lastIndexOf('/');
    final x = await _xml('${parca.substring(0, i + 1)}_rels/${parca.substring(i + 1)}.rels');
    final out = <String, (String, String)>{};
    if (x == null) return out;
    xmlGez(x, acilis: (e) {
      final id = e['Id'], hedef = e['Target'];
      if (e.ad == 'Relationship' && id != null && hedef != null && e['TargetMode'] != 'External') {
        out[id] = ((e['Type'] ?? '').split('/').last, _coz(parca, hedef));
      }
      return true;
    });
    return out;
  }

  // --- Word ---

  Future<String> word() async {
    final govde = _wordParcasi(await _zorunlu('word/document.xml'));
    final dipnot = await _xml('word/footnotes.xml');
    final d = dipnot == null ? '' : _wordParcasi(dipnot);
    return metniToparla(d.isEmpty ? govde : '$govde\n\nDipnotlar:\n$d');
  }

  String _wordParcasi(String x) {
    final b = StringBuffer();
    final p = <StringBuffer>[];
    var hucre = 0, yazi = 0, atla = 0;
    void yaz(String s) => (p.isEmpty ? b : p.last).write(s);
    xmlGez(x, acilis: (e) {
      switch (e.ad) {
        // Eski Word için konan kopya: metin iki kez okunmasın.
        case 'Fallback':
          atla++;
        case 'p':
          p.add(StringBuffer());
        case 'pStyle':
          final n = RegExp(r'^(?:heading|balk|başlık|baslik)\s*(\d)', caseSensitive: false).firstMatch(e['val'] ?? '')?[1];
          if (n != null && p.isNotEmpty && p.last.isEmpty) yaz('${'#' * int.parse(n).clamp(1, 6)} ');
        case 'numPr':
          if (p.isNotEmpty && p.last.isEmpty) yaz('- ');
        case 'tc':
          hucre++;
        case 't':
          yazi++;
        case 'tab':
          if (atla == 0) yaz('\t');
        case 'br' || 'cr':
          if (atla == 0) yaz(hucre > 0 ? ' ' : '\n');
      }
      return b.length < belgeMetinSiniri;
    }, kapanis: (ad) {
      switch (ad) {
        case 'Fallback':
          atla--;
        case 't':
          yazi--;
        case 'p':
          if (p.isEmpty) break;
          final s = p.removeLast().toString();
          if (atla > 0) break;
          // Sekme durağı tanımları (w:tabs/w:tab) paragraf başına boş sekme bırakır.
          yaz('${s.trim()}${hucre > 0 || p.isNotEmpty ? ' ' : '\n'}');
        case 'tc':
          hucre--;
          yaz('| ');
        case 'tr':
          if (hucre == 0) yaz('\n');
      }
      return true;
    }, metin: (m) {
      if (yazi > 0 && atla == 0) yaz(m);
    });
    return b.toString();
  }

  // --- Excel ---

  Future<String> excel() async {
    final kitap = await _zorunlu('xl/workbook.xml');
    final iliski = await _iliskiler('xl/workbook.xml');
    final sayfalar = <(String ad, String yol, bool gizli)>[];
    var taban1904 = false;
    xmlGez(kitap, acilis: (e) {
      if (e.ad == 'workbookPr') taban1904 = e['date1904'] == '1' || e['date1904'] == 'true';
      if (e.ad == 'sheet') {
        final h = iliski[e['r:id'] ?? e['id'] ?? ''];
        if (h != null) sayfalar.add((e['name'] ?? 'Sayfa', h.$2, (e['state'] ?? 'visible') != 'visible'));
      }
      return true;
    });
    final ortak = <String>[];
    final ortakXml = await _xml('xl/sharedStrings.xml');
    if (ortakXml != null) {
      final s = StringBuffer();
      var yazi = false, okunus = false;
      xmlGez(ortakXml, acilis: (e) {
        if (e.ad == 'si') s.clear();
        if (e.ad == 't') yazi = true;
        if (e.ad == 'rPh') okunus = true;
        return true;
      }, kapanis: (ad) {
        if (ad == 'si') ortak.add(_hucreKes(s.toString()));
        if (ad == 't') yazi = false;
        if (ad == 'rPh') okunus = false;
        return true;
      }, metin: (m) {
        if (yazi && !okunus) s.write(m);
      });
    }
    final bicimler = await _excelBicimleri();
    final b = StringBuffer();
    for (final (ad, yol, gizli) in sayfalar) {
      if (b.length > belgeMetinSiniri) break;
      final x = await _xml(yol);
      if (x == null) continue; // grafik sayfası
      b.write('\n### Sayfa: $ad${gizli ? ' (gizli)' : ''}\n');
      _excelSayfasi(x, ortak, bicimler, taban1904, b);
    }
    return metniToparla(b.toString());
  }

  Future<List<ExcelBicimi>> _excelBicimleri() async {
    final x = await _xml('xl/styles.xml');
    if (x == null) return const [];
    final kodlar = <int, String>{};
    final out = <ExcelBicimi>[];
    var hucreBicimi = false;
    xmlGez(x, acilis: (e) {
      if (e.ad == 'numFmt') kodlar[int.tryParse(e['numFmtId'] ?? '') ?? -1] = e['formatCode'] ?? '';
      if (e.ad == 'cellXfs') hucreBicimi = true;
      if (e.ad == 'xf' && hucreBicimi) {
        final n = int.tryParse(e['numFmtId'] ?? '') ?? 0;
        out.add(excelBicimi(n, kodlar[n]));
      }
      return true;
    }, kapanis: (ad) {
      if (ad == 'cellXfs') hucreBicimi = false;
      return true;
    });
    return out;
  }

  void _excelSayfasi(String x, List<String> ortak, List<ExcelBicimi> bicimler, bool taban1904, StringBuffer b) {
    const enCokSutun = 100;
    var satir = <int, String>{};
    var sutun = -1, tur = 'n', bicim = ExcelBicimi.duz;
    final deger = StringBuffer();
    var oku = false;
    xmlGez(x, acilis: (e) {
      switch (e.ad) {
        case 'row':
          satir = {};
          sutun = -1;
        case 'c':
          final r = e['r'];
          sutun = r == null ? sutun + 1 : excelSutunu(r);
          tur = e['t'] ?? 'n';
          final s = int.tryParse(e['s'] ?? '') ?? 0;
          bicim = s < bicimler.length ? bicimler[s] : ExcelBicimi.duz;
          deger.clear();
        case 'v' || 't':
          oku = !e.kapali;
      }
      return b.length < belgeMetinSiniri;
    }, kapanis: (ad) {
      switch (ad) {
        case 'v' || 't':
          oku = false;
        case 'c':
          final h = deger.toString();
          final i = int.tryParse(h);
          final m = switch (tur) {
            's' => i != null && i >= 0 && i < ortak.length ? ortak[i] : '',
            'b' => h == '1' ? 'DOĞRU' : (h.isEmpty ? '' : 'YANLIŞ'),
            'n' => h.isEmpty ? '' : excelSayisi(h, bicim, taban1904: taban1904),
            _ => h,
          };
          if (m.trim().isNotEmpty && sutun >= 0 && sutun < enCokSutun) satir[sutun] = _hucreKes(m).replaceAll(RegExp(r'\s*\n\s*'), ' / ').trim();
        case 'row':
          if (satir.isEmpty) break;
          final son = satir.keys.reduce((a, b) => a > b ? a : b);
          b.writeln([for (var i = 0; i <= son; i++) satir[i] ?? ''].join(' | '));
      }
      return true;
    }, metin: (m) {
      if (oku) deger.write(m);
    });
  }

  // --- PowerPoint ---

  Future<String> sunum() async {
    final iliski = await _iliskiler('ppt/presentation.xml');
    final sira = <String>[];
    xmlGez(await _zorunlu('ppt/presentation.xml'), acilis: (e) {
      final h = e.ad == 'sldId' ? iliski[e['r:id'] ?? ''] : null;
      if (h != null) sira.add(h.$2);
      return true;
    });
    final b = StringBuffer();
    for (final (i, yol) in sira.indexed) {
      if (b.length > belgeMetinSiniri) break;
      final x = await _xml(yol);
      if (x == null) continue;
      b.write('\n### Slayt ${i + 1}\n${_slaytMetni(x)}\n');
      final not = (await _iliskiler(yol)).values.where((r) => r.$1 == 'notesSlide').firstOrNull;
      final n = not == null ? null : await _xml(not.$2);
      final nm = n == null ? '' : _slaytMetni(n);
      if (nm.isNotEmpty) b.write('Konuşmacı notu: $nm\n');
    }
    return metniToparla(b.toString());
  }

  String _slaytMetni(String x) {
    final b = StringBuffer();
    var yazi = false, alan = false, hucre = 0;
    xmlGez(x, acilis: (e) {
      if (e.ad == 't') yazi = !e.kapali;
      if (e.ad == 'fld') alan = true; // slayt numarası, tarih
      if (e.ad == 'br') b.write(hucre > 0 ? ' ' : '\n');
      if (e.ad == 'tc') hucre++;
      return true;
    }, kapanis: (ad) {
      if (ad == 't') yazi = false;
      if (ad == 'fld') alan = false;
      if (ad == 'p') b.write(hucre > 0 ? ' ' : '\n');
      if (ad == 'tc') {
        hucre--;
        b.write('| ');
      }
      if (ad == 'tr') b.write('\n');
      return true;
    }, metin: (m) {
      if (yazi && !alan) b.write(m);
    });
    return metniToparla(b.toString());
  }

  // --- OpenDocument (LibreOffice) ---

  Future<String> openDocument() async {
    final b = StringBuffer();
    var paragraf = 0, hucre = 0, atla = 0;
    var satir = <String>[];
    var hucreMetni = StringBuffer();
    var tekrar = 1;
    void yaz(String s) => (hucre > 0 ? hucreMetni : b).write(s);
    xmlGez(await _zorunlu('content.xml'), acilis: (e) {
      switch (e.ad) {
        case 'tracked-changes':
          atla++;
        case 'p' || 'h':
          paragraf++;
          if (e.ad == 'h') yaz('${'#' * (int.tryParse(e['outline-level'] ?? '') ?? 1).clamp(1, 6)} ');
        case 's':
          yaz(' ' * (int.tryParse(e['c'] ?? '') ?? 1).clamp(1, 20));
        case 'tab':
          yaz('\t');
        case 'line-break':
          yaz(hucre > 0 ? ' ' : '\n');
        case 'table':
          final ad = e['name'];
          if (ad != null && hucre == 0) b.write('\n### $ad\n');
        case 'table-row':
          if (hucre == 0) satir = [];
        case 'table-cell' || 'covered-table-cell':
          if (hucre == 0) {
            hucreMetni = StringBuffer();
            tekrar = (int.tryParse(e['number-columns-repeated'] ?? '') ?? 1).clamp(1, 50);
          }
          hucre++;
        case 'page':
          b.write('\n');
      }
      return b.length < belgeMetinSiniri;
    }, kapanis: (ad) {
      switch (ad) {
        case 'tracked-changes':
          atla--;
        case 'p' || 'h':
          paragraf--;
          yaz(hucre > 0 ? ' ' : '\n');
        case 'table-cell' || 'covered-table-cell':
          hucre--;
          if (hucre == 0 && satir.length < 200) satir.addAll(List.filled(tekrar, _hucreKes(hucreMetni.toString().trim())));
        case 'table-row':
          if (hucre > 0) break;
          while (satir.isNotEmpty && satir.last.isEmpty) {
            satir.removeLast();
          }
          if (satir.isNotEmpty) b.writeln(satir.join(' | '));
      }
      return true;
    }, metin: (m) {
      if (paragraf > 0 && atla == 0) yaz(m);
    });
    return metniToparla(b.toString());
  }

  // --- EPUB ---

  Future<String> epub() async {
    String? opf;
    xmlGez(await _zorunlu('META-INF/container.xml'), acilis: (e) {
      if (e.ad == 'rootfile') opf ??= e['full-path'];
      return opf == null;
    });
    final yol = opf ?? (throw const BelgeOkunamadi('dosya bozuk ya da beklenen biçimde değil'));
    final dosyalar = <String, String>{};
    final sira = <String>[];
    xmlGez(await _zorunlu(yol), acilis: (e) {
      if (e.ad == 'item') dosyalar[e['id'] ?? ''] = _coz(yol, Uri.decodeFull(e['href'] ?? ''));
      if (e.ad == 'itemref') sira.add(e['idref'] ?? '');
      return true;
    });
    final b = StringBuffer();
    for (final id in sira) {
      if (b.length > belgeMetinSiniri) break;
      final x = dosyalar[id] == null ? null : await _xml(dosyalar[id]!);
      if (x != null) b.write('${htmlMetni(x)}\n\n');
    }
    return metniToparla(b.toString());
  }
}
