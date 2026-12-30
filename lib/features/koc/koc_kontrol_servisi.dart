import '../claude_api/domain/claude_request.dart' show claudeHaikuModel;
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';
import '../ekran/domain/ekran_suresi.dart';
import '../ekran/ekran_providers.dart';
import '../nobet/domain/nobet.dart';
import '../nobet/nobet_providers.dart';
import '../takvim/domain/calisma_saatleri.dart';
import '../takvim/takvim_providers.dart';
import '../yapilacaklar/yapilacak_providers.dart';
import 'data/koc_gun_kayitlari.dart';
import 'data/koc_mesaj_girdi_okuyucu.dart';
import 'domain/koc_ayarlar.dart';
import 'domain/koc_gorev.dart';
import 'domain/koc_istek.dart';
import 'domain/koc_kontrol.dart';
import 'domain/koc_kullanim.dart';
import 'domain/koc_mesaj_ayarlari.dart';
import 'domain/koc_mesaj_kurallari.dart';
import 'domain/koc_sistem_istemi.dart';
import 'koc_kontrol_koprusu.dart';
import 'koc_providers.dart';

/// Son kontrolün özeti (`app_meta`, cihaza özel): Ayarlar'da "son kontrol" satırı.
const kontrolKaydiAnahtari = 'koc.kontrol_son';

typedef KontrolKaydi = ({DateTime zaman, String ne});

final kontrolKoprusuProvider = Provider<KontrolKoprusu>((ref) => const KontrolKoprusu());

final kontrolKaydiProvider = StreamProvider.autoDispose<KontrolKaydi?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.appMeta)..where((m) => m.metaKey.equals(kontrolKaydiAnahtari))).watchSingleOrNull().map((r) {
    try {
      final j = jsonDecode(r?.metaValue ?? '') as Map<String, Object?>;
      return (zaman: DateTime.fromMillisecondsSinceEpoch((j['zaman']! as num).toInt()), ne: '${j['ne']}');
    } catch (_) {
      return null;
    }
  });
});

Future<KocMesajAyarlari> _ayar(Ref ref) => ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.read(kocMesajVarsayilanAcikProvider));

Future<List<CalismaSaati>> _saatler(Ref ref, DateTime simdi, {int once = 0, int gunSayisi = 1}) async {
  final bas = DateTime(simdi.year, simdi.month, simdi.day - once);
  return calismaSaatleri(await ref.read(takvimDeposuProvider).hepsi(), await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(bas)), bas, gunSayisi: gunSayisi);
}

/// Sıradaki kontrolü ya da daha erkense önbellek tazelemesini telefona kurar (ikisi de yoksa kaldırır). Koç bildirimleri her yeniden planlanınca
/// çağrılır. [acele]: [sonrakiKontrol].
final kontroluKurProvider = Provider<Future<void> Function({bool acele})>((ref) => ({bool acele = false}) async {
      final simdi = ref.read(clockProvider)();
      final t = sonrakiKontrol(
        simdi: simdi,
        ayar: await _ayar(ref),
        takvim: await ref.read(takvimDeposuProvider).hepsi(),
        saatler: await _saatler(ref, simdi, once: 1, gunSayisi: 5),
        acele: acele,
        yazilan: {for (final b in await ref.read(kocBildirimDeposuProvider).sonGunler(gun: 1)) if (b.durum != 'iptal') b.neden},
      );
      final tazeleme = await ref.read(kocTazelemeAniProvider)();
      await ref.read(kontrolKoprusuProvider).kur(t == null || (tazeleme != null && tazeleme.isBefore(t)) ? tazeleme ?? t : t);
    });

/// Telefon uygulamayı uyandırdı: önbellek tazelenir, sonra kontrol yapılır. Sessiz saatte ya da kontrol
/// kapalıyken yalnız tazelenir; öğrenciye bir şey gitmez. [planla]: bildirimler de yeniden kurulsun.
final kocVakitProvider = Provider<Future<({String ne, bool planla})> Function({bool onde})>((ref) => ({bool onde = false}) async {
      String? tazeleme;
      try {
        tazeleme = await ref.read(kocTazeleProvider)();
      } catch (_) {}
      final ayar = await _ayar(ref);
      if (!ayar.acik || !ayar.kontrol || kontrolSessiz(ref.read(clockProvider)(), await ref.read(takvimDeposuProvider).hepsi(), ayar)) {
        return (ne: tazeleme ?? 'sessiz saat', planla: false);
      }
      final ne = await ref.read(kocKontrolProvider)(onde: onde);
      return (ne: [?tazeleme, ne].join('; '), planla: true);
    });

