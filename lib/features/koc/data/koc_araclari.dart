import '../../../core/database/app_database.dart';
import '../domain/koc_ara.dart';
import '../domain/koc_iliski.dart';
import '../domain/koc_ozet.dart';
import '../domain/koc_veri.dart';
import 'koc_arama_deposu.dart';
import 'koc_okuma_gunlugu.dart';
import 'koc_veri_okuyucu.dart';

/// Koçun veriye TEK KAPISI: özet, ilişki, arama. Uygulama, CLI ve MCP aynı kodu kullanır.
/// Her çağrı okuma günlüğüne TAM BİR satır yazar (tür adları + sayılar; içerik değil).
/// Gizli kayıtlar okuyucu/arama katmanında süzülür; buraya hiç gelmez.
class KocAraclari {
  KocAraclari(
    AppDatabase db, {
    required this.kanal,
    OkumaGunlugu? gunluk,
    this.uyku = false,
    DateTime Function()? clock,
  })  : _okuyucu = KocVeriOkuyucu(db),
        _arama = KocAramaDeposu(db),
        _gunluk = gunluk ?? DbOkumaGunlugu(db),
        _clock = clock ?? DateTime.now;

  /// `uygulama` | `cli` | `mcp`.
  final String kanal;

  /// Uyku verisi de okunsun mu: yalnız uygulama ve yalnız `saglik.koc` içinde uyku açıksa true.
  final bool uyku;
  final KocVeriOkuyucu _okuyucu;
  final KocAramaDeposu _arama;
  final OkumaGunlugu _gunluk;
  final DateTime Function() _clock;

  Map<String, int> _adet(KocVeri v) => {
        'oturum': v.oturumlar.length,
        'soru': v.sorular.length,
        'deneme': v.denemeler.length,
        'plan': v.planlar.length,
        'anlik': v.anlikNotlar.length,
        if (v.uyku != null) 'uyku': v.uyku!.length,
      };

  Future<String> ozet({int sinir = ozetVarsayilanSinir}) async {
    final v = await _okuyucu.oku(simdi: _clock(), uyku: uyku);
    final metin = kocOzet(v, sinir: sinir);
    final adet = _adet(v);
    await _gunluk.yaz(kanal: kanal, komut: 'ozet', turler: adet.keys.toList(), adet: adet);
    return metin;
  }

  Future<String> iliski({int gun = 60}) async {
    final v = await _okuyucu.oku(simdi: _clock(), uyku: uyku, gun: gun);
    final metin = kocIliski(v, gun: gun);
    final adet = _adet(v);
    await _gunluk.yaz(kanal: kanal, komut: 'iliski', turler: adet.keys.toList(), adet: adet);
    return metin;
  }

  Future<List<AraParcasi>> ara(String sorgu, {Set<AraTur>? turler, int? sinir}) async {
    final sonuc = await _arama.ara(sorgu, turler: turler, sinir: sinir);
    final adet = <String, int>{};
    for (final p in sonuc) {
      adet[p.tur.anahtar] = (adet[p.tur.anahtar] ?? 0) + 1;
    }
    await _gunluk.yaz(kanal: kanal, komut: 'ara', turler: adet.keys.toList(), adet: adet);
    return sonuc;
  }

  /// Sohbet / ikinci görüş isteğine giden veri türlerini yazar (özet zaten kendi satırını yazar).
  Future<void> gunlugeYaz(String komut, {List<String> turler = const [], Map<String, int> adet = const {}}) =>
      _gunluk.yaz(kanal: kanal, komut: komut, turler: turler, adet: adet);
}
