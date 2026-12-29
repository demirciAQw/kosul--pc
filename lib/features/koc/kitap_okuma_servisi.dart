import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/platform.dart';
import '../../core/di/core_providers.dart';
import '../claude_api/claude_providers.dart';
import '../claude_api/domain/claude_error.dart';
import 'data/kitap_deposu.dart';
import 'data/kitap_indirici.dart';
import 'domain/kitap_okuma.dart';
import 'domain/meb_kitap.dart';

/// PDF'i sayfa sayfa resme çeviren taraf (Android; testte sahtesi).
abstract class KitapSayfaci {
  Future<int> sayfaSayisi(File pdf);

  /// [bas]..[son] (1'den başlar) sayfalarının WebP resimleri, [klasor] içinde.
  Future<List<File>> ciz(File pdf, int bas, int son, Directory klasor);
  Future<void> ekraniAcikTut(bool acik);
}

class AndroidKitapSayfaci implements KitapSayfaci {
  static const _kanal = MethodChannel('kocum/pdf');

  @override
  Future<int> sayfaSayisi(File pdf) async {
    try {
      return await _kanal.invokeMethod<int>('sayfaSayisi', {'yol': pdf.path}) ?? 0;
    } on PlatformException catch (_) {
      return 0;
    }
  }

  @override
  Future<List<File>> ciz(File pdf, int bas, int son, Directory klasor) async {
    List<String>? l;
    try {
      l = await _kanal.invokeListMethod<String>('sayfalar', {'yol': pdf.path, 'bas': bas, 'son': son, 'klasor': klasor.path, 'en': sayfaGenisligi, 'boy': sayfaYuksekligi});
    } on PlatformException catch (_) {}
    if (l == null || l.length != son - bas + 1) throw const KitapInmedi('Kitabın sayfaları açılamadı', kod: 'sayfa');
    return [for (final y in l) File(y)];
  }

  @override
  Future<void> ekraniAcikTut(bool acik) async {
    try {
      await _kanal.invokeMethod<void>('ekran', {'acik': acik});
    } on PlatformException catch (_) {}
  }
}