/// [kocVakitProvider]'dan sonra sıradaki uyanışı kurar.
final kocVakitSonrasiProvider = Provider<Future<void> Function({required bool planla})>((ref) => ({required bool planla}) =>
    planla ? ref.read(kocYenidenPlanlaProvider)(sor: false, kontrolden: true) : ref.read(kontroluKurProvider)());

/// Kontrolün kendisi: ölçer, bakar, söylenecek bir şey varsa koça yazdırır. [onde]: uygulama ekranda
/// (o zaman yazılmaz; ekrandaki koç zaten sorar). Dönen: ne olduğu (kayıt ve deneme için).
final kocKontrolProvider = Provider<Future<String> Function({bool onde})>((ref) => ({bool onde = false}) async {
      final simdi = ref.read(clockProvider)();
      Future<String> bak() async {
        final ayar = await _ayar(ref);
        if (!ayar.acik || !ayar.kontrol) return 'kapalı';
        await ref.read(ekranSuresiniOlcProvider)().timeout(const Duration(seconds: 15), onTimeout: () {});
        if (onde) return 'uygulama açıktı';
        final g = await _girdi(ref, simdi, ayar);
        final adaylar = bulgular(g);
        if (adaylar.isEmpty) return 'söylenecek bir şey yok';
        if (!await ref.read(kocBildirimServisiProvider).izinVar()) return 'bildirim izni kapalı';
        final kural = KocMesajGirdisi(simdi: simdi, ayar: ayar, gecmis: [for (final b in await ref.read(kocBildirimDeposuProvider).sonGunler()) b.kayit]);
        for (final b in adaylar) {
          if (!kocMesajKarari(kural, KocOlay(simdi, MesajSablonu.kontrol, b.yedek, b.anahtar)).varMi) continue;
          final (:metin, :koc) = await _yazdir(ref, g, b, kural);
          await ref.read(kocBildirimServisiProvider).kontrolGonder(metin: metin, neden: b.anahtar, zaman: ref.read(clockProvider)());
          return '${b.tur.name} mesajı gitti${koc ? '' : ' (hazır metin)'}';
        }
        return 'yeni bir şey yok';
      }

      String ne;
      try {
        ne = await bak();
      } catch (_) {
        ne = 'kontrol yarım kaldı';
      }
      try {
        final db = ref.read(appDatabaseProvider);
        await db.into(db.appMeta).insertOnConflictUpdate(
            AppMetaCompanion.insert(metaKey: kontrolKaydiAnahtari, metaValue: jsonEncode({'zaman': simdi.millisecondsSinceEpoch, 'ne': ne})));
      } catch (_) {}
      return ne;
    });

TelefonKullanimi _kullanim(Iterable<UygulamaSuresi> l) {
  final u = [for (final x in l) (ad: x.ad, dk: x.dk)]..sort((a, b) => b.dk.compareTo(a.dk));
  return (dk: u.fold(0, (t, x) => t + x.dk), uygulamalar: u);
}

Future<KontrolGirdisi> _girdi(Ref ref, DateTime simdi, KocMesajAyarlari ayar) async {
  final gun = DateTime(simdi.year, simdi.month, simdi.day);
  final takvim = await ref.read(takvimDeposuProvider).hepsi();
  final yapilacaklar = await ref.read(yapilacakDeposuProvider).hepsi();
  final olcum = [
    for (final o in await ref.read(ekranSuresiDeposuProvider).son(baslangic: DateTime(gun.year, gun.month, gun.day - 7)))
      if (o.baglam == 'gun') o,
  ];
  final bugun = olcum.where((o) => !o.bas.isBefore(gun)).firstOrNull;
  final onceki = [for (final o in olcum) if (o.bas.isBefore(gun)) o.toplamDk];
  final kaynak = ref.read(ekranSuresiKaynagiProvider);
  final izin = kaynak.destekleniyor && await kaynak.izinVarMi();
  final nobet = await ref.read(nobetAyariProvider.future);
  final sonSaat = izin ? await kaynak.kullanim(simdi.subtract(const Duration(hours: 1)), simdi) : null;
  final etut = (await ref.read(kocGorevDeposuProvider).hepsi()).where((g) => g.id == gorevEtut).firstOrNull;
  return KontrolGirdisi(
    simdi: simdi,
    ayar: ayar,
    takvim: takvim,
    saatler: await _saatler(ref, simdi, once: 1, gunSayisi: 2),
    oturumlar: await oturumAraliklari(ref.read(appDatabaseProvider), simdi),
    yapilacaklar: yapilacaklar,
    bugunTelefon: izin && bugun != null ? _kullanim(bugun.uygulamalar) : null,
    sonSaat: sonSaat == null ? null : _kullanim(sonSaat.where((u) => !nobet.izinli.containsKey(u.paket))),
    ortalamaDk: onceki.length < 3 ? null : onceki.reduce((a, b) => a + b) ~/ onceki.length,
    etutSorulur: etut?.gunde(simdi) ?? false,
    nobette: nobetPencereleri(
      ayar: nobet,
      mesaj: ayar,
      takvim: takvim,
      planlar: await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(gun)),
      yapilacaklar: yapilacaklar,
      simdi: simdi,
      gunSayisi: 1,
    ).any((p) => p.uyar && !p.bas.isAfter(simdi) && p.bit.isAfter(simdi)),
    sorulan: {
      for (final r in await ref.read(appDatabaseProvider).customSelect("SELECT anahtar FROM koc_takipler WHERE anahtar IS NOT NULL AND durum != 'acik'").get()) r.read<String>('anahtar'),
    },
    okulYazildi: (await gunKayitlari(ref.read(appDatabaseProvider), gun)).okul,
  );
}

