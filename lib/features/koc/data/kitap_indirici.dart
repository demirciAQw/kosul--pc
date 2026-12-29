import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/meb_kitap.dart';

/// Kitap indirilemedi; [mesaj] ekrana gider.
class KitapInmedi implements Exception {
  const KitapInmedi(this.mesaj, {this.kod});
  final String mesaj;
  final String? kod;
  @override
  String toString() => kod == null ? mesaj : '$mesaj ($kod)';
}

/// MEB'in sitesinden kitap PDF'i indirir. Yalnız https ve yalnız [mebKitapSunucusu]; anahtar, kimlik
/// ya da öğrenci bilgisi gönderilmez. Yarıda kalan dosya kaldığı bayttan sürer.
class KitapIndirici {
  KitapIndirici({
    HttpClient Function()? istemci,
    this.durgun = const Duration(seconds: 45),
    this.enBuyuk = 600 * 1024 * 1024,
  }) : _istemci = istemci ?? HttpClient.new;

  final HttpClient Function() _istemci;

  /// İki parça arası en çok bekleme.
  final Duration durgun;
  final int enBuyuk;

  Future<File> indir(MebKitap k, Directory klasor, {void Function(int inen, int? toplam)? ilerleme, bool Function()? dur}) async {
    await klasor.create(recursive: true);
    final son = File('${klasor.path}/meb_${k.no}.pdf');
    if (await son.exists()) return son;
    final yarim = File('${son.path}.yarim');
    final kaynak = File('${son.path}.adres');
    final c = _istemci()..connectionTimeout = const Duration(seconds: 20);
    try {
      final adres = mebPdfAdresi(await _sayfa(c, k.adres));
      if (adres == null) throw const KitapInmedi('MEB sayfasında kitabın dosyası bulunamadı', kod: 'adres');
      // MEB kitabı yenilediyse yarım dosya eski kitabın olur: baştan.
      if (!await kaynak.exists() || await kaynak.readAsString() != '$adres') {
        if (await yarim.exists()) await yarim.delete();
        await kaynak.writeAsString('$adres');
      }
      await _dosya(c, adres, yarim, ilerleme, dur);
      final b = await yarim.openRead(0, 5).expand((x) => x).toList();
      if (ascii.decode(b, allowInvalid: true) != '%PDF-') {
        await yarim.delete();
        throw const KitapInmedi('MEB\'den PDF yerine başka bir şey geldi', kod: 'pdf-degil');
      }
      await yarim.rename(son.path);
      if (await kaynak.exists()) await kaynak.delete();
      return son;
    } on KitapInmedi {
      rethrow;
    } on TimeoutException {
      throw const KitapInmedi('MEB\'in sitesi yanıt vermedi', kod: 'zaman');
    } on HandshakeException {
      throw const KitapInmedi('MEB\'in sitesine güvenli bağlanılamadı', kod: 'tls');
    } on FileSystemException {
      throw const KitapInmedi('Telefona yazılamadı; yer kalmamış olabilir', kod: 'dosya');
    } on IOException {
      throw const KitapInmedi('MEB\'in sitesine bağlanılamadı', kod: 'baglanti');
    } finally {
      c.close(force: true);
    }
  }

  Future<HttpClientResponse> _iste(HttpClient c, Uri u, {int bastan = 0}) async {
    for (var i = 0; i < 4; i++) {
      if (u.scheme != 'https' || u.host != mebKitapSunucusu) throw const KitapInmedi('MEB başka bir siteye yönlendirdi', kod: 'yonlendirme');
      final r = await c.getUrl(u).timeout(durgun);
      r.followRedirects = false;
      r.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Android; Mobile) Kocum');
      r.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (bastan > 0) r.headers.set(HttpHeaders.rangeHeader, 'bytes=$bastan-');
      final y = await r.close().timeout(durgun);
      if (!y.isRedirect) return y;
      final l = y.headers.value(HttpHeaders.locationHeader);
      await y.drain<void>().timeout(durgun);
      if (l == null) break;
      u = u.resolve(l);
    }
    throw const KitapInmedi('MEB\'in sitesi sürekli yönlendiriyor', kod: 'yonlendirme');
  }

  Future<String> _sayfa(HttpClient c, Uri u) async {
    final y = await _iste(c, u);
    if (y.statusCode != 200) throw KitapInmedi('MEB\'in kitap sayfası açılmadı', kod: '${y.statusCode}');
    final b = BytesBuilder(copy: false);
    await for (final x in y.timeout(durgun)) {
      b.add(x);
      if (b.length > 4 * 1024 * 1024) break;
    }
    return utf8.decode(b.takeBytes(), allowMalformed: true);
  }

  Future<void> _dosya(HttpClient c, Uri u, File yarim, void Function(int, int?)? ilerleme, bool Function()? dur) async {
    var var_ = await yarim.exists() ? await yarim.length() : 0;
    final y = await _iste(c, u, bastan: var_);
    int? toplam;
    if (y.statusCode == 206) {
      final m = RegExp(r'^bytes (\d+)-\d+/(\d+)$').firstMatch(y.headers.value(HttpHeaders.contentRangeHeader) ?? '');
      if (m == null || int.parse(m[1]!) != var_) throw const KitapInmedi('MEB dosyanın devamını vermedi', kod: 'aralik');
      toplam = int.parse(m[2]!);
    } else if (y.statusCode == 200) {
      var_ = 0; // Sunucu aralık vermedi: baştan.
      toplam = y.contentLength > 0 ? y.contentLength : null;
    } else if (y.statusCode == 416 && var_ > 0) {
      // Dosya tamam inmiş ama adı değişmeden kalmış ya da yarım dosya bozuk.
      final m = RegExp(r'/(\d+)$').firstMatch(y.headers.value(HttpHeaders.contentRangeHeader) ?? '');
      if (m != null && int.parse(m[1]!) == var_) return;
      await yarim.delete();
      throw const KitapInmedi('Yarım dosya bozuktu, baştan indirilecek', kod: 'aralik');
    } else {
      throw KitapInmedi('MEB kitabı vermedi', kod: '${y.statusCode}');
    }
    if (toplam != null && toplam > enBuyuk) throw const KitapInmedi('Dosya beklenenden çok büyük', kod: 'boyut');
    final f = await yarim.open(mode: var_ == 0 ? FileMode.write : FileMode.append);
    try {
      var inen = var_;
      await for (final x in y.timeout(durgun)) {
        if (dur?.call() ?? false) throw const KitapInmedi('Durduruldu', kod: 'dur');
        await f.writeFrom(x);
        inen += x.length;
        if (inen > enBuyuk) throw const KitapInmedi('Dosya beklenenden çok büyük', kod: 'boyut');
        ilerleme?.call(inen, toplam);
      }
      if (toplam != null && inen != toplam) throw const KitapInmedi('Bağlantı yarıda koptu', kod: 'eksik');
    } finally {
      await f.close();
    }
  }
}