final kitapDeposuProvider = Provider<KitapDeposu>((ref) => KitapDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kitapIndiriciProvider = Provider<KitapIndirici>((ref) => KitapIndirici());
final kitapSayfaciProvider = Provider<KitapSayfaci?>((ref) => isAndroid ? AndroidKitapSayfaci() : null);
final kitapKlasoruProvider = Provider<Future<Directory> Function()>((ref) => () async => Directory('${(await getApplicationCacheDirectory()).path}/meb_kitap'));

final kitapHaliProvider = StreamProvider<OkumaHali>((ref) => ref.watch(kitapDeposuProvider).izle());
final kitapNotSayisiProvider = StreamProvider<int>((ref) => ref.watch(kitapDeposuProvider).notSayisi());

class _SinirDoldu extends KitapInmedi {
  _SinirDoldu() : super('${dolarYaz(okumaSiniri)} sınırına gelindi, okuma durdu');
}

/// Ekranda görünen iş.
class KitapIsi {
  const KitapIsi({this.calisiyor = false, this.is_ = '', this.oran, this.hata, this.olculen});
  final bool calisiyor;

  /// "Fizik 9 iniyor"
  final String is_;
  final double? oran;
  final String? hata;

  /// Ücretsiz sayımda ölçülen sayfa başına token; null = tutar daha hesaplanmadı.
  final double? olculen;
}

/// Kitap okumayı yürütür. Üç iş vardır:
/// - [hesapla]: ÜCRETSİZ. İlk kitabı indirir, ilk sayfalarını Claude'a saydırır, tutarı gösterir.
/// - [oku]: ÜCRETLİ istekleri gönderir. YALNIZ öğrenci "Oku" ya da "Devam et"e basınca çağrılır.
/// - [topla]: ücretsiz; Claude'un bitirdiği cevapları alır. Uygulama açılınca kendiliğinden çalışır.
class KitapOkuyucu extends Notifier<KitapIsi> {
  bool _dur = false;
  Future<void>? _toplama;

  @override
  KitapIsi build() {
    Future(() async {
      final o = await ref.read(kitapDeposuProvider).olculen();
      if (ref.mounted && o != null) state = KitapIsi(calisiyor: state.calisiyor, is_: state.is_, oran: state.oran, hata: state.hata, olculen: o);
    });
    return const KitapIsi();
  }

  KitapDeposu get _depo => ref.read(kitapDeposuProvider);

  void _yaz(String is_, {double? oran}) => state = KitapIsi(calisiyor: true, is_: is_, oran: oran, olculen: state.olculen);

  void dur() => _dur = true;

  /// Tek iş sürer; hata ekrana yazılır, ekran kilidi her durumda bırakılır.
  Future<void> _yurut(Future<void> Function(KitapSayfaci s) is_) async {
    if (state.calisiyor) return;
    _dur = false;
    _yaz('Hazırlanıyor');
    final s = ref.read(kitapSayfaciProvider);
    String? hata;
    try {
      if (s == null) throw const KitapInmedi('Kitap okuma yalnız Android\'de çalışır');
      if (!await ref.read(topluApiProvider).anahtarVar()) throw const KitapInmedi('Önce Ayarlar\'dan Claude API anahtarını gir');
      await s.ekraniAcikTut(true);
      await is_(s);
    } on KitapInmedi catch (e) {
      hata = e.kod == 'dur' ? null : '$e';
    } on ClaudeApiException catch (e) {
      hata = e.message;
    } catch (_) {
      hata = 'Beklenmeyen bir sorun çıktı. Yeniden dene, kaldığı yerden sürer.';
    } finally {
      await s?.ekraniAcikTut(false);
      if (ref.mounted) state = KitapIsi(hata: hata, olculen: state.olculen);
    }
  }

  Future<File> _indir(MebKitap k) async {
    var son = 0;
    _yaz('${k.ad} iniyor');
    return ref.read(kitapIndiriciProvider).indir(k, await ref.read(kitapKlasoruProvider)(), dur: () => _dur, ilerleme: (n, t) {
      if (n - son < 1024 * 1024 && n != t) return;
      son = n;
      _yaz('${k.ad} iniyor (${n ~/ (1024 * 1024)} MB)', oran: t == null ? null : n / t);
    });
  }

  Future<({File pdf, int sayfa})> _hazirla(MebKitap k, KitapSayfaci s) async {
    final pdf = await _indir(k);
    final n = await s.sayfaSayisi(pdf);
    if (n <= 0 || n > 1500) {
      await pdf.delete();
      throw KitapInmedi('${k.ad} açılamadı', kod: 'pdf');
    }
    await _depo.kur(k.no, n);
    return (pdf: pdf, sayfa: n);
  }

  Future<Map<String, Object?>> _istek(MebKitap k, KitapParcasi p, File pdf, KitapSayfaci s) async {
    final klasor = await Directory('${pdf.parent.path}/sayfa').create(recursive: true);
    final l = await s.ciz(pdf, p.bas, p.son, klasor);
    final veri = <String>[];
    for (final f in l) {
      veri.add(base64Encode(await f.readAsBytes()));
      await f.delete();
    }
    return kitapIstegi(k, p, veri);
  }

  Future<void> hesapla() => _yurut((s) async {
        final hal = await _depo.hal();
        final k = (hal.kitaplar.where((x) => !x.bitti).firstOrNull ?? hal.kitaplar.first).kitap;
        final h = await _hazirla(k, s);
        final p = kitabiBol(k.no, h.sayfa).first;
        _yaz('Claude sayfaları ücretsiz sayıyor');
        final n = await ref.read(topluApiProvider).say(sayimIstegi(await _istek(k, p, h.pdf, s)));
        final o = n / p.sayfa;
        await _depo.olculenYaz(o);
        state = KitapIsi(calisiyor: true, is_: state.is_, olculen: o);
      });

  /// Ücretli isteklerin gittiği TEK yer.
  Future<void> oku() => _yurut((s) async {
        if (state.olculen == null) throw const KitapInmedi('Önce tutarı hesapla');
        await _belirsizleriCoz();
        await _topla();
        final olmadi = <String>[];
        var ardArda = 0;
        for (final x in (await _depo.hal()).kitaplar) {
          if (!x.gidecekVar) continue;
          if (_dur) return;
          final k = x.kitap;
          try {
            await _kitapGonder(k, s);
            if (_dur) return;
            ardArda = 0;
          } on KitapInmedi catch (e) {
            // Bir kitap inmezse gerisi sürer; ard arda iki kitap inmezse sorun bağlantıdadır.
            if (e.kod == 'dur' || e is _SinirDoldu || ++ardArda == 2) rethrow;
            olmadi.add(k.ad);
          }
          await _topla();
        }
        if (olmadi.isNotEmpty) throw KitapInmedi('${olmadi.join(', ')} alınamadı, gerisi gönderildi. "Devam et" yeniden dener');
      });

  Future<void> _kitapGonder(MebKitap k, KitapSayfaci s) async {
    final h = await _hazirla(k, s);
    try {
      final l = await _depo.bekleyenler(k.no);
      for (var i = 0; i < l.length; i += paketParcasi) {
        if (_dur) return;
        final g = l.sublist(i, i + paketParcasi > l.length ? l.length : i + paketParcasi);
        _yaz('${k.ad} gönderiliyor (sayfa ${g.first.bas}-${g.last.son})', oran: g.last.son / h.sayfa);
        await _paketGonder(k, g, h.pdf, s);
      }
      if (!_dur) await h.pdf.delete();
    } on KitapInmedi catch (e) {
      // Sayfası çizilemeyen dosya bozuktur: bir dahaki sefere yeniden iner.
      if (e.kod == 'sayfa') await h.pdf.delete();
      rethrow;
    }
  }

  Future<void> _paketGonder(MebKitap k, List<KitapParcasi> g, File pdf, KitapSayfaci s) async {
    final govde = File('${pdf.parent.path}/paket.json');
    try {
      final o = govde.openWrite();
      try {
        o.write('{"requests":[');
        for (final (i, p) in g.indexed) {
          final istek = jsonEncode({'custom_id': p.ozelAd, 'params': await _istek(k, p, pdf, s)});
          o.write(i == 0 ? istek : ',$istek');
          await o.flush();
        }
        o.write(']}');
      } finally {
        await o.close();
      }
      if (_dur) return;
      // Para ayrılmadan istek gitmez.
      if (!await _depo.ayir(g)) throw _SinirDoldu();
      final String paket;
      try {
        paket = await ref.read(topluApiProvider).gonder(govde);
      } on ClaudeApiException catch (e) {
        // Claude reddettiyse ya da gövde bitmeden koptuysa işlem başlamamıştır. Yanıt beklerken
        // kopan ya da sunucu hatası dönen istek ise başlamış olabilir: sonra listeden bakılır.
        final baslamadi = e.kod == 'baglanti' || e.kod == 'yukleme' || (e.status != null && e.status! < 500);
        if (baslamadi) await _depo.gitmedi(g);
        rethrow;
      }
      await _depo.gonderildi(g, paket);
    } finally {
      if (await govde.exists()) await govde.delete();
    }
  }

  /// Gönderilirken yarıda kalan istek Claude'da başlamış mı: başladıysa sonucu beklenir (ikinci kez
  /// ödenmez), başlamadıysa sayfalar yeniden sıraya girer.
  Future<void> _belirsizleriCoz() async {
    final b = await _depo.belirsiz();
    if (b.parcalar.isEmpty) return;
    final gecen = ref.read(clockProvider)().difference(b.zaman!);
    final bilinen = await _depo.bilinenPaketler();
    final aday = [
      for (final p in await ref.read(topluApiProvider).liste())
        if (!bilinen.contains(p.id) && p.istek == b.parcalar.length && p.olusturuldu != null && p.olusturuldu!.isAfter(b.zaman!.toUtc().subtract(const Duration(minutes: 2)))) p,
    ]..sort((x, y) => x.olusturuldu!.compareTo(y.olusturuldu!));
    if (aday.isNotEmpty) return _depo.gonderildi(b.parcalar, aday.first.id);
    // İstek yeni koptuysa Claude listeye daha yazmamış olabilir.
    if (gecen < const Duration(minutes: 3)) throw const KitapInmedi('Son istek yarıda kaldı. Üç dakika sonra yeniden dene, aynı sayfalar iki kez ödenmesin');
    await _depo.gitmedi(b.parcalar);
  }

  Future<void> _topla() async {
    final api = ref.read(topluApiProvider);
    for (final id in await _depo.paketler()) {
      try {
        if (!(await api.durum(id)).bitti) continue;
        await _depo.sonucYaz(id, [
          for (final s in await api.sonuc(id))
            if (PaketSonucu.coz(s) case final x?) x,
        ]);
      } on ClaudeApiException catch (e) {
        if (e.status != 404) rethrow;
        // Claude sonuçları 29 gün saklar. Daha yeni bir işlem bulunamıyorsa başka bir hesabın
        // anahtarıyla gönderilmiştir; sayfalar kendiliğinden yeniden ödenmesin diye durulur.
        if (!await _depo.suresiGecti(id)) throw const KitapInmedi('Gönderilen sayfalar bu anahtarın hesabında bulunamadı. Okumayı başlattığın hesabın anahtarını gir');
      }
    }
  }

  /// Biten cevapları alır. Yolda istek yoksa ağa çıkmaz; hata sessizdir (sonra yine denenir).
  Future<void> topla() => _toplama ??= () async {
        try {
          if ((await _depo.paketler()).isEmpty && (await _depo.belirsiz()).parcalar.isEmpty) return;
          if (state.calisiyor || !await ref.read(topluApiProvider).anahtarVar()) return;
          await _belirsizleriCoz();
          await _topla();
        } catch (_) {
        } finally {
          _toplama = null;
        }
      }();

  Future<void> olmayanlariSirala() => _depo.olmayanlariSirala();
}

final kitapOkuyucuProvider = NotifierProvider<KitapOkuyucu, KitapIsi>(KitapOkuyucu.new);