/// Üst üste bu kadar kontrol mesajı açılmadıysa sıradakiler hazır metinle gider: okunmayan mesaja token
/// harcanmaz.
const okunmayanSinir = 3;

/// Koçun yazması için en uzun bekleyiş; sonra hazır metin gider.
const kontrolYazmaSuresi = Duration(seconds: 60);

Future<({String metin, bool koc})> _yazdir(Ref ref, KontrolGirdisi g, Bulgu b, KocMesajGirdisi kural) async {
  final hazir = (metin: b.yedek, koc: false);
  try {
    final onceki = [for (final r in kural.gecmis) if (r.kontrolMu && !r.iptal) r]..sort((x, y) => y.zaman.compareTo(x.zaman));
    if (onceki.length >= okunmayanSinir && onceki.take(okunmayanSinir).every((r) => r.acildi == null && r.cevaplandi == null)) return hazir;
    final ayar = await ref.read(kocAyarDeposuProvider).oku();
    // Düz hatırlatmayı telefon yazar; koç karşılamayı ve telefon süresi mesajını yazar.
    if (ayar.yerel && (b.tur == BulguTuru.calisma || b.tur == BulguTuru.odev)) return hazir;
    if (sinirDoldu(await ref.read(kocKullanimDeposuProvider).bugun(), ayar.gunlukSent)) return hazir;
    final c = b.saat;
    final kaynak = ref.read(ekranSuresiKaynagiProvider);
    final saatte = c != null && kaynak.destekleniyor && await kaynak.izinVarMi() ? await kaynak.kullanim(c.bas, c.bit) : null;
    final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
    final son = [
      for (final m in uygunMesajlar(await ref.read(kocSohbetDeposuProvider).hepsi(son: 12), gizli))
        if (m.rol == 'koc' && m.metin.isNotEmpty && g.simdi.difference(m.zaman) < const Duration(days: 2)) m.metin,
    ];
    // Bir iki cümlelik karşılama: olgular hazırdır, küçük model yeter.
    final model = ayar.duzen == KocDuzeni.guclu ? ayar.model.modelKimligi : claudeHaikuModel;
    final yanit = await ref.read(kocTekIstekProvider).yaz(
          model: model,
          sistem: '${kocDavranis(await ref.read(kocAyarDeposuProvider).yonergeOku())}\n\n$kontrolIstemi',
          metin: kontrolOlgulari(
            g,
            b,
            saatTelefonu: saatte == null ? null : _kullanim(saatte),
            sonYazilan: son.length > 3 ? son.sublist(son.length - 3) : son,
            hakkimda: [for (final h in await ref.read(kocHakkimdaDeposuProvider).hepsi()) if (!gizli.gizliMi('koc_hakkimda', h.id)) h.metin],
          ),
          maxTokens: 2000,
        ).timeout(kontrolYazmaSuresi);
    if (yanit == null) return hazir;
    await ref.read(kocKullanimDeposuProvider).ekle(yanit.token, model: model, isi: KocIsi.kontrol);
    final m = yanit.reddedildi ? null : kontrolMetni(yanit.metin);
    return m == null ? hazir : (metin: m, koc: true);
  } catch (_) {
    // Ağ yok, anahtar yok ya da okunamadı, süre doldu: hazır metin gider.
    return hazir;
  }
}
