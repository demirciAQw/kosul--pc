import 'dart:async';
import 'dart:io' show File;
import 'dart:ui' show PlatformDispatcher;

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/app_version.dart';
import '../../core/di/core_providers.dart';
import '../../core/utils/is_sirasi.dart';
import '../../core/media/media_storage.dart';
import '../../core/media/photo_capture_service.dart';
import '../claude_api/claude_providers.dart';
import '../claude_api/domain/claude_error.dart';
import '../claude_api/domain/claude_request.dart' show aracGirdiHatasi, claudeHaikuModel;
import '../settings/settings_providers.dart' show reminderServiceProvider;
import '../../core/notifications/reminder_service.dart';
import '../../app/routes.dart';
import '../alarm/alarm_providers.dart';
import '../alarm/domain/alarm.dart';
import '../nobet/domain/anlasma.dart' show anlasmaOzeti;
import '../nobet/nobet_providers.dart';
import '../anlik/anlik_providers.dart';
import '../ekran/ekran_providers.dart';
import '../library/library_providers.dart';
import '../notes/notes_providers.dart';
import '../question_bank/question_bank_providers.dart';
import '../saglik/domain/saglik.dart';
import '../saglik/saglik_providers.dart';
import '../takvim/domain/calisma_saatleri.dart';
import '../takvim/domain/takvim.dart' show takvimOzeti;
import '../takvim/takvim_providers.dart';
import '../uzun/domain/uzun_gorev.dart';
import '../uzun/uzun_providers.dart';
import '../yapilacaklar/domain/yapilacak.dart';
import '../yapilacaklar/yapilacak_providers.dart';
import 'data/koc_arac_yurutucu.dart';
import 'data/koc_bekleyen_deposu.dart';
import 'data/koc_bilgi_deposu.dart';
import 'data/koc_cizelge_deposu.dart';
import 'data/koc_dosya_deposu.dart';
import 'data/koc_form_kaydi.dart';
import 'data/koc_gorev_deposu.dart';
import 'data/koc_tablo_deposu.dart';
import 'data/koc_web_deposu.dart';
import 'data/koc_kanal_deposu.dart';
import 'data/koc_proje_deposu.dart';
import 'data/koc_sicak_deposu.dart';
import 'data/koc_sohbet_bakimi.dart';
import 'domain/gun_raporu.dart';
import 'domain/kisa_kimlik.dart';
import 'domain/koc_arac_tanimlari.dart';
import 'domain/koc_gunluk.dart';
import 'domain/koc_kayit.dart';
import 'domain/konu_durumu.dart';
import 'domain/gunluk_plan.dart';
import 'domain/konu_sirasi.dart';
import 'domain/verim.dart';
import 'data/verim_okuyucu.dart';
import 'domain/meb_sirasi.dart';
import 'domain/koc_bilgi.dart';
import 'domain/gun_cizelgesi.dart';
import 'domain/koc_cizelge.dart';
import 'domain/koc_dosya.dart';
import 'domain/koc_genel.dart';
import 'domain/koc_hedef.dart';
import 'domain/koc_proje.dart';
import 'domain/koc_rehber.dart';
import 'domain/koc_secim.dart';
import 'domain/koc_sicak.dart';
import 'domain/koc_sistem_istemi.dart' show kocDarKurallari;
import 'domain/koc_sohbet_baglami.dart';
import 'domain/koc_sohbet_ozeti.dart';
import 'domain/koc_zaman.dart';
import 'domain/koc_v10_baglam.dart';
import 'domain/koc_web.dart';
import 'domain/koc_yerel_cevap.dart';
import 'data/claude_coach_model.dart';
import 'data/koc_araclari.dart';
import 'data/koc_bildirim_deposu.dart';
import 'koc_arka_plan.dart';
import 'koc_bildirim_servisi.dart';
import 'koc_kontrol_servisi.dart';
import 'soru_kirpici.dart';
import 'data/koc_mesaj_girdi_okuyucu.dart';
import '../ekran/domain/ekran_suresi.dart' show ekranSureMetni;
import 'data/koc_gunluk_deposu.dart';
import 'data/koc_soru_defteri.dart';
import 'data/koc_soru_servisi.dart';
import 'data/koc_ayar_deposu.dart';
import 'data/koc_gizli_deposu.dart';
import 'data/koc_hakkimda_deposu.dart';
import 'data/koc_kullanim_deposu.dart';
import 'data/koc_sohbet_deposu.dart';
import 'domain/coach_model.dart';
import 'domain/koc_ayarlar.dart';
import 'domain/koc_yol.dart';
import 'domain/koc_gizli.dart';
import 'domain/koc_gorev.dart';
import 'domain/koc_tablo.dart';
import 'domain/koc_hakkimda_oneri.dart';
import 'domain/koc_istek.dart';
import 'domain/koc_kilit.dart';
import 'domain/koc_kullanim.dart';
import 'domain/koc_mesaj_ayarlari.dart';
import 'domain/koc_mesaj_kurallari.dart';
import 'domain/koc_sorular.dart';

export 'domain/koc_istek.dart' show kocIslemKaynagi;

/// Gizli kayıtlardan soru kartı kimlikleri (rapora girmesin).
Set<String> kocGizliSoruKimlikleri(GizliKume? k) => {
      if (k != null)
        for (final id in k.ids)
          if (gizliIdAyir(id) case (:final tablo, :final satirId) when tablo == 'question_cards') satirId,
    };

final kocSohbetDeposuProvider = Provider((ref) => KocSohbetDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocHakkimdaDeposuProvider = Provider((ref) => KocHakkimdaDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocGizliDeposuProvider = Provider((ref) => KocGizliDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocKullanimDeposuProvider = Provider((ref) => KocKullanimDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocAyarDeposuProvider = Provider((ref) => KocAyarDeposu(ref.watch(appDatabaseProvider)));
final kocWebDeposuProvider = Provider((ref) => KocWebDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

/// Bugün yapılan web araması ve web'e bakılan cevaplardan onay bekleyen kayıtlar.
final kocWebBugunProvider = StreamProvider.autoDispose<int>((ref) => ref.watch(kocWebDeposuProvider).bugunIzle());
final kocWebOnayProvider = StreamProvider.autoDispose<List<WebOnayi>>((ref) => ref.watch(kocWebDeposuProvider).onayIzle());

/// Öğrencinin değiştirdiği koç yönergesi (null: özgün).
final kocYonergeProvider = StreamProvider.autoDispose<String?>((ref) => ref.watch(kocAyarDeposuProvider).yonergeIzle());

/// Koçun veriye tek kapısı, kanal 'uygulama'. Parametre: uyku verisi dahil mi
/// (Ayarlar > Uyku, stres ve hareket'te uyku açıksa true).
final kocAraclariProvider = Provider.family<KocAraclari, bool>(
  (ref, uyku) => KocAraclari(ref.watch(appDatabaseProvider), kanal: 'uygulama', uyku: uyku, clock: ref.watch(clockProvider)),
);

final kocKanalDeposuProvider = Provider((ref) => KocKanalDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocKanallarProvider = StreamProvider<List<KocKanal>>((ref) => ref.watch(kocKanalDeposuProvider).izle());
final kocArsivKanallarProvider = StreamProvider.autoDispose<List<KocKanal>>((ref) => ref.watch(kocKanalDeposuProvider).izle(arsivli: true));

/// Her sohbetin son mesajı (liste için; ana kanal dahil).
final kocSohbetSonlariProvider = StreamProvider.autoDispose<Map<String, KocSohbetSonu>>((ref) => ref.watch(kocSohbetDeposuProvider).sonlariIzle());

final kocProjeDeposuProvider = Provider((ref) => KocProjeDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

/// Arşivlenenler dahil bütün projeler.
final kocProjelerProvider = StreamProvider<List<KocProje>>((ref) => ref.watch(kocProjeDeposuProvider).izle());

final kocHedefDeposuProvider = Provider((ref) => KocHedefDeposu(ref.watch(appDatabaseProvider)));
final kocHedefProvider = StreamProvider<KocHedef>((ref) => ref.watch(kocHedefDeposuProvider).izle());

/// Koç ekranında açık kanal (ana kanal ya da bir sohbet).
class KocAktifKanal extends Notifier<String> {
  @override
  String build() => anaKanal;

  void sec(String kanal) => state = kanal;
}

final kocAktifKanalProvider = NotifierProvider<KocAktifKanal, String>(KocAktifKanal.new);

/// Ekranda bir kerede yüklenen mesaj sayısı; yukarı kaydırdıkça bu kadar daha gelir.
const kocSayfaBoyu = 60;

/// Açık kanalda yüklenen en yeni mesaj sayısı. Kanal değişince başa döner.
class KocYuklenen extends Notifier<int> {
  @override
  int build() {
    ref.watch(kocAktifKanalProvider);
    return kocSayfaBoyu;
  }

  void dahaFazla() => state += kocSayfaBoyu;

  /// Aranan mesaj görünsün diye en az [n] mesaj yüklenir.
  void enAz(int n) => state = n > state ? n : state;
}

final kocYuklenenProvider = NotifierProvider<KocYuklenen, int>(KocYuklenen.new);

/// Açık kanalın yüklenmiş mesajları.
final kocSohbetProvider = StreamProvider<List<KocMesaj>>((ref) {
  final kanal = ref.watch(kocAktifKanalProvider);
  if (yeniKanalMi(kanal)) return Stream.value(const []);
  return ref.watch(kocSohbetDeposuProvider).izle(kanal: kanal, son: ref.watch(kocYuklenenProvider));
});

/// Bütün sohbetlerin son mesajları (Ayarlar: bugünkü sohbet süresi).
final kocSonMesajlarProvider = StreamProvider.autoDispose<List<KocMesaj>>((ref) => ref.watch(kocSohbetDeposuProvider).izle(kanal: null, son: 300));

/// Yazma alanının sohbet başına taslağı (uygulama açık kaldıkça durur).
class KocTaslak {
  const KocTaslak({this.metin = '', this.ekler = const []});
  final String metin;
  final List<String> ekler;
  bool get bos => metin.trim().isEmpty && ekler.isEmpty;
}

final kocTaslaklarProvider = Provider<Map<String, KocTaslak>>((ref) => {});

/// Düzenlenen mesaj (yazma alanı onun metnini gösterir).
class KocDuzenlenen extends Notifier<KocMesaj?> {
  @override
  KocMesaj? build() {
    ref.watch(kocAktifKanalProvider);
    return null;
  }

  void sec(KocMesaj? m) => state = m;
}

final kocDuzenlenenProvider = NotifierProvider<KocDuzenlenen, KocMesaj?>(KocDuzenlenen.new);

/// Aramadan seçilen mesaj: sohbet ekranı oraya gider ve seçimi boşaltır.
class KocHedefMesaj extends Notifier<KocMesaj?> {
  @override
  KocMesaj? build() => null;
  void sec(KocMesaj? m) => state = m;
}

final kocHedefMesajProvider = NotifierProvider<KocHedefMesaj, KocMesaj?>(KocHedefMesaj.new);

/// "Koçla keşif": üstte sorular, altta koç. [sec]: öğrencinin baktığı soru.
class KocKesif extends Notifier<GosterilenSorular?> {
  @override
  GosterilenSorular? build() => null;
  void goster(GosterilenSorular g) => state = GosterilenSorular(idler: g.idler, sec: g.sec ?? (g.idler.contains(state?.sec) ? state!.sec : g.idler.first), baslik: g.baslik ?? state?.baslik);
  void sec(String id) {
    final s = state;
    if (s != null && s.sec != id && s.idler.contains(id)) state = GosterilenSorular(idler: s.idler, sec: id, baslik: s.baslik);
  }

  void kapat() => state = null;
}

final kocKesifProvider = NotifierProvider<KocKesif, GosterilenSorular?>(KocKesif.new);

/// Koç, keşif kapalıyken soru gösterince artar: Koç sekmesi keşif ekranını açar.
class KocKesifIstegi extends Notifier<int> {
  @override
  int build() => 0;
  void iste() => state++;
}

final kocKesifIstegiProvider = NotifierProvider<KocKesifIstegi, int>(KocKesifIstegi.new);

/// Koçun araçlarını çalıştıran nesne (koç yazdıklarını `claude` kaynağıyla deftere geçirir).
final kocAracYurutucuProvider = Provider<KocAracYurutucu>((ref) => KocAracYurutucu(
      db: ref.watch(appDatabaseProvider),
      araclar: ref.watch(kocAraclariProvider(false)),
      takvim: ref.watch(takvimDeposuProvider),
      yapilacak: ref.watch(yapilacakDeposuProvider),
      kutuphane: ref.watch(libraryRepositoryProvider),
      anlik: ref.watch(anlikRepositoryProvider),
      gizli: ref.watch(kocGizliDeposuProvider),
      cizelge: ref.watch(kocCizelgeDeposuProvider),
      sorular: ref.watch(questionCardRepositoryProvider),
      notlar: ref.watch(noteRepositoryProvider),
      bilgi: ref.watch(kocBilgiDeposuProvider),
      projeler: ref.watch(kocProjeDeposuProvider),
      saglik: ref.watch(saglikDeposuProvider),
      alarmlar: ref.watch(alarmDeposuProvider),
      planlar: ref.watch(oturumPlaniDeposuProvider),
      uzun: ref.watch(uzunGorevDeposuProvider),
      medya: _medyaVarsa(ref),
      kirp: ref.watch(soruKirpiciProvider),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
    ));

/// Fotoğraf deposu `main()` içinde verilir; verilmemişse (testler) fotoğraflı araçlar hata döner.
MediaStorage? _medyaVarsa(Ref ref) {
  try {
    return ref.watch(mediaStorageProvider);
  } catch (_) {
    return null;
  }
}

final kocDosyaDeposuProvider = Provider<KocDosyaDeposu>((ref) => KocDosyaDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

/// Sohbet dosyalarının adları (balon ve ek çipi için).
final kocDosyalarProvider = StreamProvider<Map<String, KocDosya>>((ref) => ref.watch(kocDosyaDeposuProvider).izle());

/// Bilgi deposu: koçun dosyalardan ve sohbetten çıkardığı kalıcı bilgiler.
final kocBilgiDeposuProvider = Provider<KocBilgiDeposu>((ref) => KocBilgiDeposu(
      ref.watch(appDatabaseProvider),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
    ));

final kocBilgilerProvider = StreamProvider<List<BilgiGozlemi>>((ref) => ref.watch(kocBilgiDeposuProvider).izle());

final kocGorevDeposuProvider = Provider((ref) => KocGorevDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));
final kocTabloDeposuProvider = Provider((ref) => KocTabloDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));
final kocFormKaydiProvider = Provider((ref) => KocFormKaydi(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));

/// Tablolar, görevler ya da onları besleyen kayıtlar değişince yeni değer (ekranlar tazelensin).
final kocDosyaSurumProvider = StreamProvider.autoDispose<int>((ref) async* {
  final db = ref.watch(appDatabaseProvider);
  var n = 0;
  yield n;
  final degisim = db.tableUpdates(TableUpdateQuery.onAllTables([
    db.kocGorevler, db.kocTablolar, db.kocTabloSatirlari, db.kocTakipler, db.saglikGunluk, db.okuldaIslenen, db.oturumPlanlari, db.takvimKalemleri, db.ekranSuresi, //
  ]));
  await for (final _ in degisim) {
    yield ++n;
  }
});

/// Koçun görevleri, bugünkü hâlleriyle.
final kocGorevHalleriProvider = FutureProvider.autoDispose<List<GorevHali>>((ref) {
  ref.watch(kocDosyaSurumProvider);
  return ref.watch(kocSoruServisiProvider).gorevHalleriOku();
});

/// Bütün tablolar (arşivdekiler dahil).
final kocTablolarProvider = StreamProvider.autoDispose<List<KocTablo>>((ref) => ref.watch(kocTabloDeposuProvider).izle());

/// Bir tablonun son [kocTabloGunu] günü.
const kocTabloGunu = 90;
final kocTabloSatirlariProvider = FutureProvider.autoDispose.family<List<TabloSatiri>, String>((ref, id) async {
  ref.watch(kocDosyaSurumProvider);
  final depo = ref.watch(kocTabloDeposuProvider);
  final t = await depo.bul(id);
  final s = ref.watch(clockProvider)();
  return t == null ? const [] : depo.satirlar(t, bas: gunAnahtariYaz(DateTime(s.year, s.month, s.day - kocTabloGunu)), bit: gunAnahtariYaz(s));
});

/// Başka ekrandan yazma alanına konacak metin ("Yeni tablo", "Koça okut").
class KocYazilacak extends Notifier<KocTaslak?> {
  @override
  KocTaslak? build() => null;
  void sec(KocTaslak? t) => state = t;
}

final kocYazilacakProvider = NotifierProvider<KocYazilacak, KocTaslak?>(KocYazilacak.new);

final kocCizelgeDeposuProvider = Provider<KocCizelgeDeposu>((ref) => KocCizelgeDeposu(
      ref.watch(appDatabaseProvider),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
    ));
final kocHakkimdaProvider = StreamProvider<List<HakkimdaSatiri>>((ref) => ref.watch(kocHakkimdaDeposuProvider).izle());
final kocGizliProvider = StreamProvider<GizliKume>((ref) => ref.watch(kocGizliDeposuProvider).izle());
final kocKullanimProvider = StreamProvider<KocKullanimGunu>((ref) => ref.watch(kocKullanimDeposuProvider).izle());
final kocHarcamaDokumuProvider = StreamProvider.autoDispose<List<({KocIsi isi, int bugun, int ay})>>((ref) => ref.watch(kocKullanimDeposuProvider).dokumIzle());
final kocAyTutariProvider = StreamProvider.autoDispose<int>((ref) => ref.watch(kocKullanimDeposuProvider).ayIzle());

final kocBilgiGorulduProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(kocAyarDeposuProvider).bilgiGoruldu());

class KocAyarlarNotifier extends AsyncNotifier<KocAyarlari> {
  @override
  Future<KocAyarlari> build() => ref.watch(kocAyarDeposuProvider).oku();

  Future<void> guncelle(KocAyarlari a) async {
    await ref.read(kocAyarDeposuProvider).yaz(a);
    state = AsyncData(a);
  }
}

final kocAyarlarProvider = AsyncNotifierProvider<KocAyarlarNotifier, KocAyarlari>(KocAyarlarNotifier.new);

// --- Koç mesajları (G4, şema 25): yerel bildirimler ----------------------------------------------

final kocBildirimDeposuProvider = Provider((ref) => KocBildirimDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));

/// Telefonda açık, tablette (kısa kenar >= 600 dp) kapalı varsayılan. Testte geçersiz kılınabilir.
final kocMesajVarsayilanAcikProvider = Provider<bool>((ref) {
  final views = PlatformDispatcher.instance.views;
  if (views.isEmpty) return true;
  final v = views.first;
  return varsayilanAcikMi(v.physicalSize.shortestSide / v.devicePixelRatio);
});

/// Bildirim planlama YALNIZ Android'de çalışır (masaüstünde hiç). Testte geçersiz kılınabilir.
final kocBildirimAktifProvider = Provider<bool>((ref) => isAndroid);

final kocBildirimServisiProvider = Provider<KocBildirimServisi>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final bildirimler = ref.watch(kocBildirimDeposuProvider);
  return KocBildirimServisi(
    bildirimler: bildirimler,
    girdiOkuyucu: KocMesajGirdiOkuyucu(db, bildirimler),
    sohbet: ref.watch(kocSohbetDeposuProvider),
    ayarOku: () => ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.read(kocMesajVarsayilanAcikProvider)),
    clock: ref.watch(clockProvider),
    takvimOku: () => ref.read(takvimDeposuProvider).hepsi(),
    sorular: ref.watch(kocSoruServisiProvider),
  );
});

/// Koçun kendiliğinden sorduğu sorular (Claude'a istek gitmez).
final kocSoruServisiProvider = Provider<KocSoruServisi>((ref) => KocSoruServisi(
      ref.watch(appDatabaseProvider),
      sohbet: ref.watch(kocSohbetDeposuProvider),
      ayarOku: () => ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.read(kocMesajVarsayilanAcikProvider)),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
      kanitIste: () async => (await ref.read(kocAyarDeposuProvider).oku()).kanit,
    ));

/// Kanıt fotoğrafı: yalnız kamera (galeriden eski bir resim seçilemez). Dönen: medya yolu; vazgeçilirse null.
final kanitCekProvider = Provider<Future<String?> Function()>((ref) => () async {
      final kamera = ref.read(photoCaptureProvider)..fast = true;
      final gecici = await kamera.pickToTemp(PhotoSource.camera);
      if (gecici == null) return null;
      final medya = ref.read(mediaStorageProvider);
      try {
        return await medya.importFile(gecici, bucket: 'notes');
      } finally {
        await medya.discardTemp(gecici);
      }
    });

/// Cevap bekleyen soru (Bugün'deki kart); yoksa null.
/// Bugün verilen, kapatılmamış rapor (kart); içeriği güncel kayıtlardan çizilir.
final kocRaporKaydiProvider = StreamProvider<RaporKaydi?>((ref) => ref.watch(kocSoruServisiProvider).raporIzle());

final kocBekleyenSoruProvider = StreamProvider<KocSoru?>((ref) => ref.watch(kocSoruServisiProvider).izle());

final kocGunlukDeposuProvider = Provider((ref) => KocGunlukDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider), ids: ref.watch(idGeneratorProvider)));

/// Koçun takvimi değişince yeni değer (ekran tazelensin).
final kocGunlukSurumProvider = StreamProvider.autoDispose<int>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.customSelect('SELECT COALESCE(SUM(updated_at), 0) + COUNT(*) AS n FROM koc_gunluk', readsFrom: {db.kocGunluk}).watchSingle().map((r) => r.read<int>('n'));
});

final kocOzetDeposuProvider = Provider((ref) => KocOzetDeposu(ref.watch(appDatabaseProvider)));

/// Araçsız tek istek: sohbet özeti ve kontrol mesajı.
final kocTekIstekProvider = Provider((ref) => ClaudeTekIstek(client: ref.watch(claudeClientProvider), anahtar: ref.watch(claudeAnahtarOkuyucuProvider)));

/// Tur bittikten sonra çalışan özet ve ad bakımı (null: çalışmaz).
final kocSohbetBakimiProvider = Provider<KocSohbetBakimi?>((ref) => KocSohbetBakimi(
      ozetler: ref.watch(kocOzetDeposuProvider),
      kanallar: ref.watch(kocKanalDeposuProvider),
      haiku: ref.watch(kocTekIstekProvider),
    ));

/// Uygulama açılınca ve veri değişince (yalnız Android): sorulacak bir şey varsa sorar, sonra
/// bildirimleri, alarmları ve hatırlatmaları yeniden kurar. Her adımın hatası yutulur: planlama
/// uygulamayı bozmaz. [sor] false: uygulama arkaya gidiyor, yeni soru sorulmaz. [kontrolden]: kapalıyken
/// yapılan kontrolün ardından çağrıldı.
final kocYenidenPlanlaProvider = Provider<Future<void> Function({bool sor, bool kontrolden})>((ref) {
    final sira = IsSirasi();
    return ({bool sor = true, bool kontrolden = false}) => sira.ekle(() async {
      Future<void> dene(Future<void> Function() f) async {
        try {
          await f();
        } catch (_) {}
      }

      if (!ref.read(kocBildirimAktifProvider)) return;
      if (sor) {
        // Önce rapor, sonra soru: okuldan gelince önce günün kalanı, altında ödev sorusu.
        await dene(() async => await ref.read(kocSoruServisiProvider).raporVer());
        await dene(() async => await ref.read(kocSoruServisiProvider).guncelle());
      }
      await dene(() async => await ref.read(kocBildirimServisiProvider).yenidenPlanla());
      await dene(ref.read(nobetiKurProvider));
      await dene(ref.read(alarmlariKurProvider));
      await dene(ref.read(hatirlatmalariKurProvider));
      await dene(() => ref.read(kontroluKurProvider)(acele: !kontrolden));
    });
    });

/// Ödev/görev ve çalışma saati hatırlatmaları (koç sorularından bağımsız).
final hatirlatmalariKurProvider = Provider<Future<void> Function()>((ref) {
    final sira = IsSirasi();
    return () => sira.ekle(() async {
      final servis = ref.read(reminderServiceProvider);
      final simdi = ref.read(clockProvider)();
      final ayar = await ref.read(alarmDeposuProvider).ayarOku();
      final takvim = await ref.read(takvimDeposuProvider).hepsi();
      await servis.topluKur(
        ReminderService.yapilacakIlkId,
        [
          // Ders, DYK ve etüt sürerken hatırlatma gelmez: bitince gelir.
          for (final h in hatirlatmaBildirimleri(yapilacakHatirlatmalari(
              [...await ref.read(yapilacakDeposuProvider).hepsi(), ...uzunHatirlatilacaklar(await ref.read(uzunGorevDeposuProvider).hepsi())], simdi, saatDk: ayar.odevDk)))
            (mesgulBitisi(takvim, h.$1)?.add(const Duration(minutes: 10)) ?? h.$1, h.$2, h.$3),
        ],
        git: AppRoutes.yapilacaklar,
      );
      final gun = DateTime(simdi.year, simdi.month, simdi.day);
      await servis.topluKur(
        ReminderService.calismaIlkId,
        calismaHatirlatmalari(
          saatler: calismaSaatleri(takvim, await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(gun)), gun, gunSayisi: 7),
          takvim: takvim,
          alarmlar: await ref.read(alarmDeposuProvider).hepsi(),
          simdi: simdi,
          ayar: ayar,
        ),
        git: AppRoutes.home,
      );
    });
    });

class KocMesajAyarlariNotifier extends AsyncNotifier<KocMesajAyarlari> {
  @override
  Future<KocMesajAyarlari> build() =>
      ref.watch(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.watch(kocMesajVarsayilanAcikProvider));

  /// Yazar ve (Android'de) mesajları yeniden planlar.
  Future<void> guncelle(KocMesajAyarlari a) async {
    await ref.read(kocAyarDeposuProvider).mesajYaz(a);
    state = AsyncData(a);
    await ref.read(kocYenidenPlanlaProvider)();
  }
}

final kocMesajAyarlariProvider = AsyncNotifierProvider<KocMesajAyarlariNotifier, KocMesajAyarlari>(KocMesajAyarlariNotifier.new);

/// Ayarlar önizlemesi: şu an planlanacak mesajlar (ayar ya da veri değişince tazelenir).
final kocPlanOnizlemeProvider = FutureProvider.autoDispose<List<PlanlananMesaj>>((ref) {
  ref.watch(kocMesajAyarlariProvider);
  ref.watch(kocMesajVeriDegisimiProvider);
  return ref.watch(kocBildirimServisiProvider).onizle();
});

/// Mesaj girdilerini etkileyen veri (Anlık, oturum, plan, sohbet) değişince yeni değer üretir.
/// Tek, hafif sorgu; değer her ilgili düzenlemede değişir (Drift aynı sonucu yinelemez).
final kocMesajVeriDegisimiProvider = StreamProvider<String>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .customSelect(
        'SELECT (SELECT COUNT(*) FROM anlik_notes) || \'/\' || (SELECT COUNT(*) || \':\' || COALESCE(SUM(ended_at), 0) FROM study_sessions) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(is_done), 0) FROM plan_tasks) || \'/\' || (SELECT COUNT(*) FROM study_plans WHERE completed_at IS NULL) || \'/\' || '
        '(SELECT COUNT(*) FROM koc_sohbet) || \'/\' || (SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM yapilacaklar) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM takvim_kalemleri) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(sorulacak), 0) || \':\' || COALESCE(SUM(durum IN (\'acik\', \'soruldu\')), 0) FROM koc_takipler) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM oturum_planlari) || \'/\' || (SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM uzun_gorevler) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM alarmlar) || \'/\' || (SELECT COUNT(*) FROM okulda_islenen) || \'/\' || '
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(updated_at), 0) FROM koc_gorevler) || \'/\' || (SELECT COUNT(*) FROM koc_tablo_satirlari) || \'/\' || (SELECT COUNT(uyku_toplam_dk) FROM saglik_gunluk) || \'/\' || '
        '(SELECT COUNT(*) FROM mock_exams) || \'/\' || (SELECT COUNT(*) FROM question_cards WHERE mock_exam_id IS NOT NULL) AS koc_mesaj_degisim',
        readsFrom: {db.anlikNotes, db.studySessions, db.planTasks, db.studyPlans, db.kocSohbet, db.yapilacaklar, db.takvimKalemleri, db.kocTakipler, db.oturumPlanlari, db.uzunGorevler, db.alarmlar, db.okuldaIslenen, db.mockExams, db.questionCards, db.kocGorevler, db.kocTabloSatirlari, db.saglikGunluk},
      )
      .watchSingle()
      .map((r) => r.read<String>('koc_mesaj_degisim'));
});

/// Yarıda kalan turun saklandığı dosya (`main()` verir; verilmezse saklanmaz).
final kocBekleyenDosyaProvider = Provider<File?>((ref) => null);
final kocBekleyenDeposuProvider = Provider<KocBekleyenDeposu?>((ref) {
  final f = ref.watch(kocBekleyenDosyaProvider);
  return f == null ? null : KocBekleyenDeposu(f);
});

/// Önbellekte duran son isteğin dosyası (`main()` ve ekransız kontrol verir; verilmezse bellekte durur).
final kocSicakDosyaProvider = Provider<File?>((ref) => null);
final kocSicakDeposuProvider = Provider<KocSicakDeposu>((ref) => KocSicakDeposu(ref.watch(kocSicakDosyaProvider)));

/// Son isteğin başını süresi dolmadan tazeler (koc_sicak.dart): cevap istenmez, sohbete bir şey yazılmaz.
/// Dönen: ne olduğu; yapılacak bir şey yoksa null.
final kocTazeleProvider = Provider<Future<String?> Function()>((ref) => () async {
      final depo = ref.read(kocSicakDeposuProvider);
      final s = await depo.oku();
      if (s == null) return null;
      final simdi = ref.read(clockProvider)();
      Future<String> birak(String neden) async {
        await depo.sil();
        return 'hazır tutma bırakıldı: $neden';
      }

      final ayar = await ref.read(kocAyarDeposuProvider).oku();
      final durum = await depo.durum();
      if (!ayar.hazirTutulur || !s.birSaat || !durum.calisir(simdi, s.surum)) return birak('kapalı');
      if (simdi.difference(s.zaman) < sicakAralik - const Duration(minutes: 1)) return null;
      if (simdi.difference(s.sohbet) > sicakSonSohbet) return birak('uzun süredir sohbet yok');
      if (!s.sicak(simdi)) {
        // Telefon vaktinde çalıştırmadı: şimdi göndermek her şeyi baştan yazdırırdı.
        await depo.durumYaz(durum.kacti(simdi));
        return birak('geç kaldı');
      }
      if (s.surum != kocumAppVersion || s.model != ayar.model.anahtar || s.effort != ayar.effort || s.web != ayar.web) return birak('ayar değişti');
      if (sinirDoldu(await ref.read(kocKullanimDeposuProvider).bugun(), ayar.gunlukSent)) return birak('günlük sınır doldu');
      // Gizlenen, silinen ya da paylaşımı kapatılan bir şey bir daha gitmez.
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      if (s.gizli.length != gizli.length || !s.gizli.containsAll(gizli.ids) || !(await ref.read(saglikDeposuProvider).ayarOku()).acik.containsAll(s.paylasim)) return birak('gizlenenler değişti');
      if (await ref.read(kocSohbetDeposuProvider).bul(s.mesajId) == null) return birak('sohbet değişti');
      try {
        final t = await _claude(ref, ayar.model, effort: s.effort)
            .tazele(KocIstek(kurallar: s.kurallar, proje: s.proje, yavas: s.yavas, birSaat: true, degisken: '', mesajlar: s.turlar, araclar: kocAraclarListesi()))
            .timeout(const Duration(seconds: 45));
        if (t == null) return birak('anahtar yok');
        await ref.read(kocKullanimDeposuProvider).ekle(t, model: ayar.model.modelKimligi, birSaat: true, isi: KocIsi.hazir);
        if (t.cacheRead == 0) {
          await depo.durumYaz(durum.reddedildi(s.surum));
          return birak('önbellek tutmadı');
        }
        await depo.durumYaz(durum.tuttu());
        // Bu sırada yeni mesaj yazıldıysa onun kaydı durur.
        if ((await depo.oku())?.mesajId == s.mesajId) await depo.yaz(s.tazelendi(simdi));
        return 'hazır tutuldu';
      } on ClaudeApiException catch (e) {
        if (e.status == 400) {
          await depo.durumYaz(durum.reddedildi(s.surum));
          return birak('Claude kabul etmedi');
        }
        return 'hazır tutulamadı';
      } on TimeoutException {
        return 'hazır tutulamadı';
      }
    });

/// Sıradaki tazelemenin anı (yoksa null).
final kocTazelemeAniProvider = Provider<Future<DateTime?> Function()>((ref) => () async {
      final depo = ref.read(kocSicakDeposuProvider);
      final simdi = ref.read(clockProvider)();
      final t = sonrakiTazeleme(await depo.oku(), simdi);
      if (t == null || !(await ref.read(kocAyarDeposuProvider).oku()).hazirTutulur || !(await depo.durum()).calisir(simdi, kocumAppVersion)) return null;
      return t;
    });

ClaudeCoachModel _claude(Ref ref, KocModelSecimi m, {String effort = 'medium'}) => ClaudeCoachModel(
      client: ref.watch(claudeClientProvider),
      anahtar: ref.watch(claudeAnahtarOkuyucuProvider),
      model: m,
      effort: effort,
    );

/// Ana sohbet modeli (ayardaki Claude kademesi).
final coachModelProvider = Provider<CoachModel>((ref) {
  final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
  return _claude(ref, a.model, effort: a.effort);
});

/// İkinci görüş modeli: farklı Claude kademesi.
final ikinciGorusModelProvider = Provider<CoachModel>((ref) {
  final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
  return _claude(ref, ikinciGorusKademesi(a.model));
});

/// Bir cevabın süreleri: mesaj gönderilince başlar.
typedef KocSure = ({Duration hazirlik, Duration? ilkYazi, Duration toplam, int istek});

class KocSohbetDurumu {
  const KocSohbetDurumu({this.gonderiyor = false, this.akan = '', this.hata, this.oneriler = const [], this.hazirOturum, this.hazirKanal, this.adim, this.yenidenDenenir = false, this.sure, this.kanal, this.gizlenen = const {}, this.durduruluyor = false});
  final bool gonderiyor;

  /// Süren (ya da hata veren) turun sohbeti: akan yazı ve hata yalnız orada görünür.
  final String? kanal;

  /// Cevap yeniden yazılırken ekranda gösterilmeyen eski mesajlar (yenisi gelince silinir).
  final Set<String> gizlenen;
  final bool durduruluyor;

  /// Son cevabın ölçülen süreleri (Ayarlar > Koç gösterir).
  final KocSure? sure;

  /// Koç çalışırken kısa durum satırı ("Fotoğrafa bakıyor…"); metin akarken null.
  final String? adim;

  /// Son tur yarıda kaldı ve "Yeniden dene" kaldığı yerden sürdürebilir.
  final bool yenidenDenenir;

  /// Akıtılan yanıtın şimdiye kadarki metni (bitince boşalır, mesaj depoya yazılır).
  final String akan;
  final String? hata;

  /// Koçun önerdiği "Hakkımda" satırları: öğrenci onaylayana kadar YAZILMAZ.
  final List<HakkimdaOneri> oneriler;

  /// Koçun hazırladığı, BAŞLA bekleyen oturum (ve hangi kanalda hazırlandığı).
  final HazirOturum? hazirOturum;
  final String? hazirKanal;

  KocSohbetDurumu copyWith({
    bool? gonderiyor,
    String? akan,
    String? Function()? hata,
    List<HakkimdaOneri>? oneriler,
    HazirOturum? Function()? hazirOturum,
    String? Function()? hazirKanal,
    String? Function()? adim,
    bool? yenidenDenenir,
    KocSure? sure,
    String? kanal,
    Set<String>? gizlenen,
    bool? durduruluyor,
  }) =>
      KocSohbetDurumu(
        adim: adim != null ? adim() : this.adim,
        sure: sure ?? this.sure,
        kanal: kanal ?? this.kanal,
        gizlenen: gizlenen ?? this.gizlenen,
        durduruluyor: durduruluyor ?? this.durduruluyor,
        yenidenDenenir: yenidenDenenir ?? this.yenidenDenenir,
        gonderiyor: gonderiyor ?? this.gonderiyor,
        akan: akan ?? this.akan,
        hata: hata != null ? hata() : this.hata,
        oneriler: oneriler ?? this.oneriler,
        hazirOturum: hazirOturum != null ? hazirOturum() : this.hazirOturum,
        hazirKanal: hazirKanal != null ? hazirKanal() : this.hazirKanal,
      );
}

String _hataMetni(Object e) => switch (e) {
      KocYarimKaldi(neden: ClaudeApiException x) => '${x.message} Yapılanlar kaydedildi; Yeniden dene kaldığı yerden sürdürür.',
      ClaudeApiException x => x.message,
      _ => 'Beklenmeyen bir hata oldu.',
    };

class KocSohbetDenetleyici extends Notifier<KocSohbetDurumu> {
  @override
  KocSohbetDurumu build() => const KocSohbetDurumu();

  /// Öğrenci uyku ve stresini koçla paylaşıyor mu (varsayılan kapalı).
  Future<bool> _uykuIzni() async => (await ref.read(saglikDeposuProvider).ayarOku()).uyku;

  Future<String> _saglikBaglami(DateTime simdi) async {
    final depo = ref.read(saglikDeposuProvider);
    final ayar = await depo.ayarOku();
    final gunler = kocaGidenSaglik(await depo.son(), ayar);
    if (!ayar.uyku && !ayar.hareket && !gunler.any((g) => g.uykuVar)) return '';
    await ref.read(kocAraclariProvider(false)).gunlugeYaz('saglik',
        turler: [if (ayar.uyku || gunler.any((g) => g.uykuVar)) 'uyku', if (ayar.hareket) 'hareket'], adet: {'gun': {for (final g in gunler) g.gun}.length});
    return saglikOzeti(gunler, simdi: simdi, ayar: ayar);
  }

  /// Uyku saati geçmişse koça "kısa kes, yatmasını söyle" bağlamı (yatma saati ayarlıysa).
  Future<String?> _gecSaatBaglami() async {
    final a = ref.read(kocMesajAyarlariProvider).value ??
        await ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.read(kocMesajVarsayilanAcikProvider));
    return gecSaatBaglami(ref.read(clockProvider)(), a.yatma, a.sessizBit);
  }

  Future<bool> _sinirDolu() async {
    final ayar = ref.read(kocAyarlarProvider).value ?? await ref.read(kocAyarDeposuProvider).oku();
    return sinirDoldu(await ref.read(kocKullanimDeposuProvider).bugun(), ayar.gunlukSent);
  }

  /// Bilgi deposu iki parça: seyrek bağlama giren sabit bölüm ve bu mesajla ilgili ek.
  Future<({String sabit, String ek, Map<String, String> islenen})> _bilgiBaglami(String mesaj, GizliKume gizli, DateTime simdi, {required bool takvimBos}) async {
    final gozlemler = await ref.read(kocBilgiDeposuProvider).gorunur(gizli);
    final alanlar = bilgiDerle(gozlemler, simdi);
    final islenen = islenenDosyalar(gozlemler);
    // Son 3 günde "Dosya seç" ile gelen, koçun okuyabildiği ama henüz işlemediği dosyalar.
    final genel = await ref.read(kocKanalDeposuProvider).genelIdler();
    final gorunurEkler = {
      for (final m in await ref.read(kocSohbetDeposuProvider).hepsi(kanal: null))
        if (m.ekler.isNotEmpty && !genel.contains(m.kanal) && !gizli.gizliMi('koc_sohbet', m.id)) ...m.ekler,
      for (final p in await ref.read(kocProjeDeposuProvider).hepsi())
        if (!p.arsiv) ...p.dosyalar,
    };
    final islenmemis = [
      for (final d in (await ref.read(kocDosyaDeposuProvider).hepsi()).values)
        if (d.tur.okunur && !d.rafta && gorunurEkler.contains(d.yol) && !islenen.containsKey(d.yol) && simdi.difference(d.zaman).inDays < 3) d,
    ]..sort((a, b) => b.zaman.compareTo(a.zaman));
    if (alanlar.isNotEmpty) await ref.read(kocAraclariProvider(false)).gunlugeYaz('bilgi', turler: const ['bilgi'], adet: {'bilgi': alanlar.length});
    return (
      islenen: islenen,
      sabit: bilgiOzeti(alanlar: alanlar, simdi: simdi, mesaj: '', dosyalar: islenen, takvimBos: takvimBos),
      ek: [ilgiliBilgiler(alanlar, mesaj, simdi), islenmemisDosyaMetni({for (final d in islenmemis.take(5)) d.yol: d.ad})].where((s) => s.isNotEmpty).join('\n'),
    );
  }

  /// Son isteğin başı önbellekte duruyorsa kaydı: yeni istek aynı metinle başlar, değişen ayrıca
  /// söylenir. Kayıt vaktinde tazelenememişse sayılır ([SicakDurum]).
  Future<KocSicak?> _sicakOku(DateTime simdi, KocAyarlari ayar) async {
    final depo = ref.read(kocSicakDeposuProvider);
    final s = await depo.oku();
    if (s == null) return null;
    if (s.sicak(simdi) && s.surum == kocumAppVersion && s.model == ayar.model.anahtar && s.effort == ayar.effort && s.web == ayar.web) return s;
    if (s.birSaat && ayar.hazirTutulur && simdi.difference(s.zaman) >= sicakOmur && simdi.difference(s.sohbet) < sicakSonSohbet && ref.read(kocBildirimAktifProvider)) {
      await depo.durumYaz((await depo.durum()).kacti(simdi));
    }
    await depo.sil();
    return null;
  }

  Future<void> _sicakYaz(_BekleyenTur b) async {
    final ayar = ref.read(kocAyarlarProvider).value ?? await ref.read(kocAyarDeposuProvider).oku();
    await ref.read(kocSicakDeposuProvider).yaz(KocSicak(
          surum: kocumAppVersion,
          model: ayar.model.anahtar,
          effort: ayar.effort,
          anahtar: b.sicakAnahtar!,
          kanal: b.kanal,
          mesajId: b.mesajId,
          zaman: b.zaman,
          sohbet: b.zaman,
          kurallar: b.istek.kurallar,
          proje: b.istek.proje,
          yavas: b.istek.yavas,
          turlar: ClaudeCoachModel.sicakTurlar(b.istek.mesajlar),
          pencereIlk: b.istek.pencereIlk,
          web: b.web,
          birSaat: b.istek.birSaat,
          gizli: b.gizli,
          paylasim: b.paylasim,
        ));
  }

  /// Alarmların koça giden özeti. Kapalı duran varsayılan uyanma alarmı yazılmaz.
  static String _alarmMetni(List<Alarm> hepsi, AlarmAyarlari ayar, DateTime simdi) {
    final l = [for (final a in hepsi) if (a.id != uyanmaAlarmId || a.durum != AlarmDurumu.kapali) a];
    if (l.isEmpty) return '';
    final ders = [for (final a in l) if (a.anahtar != null) a.durum];
    final kendi = [
      for (final a in l)
        if (a.anahtar == null)
          '[${a.id}] ${a.tur == AlarmTuru.diger ? '' : '${a.tur.anahtar} '}${alarmMetni(a, const [], const [])}${a.durum == AlarmDurumu.acik ? '' : a.durum == AlarmDurumu.bekliyor ? ' (onay bekliyor)' : ' (kapalı)'}',
    ];
    return [
      if (ayar.susuyor(simdi)) 'öğrenci ${gunAnahtariYaz(ayar.susBitis!)} gününe kadar hepsini susturdu',
      if (!ayar.dersAcik) 'Ders alarmı kapalı: çalışma saatlerinde alarm çalmaz, yalnız bildirim gelir'
      else if (ders.isNotEmpty) 'çalışma saatleri: ${ders.where((d) => d == AlarmDurumu.acik).length} açık, ${ders.where((d) => d == AlarmDurumu.bekliyor).length} onay bekliyor',
      ...kendi.take(8),
    ].join('; ');
  }

  /// Telefonun hazırladığı bütün raporlar, güncel kayıtlardan. Claude'a gitmesi [gerekenler]e bağlıdır.
  Future<Map<KocRaporu, String>> _raporlar({required String kanal, required GizliKume gizli, Set<String> yazilan = const {}, String? sabitDosya}) async {
    final simdi = ref.read(clockProvider)();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final cizelgeDeposu = ref.read(kocCizelgeDeposuProvider);
    // Ölçüm çizelgeden önce: az önceki etüt de çizelgeye girsin.
    final ekran = await kocEkranOzeti(ref);
    // Oturumlar ve ekran süresi çizelgeye kendiliğinden girer (tekrar okununca kopya olmaz).
    await cizelgeDeposu.kayitlardanDoldur(bas: simdi.subtract(const Duration(hours: 48)));
    final takvim = await ref.read(takvimDeposuProvider).hepsi();
    final gunluk = ref.read(kocGunlukDeposuProvider);
    final alarmlar = ref.read(alarmDeposuProvider);
    return {
      KocRaporu.olcumler: (await ref.read(kocAraclariProvider(await _uykuIzni())).ozet()).split('\n').skip(1).join('\n'),
      KocRaporu.konular: [
        konuDurumOzeti(await gunluk.konuDurumu(simdi)),
        for (final s in siradakiler(await gunluk.konuOlaylari(simdi), mebDersSiralari)) 'Okulda sırada (tahmin): ${s.ders}: ${s.konu}',
        ...kitapKiyaslari(await verimKayitlari(ref.read(appDatabaseProvider), simdi)),
      ].where((s) => s.isNotEmpty).join('\n'),
      KocRaporu.yapilacaklar: yapilacakOzeti(await ref.read(yapilacakDeposuProvider).hepsi(), simdi),
      KocRaporu.calisma: calismaSaatiOzeti(calismaSaatleri(takvim, await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunMetni(gun)), gun, gunSayisi: 2), simdi),
      KocRaporu.uzun: uzunGorevOzeti(await ref.read(uzunGorevDeposuProvider).hepsi(), simdi),
      KocRaporu.takvim: takvimOzeti(takvim),
      KocRaporu.cizelge: cizelgeMetni(
        [
          ...await cizelgeDeposu.gun(DateTime(gun.year, gun.month, gun.day - 1), kocIcin: true),
          // Gece yarısını geçen blok iki günde de görünür; burada bir kez yazılır.
          for (final s in await cizelgeDeposu.gun(gun, kocIcin: true)) if (s.bas == null || !s.bas!.isBefore(gun)) s,
        ],
        bas: simdi.subtract(const Duration(hours: 24)),
        son: simdi,
        planAyrintisi: false,
      ),
      KocRaporu.gunluk: gunlukOzeti(await gunluk.son(bas: gunMetni(gun.subtract(const Duration(days: 3))), kocIcin: true)),
      // Etütteki telefon süresi de burada.
      KocRaporu.ekran: ekran,
      KocRaporu.uyku: await _saglikBaglami(simdi),
      KocRaporu.alarmlar: _alarmMetni(await alarmlar.hepsi(), await alarmlar.ayarOku(), simdi),
      KocRaporu.takipler: takipOzeti(await cizelgeDeposu.acikTakipler(), simdi),
      KocRaporu.gorevler: gorevOzeti(await ref.read(kocSoruServisiProvider).gorevHalleriOku()),
      KocRaporu.anlasmalar: anlasmaOzeti(await ref.read(anlasmaDeposuProvider).hepsi(), simdi),
      KocRaporu.kitaplar: kitapListesi([
        for (final k in await ref.read(libraryRepositoryProvider).watchLibrary().first) KocKitapSatiri(id: k.id, ad: k.title, ders: '${k.examType} ${k.subject}', sayfa: k.pageCount),
      ]),
      KocRaporu.tablolar: '- ${tabloDizini(await ref.read(kocTabloDeposuProvider).dizin())}',
      KocRaporu.dosyalar: rafDizini((await ref.read(kocDosyaDeposuProvider).hepsi()).values, islenenDosyalar(await ref.read(kocBilgiDeposuProvider).gorunur(gizli))),
      KocRaporu.sohbetler: await _sohbetBaglami(kanal, simdi, gizli, yazilan),
    };
  }

  /// Koç `oku rapor` ile istedi: güncel hâli verilir.
  Future<KocAracCevabi> _raporOku(Object? ad, String kanal) async {
    final r = KocRaporu.coz(ad);
    if (r == null) return KocAracCevabi('Böyle bir rapor yok. Olanlar: ${[for (final x in KocRaporu.values) x.anahtar].join(', ')}', hata: true);
    final m = (await _raporlar(kanal: kanal, gizli: await ref.read(kocGizliDeposuProvider).hepsi()))[r] ?? '';
    return KocAracCevabi(kimlikleriKisalt('## ${r.baslik}\n${m.isEmpty ? '(boş)' : m}'));
  }

  /// Koçun bağlamı: seyrek değişen parça ve bu mesaja göre seçilen parça.
  Future<({String yavas, String degisken})> _baglam(String mesaj, {required KocSecimi secilen, required String sohbetZamani, required String kanal, required GizliKume gizli, bool bilgili = true}) async {
    final simdi = ref.read(clockProvider)();
    final takvim = await ref.read(takvimDeposuProvider).hepsi();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    final gecilen = await ref.read(kocSoruServisiProvider).gecilenler();
    final raporlar = await _raporlar(kanal: kanal, gizli: gizli, yazilan: {for (final q in gecilen) q.metin});
    final bilgi = await _bilgiBaglami(mesaj, gizli, simdi, takvimBos: takvim.isEmpty);
    final hatalar = _kayitHatalari[kanal] ?? const [];
    final isler = [
      for (final y in await ref.read(yapilacakDeposuProvider).hepsi())
        if (y.acik && y.basladi(simdi))
          if (y.kalanGun(simdi) case final k when y.herGun || (k != null && k <= 1)) y,
    ];
    String satirlar(KocRaporu r, String isaret, int enCok) => (raporlar[r] ?? '').split('\n').where((s) => s.contains(isaret)).take(enCok).join('\n');
    final notlar = [
      for (final n in await ref.read(kocGunlukDeposuProvider).son(bas: gunMetni(gun.subtract(const Duration(days: 5))), kocIcin: true))
        if (n.kaynak == GunlukKaynagi.cikarim) n,
    ];
    return (
      yavas: kocYavasBaglam(hedef: await ref.read(kocHedefDeposuProvider).oku(), bilgi: bilgili ? bilgi.sabit : null),
      degisken: [
        if (hatalar.isNotEmpty) '## Kaydedilemeyenler (son yanıtındaki <kayit>; düzeltip yeniden yaz)\n${hatalar.join('\n')}',
        kocSuAn(
          simdi: simdi,
          takvim: takvim,
          raporlar: raporlar,
          secilen: secilen,
          sohbetZamani: sohbetZamani,
          ekrandaki: await _ekrandakiSoru(gizli),
          yakinIsler: isler.isEmpty ? null : yapilacakOzeti(isler, simdi, sinir: 5),
          yakinCalismalar: calismaSaatiOzeti(
              yakinCalismalar(calismaSaatleri(takvim, await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunMetni(gun)), gun, gunSayisi: 2), simdi), simdi),
          simdiSor: [satirlar(KocRaporu.takipler, 'ŞİMDİ SOR', 3), satirlar(KocRaporu.gorevler, 'BUGÜN YAP', 3)].where((s) => s.isNotEmpty).join('\n'),
          sorular: [for (final q in gecilen) '- ${tarihSaatMetni(q.zaman ?? simdi)}: ${q.metin}'].join('\n'),
          notlar: gunlukOzeti(notlar, enCok: 5),
          bilgi: bilgi.ek,
        ),
      ].where((s) => s.isNotEmpty).join('\n\n'),
    );
  }

  /// Cevap bekleyen koç sorusu varsa mesaj Claude'a gitmez, soru yinelenir.
  Future<bool> _kilitli(String k, KocMesaj mesaj) async {
    if (!(await ref.read(kocAyarDeposuProvider).oku()).kilit) return false;
    final servis = ref.read(kocSoruServisiProvider);
    final soru = await servis.kilitleyen();
    if (soru == null) return false;
    final simdi = ref.read(clockProvider)();
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final oncekiler = [for (final m in await sohbet.hepsi(kanal: null)) if (m.rol == 'ogrenci' && m.id != mesaj.id && simdi.difference(m.zaman) < agirSurer) m.metin];
    if (kilidiGecer(soru, mesaj.metin, ekler: mesaj.ekler, oncekiler: oncekiler)) {
      // Yanlış sorusuna fotoğrafla cevap verildi.
      if (soru.olay == SoruOlayi.yanlis && mesaj.ekler.isNotEmpty) await servis.cevapla(soru.id);
      return false;
    }
    await sohbet.ekle(rol: 'koc', metin: kilitMetni(soru), kaynak: 'yerel', kanal: k);
    return true;
  }

  /// Önceki turun kural rehberleri: "olur" gibi kısa bir cevapta da geçerlidir.
  final _sonRehber = <String, ({Set<KocRehberi> rehber, DateTime zaman})>{};

  /// Mesajı telefon kendisi cevaplayabiliyorsa cevaplar (Claude'a istek gitmez, sınır doluyken de çalışır).
  /// false: mesaj koça gider.
  Future<bool> _telefonCevapla(String k, KocMesaj mesaj, String sonKoc) async {
    final simdi = ref.read(clockProvider)();
    final istek = mesaj.ekler.isEmpty ? yerelIstek(mesaj.metin, simdi, sonKoc: sonKoc) : null;
    if (istek == null || !(await ref.read(kocAyarDeposuProvider).oku()).yerel) return false;
    String? cevap;
    switch (istek) {
      case YerelSoz():
        cevap = istek.cevap;
      case YerelPlan():
        final gunluk = ref.read(kocGunlukDeposuProvider);
        cevap = gunlukPlanMetni(await gunluk.konuDurumu(simdi), simdi, sirada: siradakiler(await gunluk.konuOlaylari(simdi), mebDersSiralari));
      case YerelDersler():
        cevap = derslerCevabi(await ref.read(takvimDeposuProvider).hepsi(), istek.gun, simdi);
      case YerelCikis():
        // Ana kanalda sorulur: cevabı formla ya da buraya yazarak verir.
        if (k == anaKanal) cevap = (await ref.read(kocSoruServisiProvider).ciktim(istek.olay))?.metin;
      case YerelOdevler():
        cevap = odevlerCevabi(await ref.read(yapilacakDeposuProvider).hepsi(), simdi);
      case YerelCalisma():
        cevap = calismaCevabi(await oturumAraliklari(ref.read(appDatabaseProvider), simdi), simdi);
      case YerelEkran():
        await kocEkranOzeti(ref);
        final gun = DateTime(simdi.year, simdi.month, simdi.day);
        final o = (await ref.read(ekranSuresiDeposuProvider).son(baslangic: gun)).where((o) => o.baglam == 'gun' && !o.bas.isBefore(gun)).firstOrNull;
        if (o != null) {
          cevap = 'Bugün telefonda ${ekranSureMetni(o.toplamDk)} geçirdin'
              '${o.uygulamalar.isEmpty ? '' : ': ${o.uygulamalar.take(3).map((u) => '${u.ad} ${ekranSureMetni(u.dk)}').join(', ')}'}.';
        }
      case YerelUyku():
        final id = ref.read(idGeneratorProvider).next();
        final c = await ref.read(kocAracYurutucuProvider).calistir(
              'uyku_stres_yaz',
              {'gun': gunMetni(simdi), 'uyku': dkSaat(istek.sureDk), 'yatti': dkSaat(istek.yatti), 'kalkti': dkSaat(istek.kalkti)},
              oturum: kocIslemOturumu(id),
              mesajId: mesaj.id,
              kanal: k,
            );
        if (c.hata) return false;
        await _islemYaz(id, k, [?c.ozet]);
        cevap = uykuCevabi(istek, await ref.read(yapilacakDeposuProvider).hepsi(), simdi);
      case YerelAlarm():
        final id = ref.read(idGeneratorProvider).next();
        final z = istek.zaman;
        final c = await ref.read(kocAracYurutucuProvider).calistir(
              'alarm_kur',
              {'tur': 'diger', 'zaman': '${gunMetni(z)}T${saatEtiketi(z)}', 'metin': 'Alarm', 'istendi': true},
              oturum: kocIslemOturumu(id),
              mesajId: mesaj.id,
              kanal: k,
            );
        if (c.hata) return false;
        await _islemYaz(id, k, [?c.ozet]);
        cevap = 'Kurdum: ${gunFarki(simdi, z) == 0 ? 'bugün' : 'yarın'} ${saatEtiketi(z)}.${c.bilsin ? ' Ama alarmlar susturulmuş, çalması için Alarmlar ekranından aç.' : ''}';
    }
    if (cevap == null) return false;
    await ref.read(kocSohbetDeposuProvider).ekle(rol: 'koc', metin: cevap, kaynak: kocTelefonKaynagi, kanal: k);
    return true;
  }

  /// Son yanıtın çalışmayan kayıtları: koç bir sonraki mesajda görür. Uygulama kapanınca unutulur.
  final _kayitHatalari = <String, List<String>>{};

  /// "Koçla keşif" açıkken öğrencinin baktığı soru.
  Future<String> _ekrandakiSoru(GizliKume gizli) async {
    final k = ref.read(kocKesifProvider);
    final sec = k?.sec;
    if (k == null || sec == null || gizli.gizliMi('question_cards', sec)) return '';
    final c = await ref.read(questionCardRepositoryProvider).findById(sec);
    if (c == null) return '';
    final o = (await KocSoruDefteri(ref.read(appDatabaseProvider)).hepsi())[sec] ?? const SoruOzeti();
    final gorunen = [for (final x in k.idler) if (!gizli.gizliMi('question_cards', x)) x];
    return '${soruSatiri(id: c.id, tarih: c.createdAt, durum: c.status.label.toLowerCase(), ders: c.subject, konu: c.topicText, ozet: o, neden: c.reasonText, foto: c.questionImage != null)}\n'
        'Listede ${gorunen.length} soru: ${gorunen.take(20).map(kisaKimlik).join(', ')}';
  }

  /// Öbür sohbetlerin listesi ve son bir günün bildirimleri.
  Future<String> _sohbetBaglami(String kanal, DateTime simdi, GizliKume gizli, Set<String> yazilan) async {
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final sonlar = await sohbet.sonlar();
    final projeler = {for (final p in await ref.read(kocProjeDeposuProvider).hepsi()) p.id: p.ad};
    // Adı mesajdan türeyen bir sohbette gizli mesaj varsa adı da koça söylenmez.
    final gizliKanallar = {
      for (final m in await sohbet.hepsi(kanal: null))
        if (gizli.gizliMi('koc_sohbet', m.id)) m.kanal,
    };
    final obur = <OburSohbet>[
      if (kanal != anaKanal && sonlar[anaKanal] != null)
        OburSohbet(kanal: anaKanal, ad: 'Ana kanal', zaman: sonlar[anaKanal]!.zaman, adet: sonlar[anaKanal]!.adet),
      for (final k in await ref.read(kocKanalDeposuProvider).hepsi())
        // Genel sohbetler de listededir; koç yalnız gerekince sohbet_oku ile açar.
        if (k.id != kanal && sonlar[k.id] != null)
          OburSohbet(
            kanal: k.id,
            ad: '${k.genel ? 'Genel: ' : ''}${gizliKanallar.contains(k.id) ? '(adı gizli)' : k.baslik}',
            zaman: sonlar[k.id]!.zaman,
            adet: sonlar[k.id]!.adet,
            proje: projeler[k.projeId],
          ),
    ];
    final bildirimler = [
      for (final b in await ref.read(kocBildirimDeposuProvider).sonGunler(gun: 1))
        if (b.durum == 'gonderildi' && !b.kayit.kontrolMu && !yazilan.contains(b.metin) && !saglikTurevSablonlari.contains(b.sablon) && !b.zaman.isAfter(simdi) && !gizli.gizliMi('koc_sohbet', 'b-${b.id}'))
          SonBildirim(zaman: b.zaman, metin: sabitSablonMetni(b.sablon) ?? b.metin, cevaplandi: b.cevaplandi != null),
    ];
    return [oburSohbetMetni(obur, simdi), sonBildirimMetni(bildirimler.length > 3 ? bildirimler.sublist(bildirimler.length - 3) : bildirimler)]
        .where((s) => s.isNotEmpty)
        .join('\n\n');
  }

  /// Son kullanıcı turunun eklerini bloğa çevirir: fotoğraf, PDF, metin ve belgeler
  /// içeriğiyle gider; öbür türler yalnız saklıdır (koç adını ve türünü metinde görür). Yalnız bu tur: eskiler
  /// metinde yol olarak kalır, koç gerekirse `dosya_ac` ile açar.
  /// [eksikYaz] false: eksik notu metinde zaten vardır (saklanan tur sürdürülürken).
  Future<List<KocTur>> _sonTuraEkleri(List<KocTur> turlar, Map<String, KocDosya> dosyalar, {bool eksikYaz = true}) async {
    if (turlar.isEmpty || turlar.last.ekler.isEmpty) return turlar;
    final medya = _medyaVarsa(ref);
    if (medya == null) return turlar;
    final bloklar = <KocGorsel>[];
    final eksik = <String>[];
    for (final e in turlar.last.ekler) {
      try {
        final b = await kocEkYukle(medya.resolve(e), yol: e, ad: dosyalar[e]?.ad, tur: dosyalar[e]?.tur, eksik: eksik);
        if (b != null) bloklar.add(b);
      } catch (_) {
        eksik.add('${dosyalar[e]?.ad ?? e.split('/').last}: okunamadı');
      }
    }
    // Gitmeyen ek sessizce kaybolmaz: koç bilir ve söyler.
    final son = eksik.isEmpty || !eksikYaz
        ? turlar.last
        : KocTur(turlar.last.rol, '${turlar.last.metin}\n[İçeriği gelmeyen ekler: ${eksik.join('; ')}]', ekler: turlar.last.ekler);
    return [...turlar.take(turlar.length - 1), son.gorselli(bloklar)];
  }

  /// Hazırlanan oturum kartını kapatır (başlatıldı ya da vazgeçildi).
  void hazirOturumuKapat() => state = state.copyWith(hazirOturum: () => null, hazirKanal: () => null);

  /// Öğrenci bir mesaj yazdı. [ekBaglam] (G4: geç saat) sistemin değişen bloğuna girer.
  /// [kanal] verilmezse açık kanal; [yeniKanal] ise sohbet bu mesajla açılır.
  /// [sesli]: mesaj sesli sohbette söylendi, cevap okunacak.
  /// [duzenlenen]: bu mesaj onun yerine geçer (eski mesaj ve ardındaki cevap silinir).
  Future<void> gonder(String metin, {String? ekBaglam, String? kanal, List<String> ekler = const [], String? duzenlenen, bool sesli = false}) async {
    final t = metin.trim();
    if ((t.isEmpty && ekler.isEmpty) || state.gonderiyor) return;
    final String? aktif = ref.read(kocAktifKanalProvider);
    var k = kanal ?? aktif ?? anaKanal;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    // Çift gönderim: bayrak İLK await'ten önce kurulur. Yeni mesaj, yarıda kalan turu bırakır.
    _turaBasla(k);
    try {
      await _bekleyeniBirak();
      ({String kanal, String gecici})? adlanacak;
      if (yeniKanalMi(k)) {
        final gecici = sohbetBasligi(t, ekVar: ekler.isNotEmpty);
        final id = await ref.read(kocKanalDeposuProvider).ekle(gecici, projeId: yeniKanalProjesi(k));
        adlanacak = (kanal: id, gecici: gecici);
        // Öğrenci bu arada başka sohbete geçtiyse oradan alınmaz.
        final geciliyor = ref.read(kocAktifKanalProvider) == k;
        k = id;
        state = state.copyWith(kanal: id);
        if (geciliyor) ref.read(kocAktifKanalProvider.notifier).sec(id);
      }
      if (duzenlenen != null) await _turuSil(k, duzenlenen);
      final mesaj = await sohbet.ekle(rol: 'ogrenci', metin: t, kanal: k, ekler: ekler);
      if (k != anaKanal) await ref.read(kocKanalDeposuProvider).dokun(k);
      // Koç mesajına cevap: bugünkü cevapsız bildirimler `cevaplandi` olur (yerel, istek yok).
      if (!await _genelMi(k)) await kocCevapIsle(ref.read(kocBildirimDeposuProvider), ref.read(clockProvider)());
      // Koçun soruları ana kanala düşer; başka sohbette yazmak onları cevaplamış saymaz.
      if (k == anaKanal) await ref.read(kocSoruServisiProvider).cevaplandi(kilit: (await ref.read(kocAyarDeposuProvider).oku()).kilit);
      await _cevapla(k, mesaj, ekBaglam: ekBaglam, adlanacak: adlanacak, sesli: sesli);
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      _turuBitir();
    }
  }

  /// Koçun bir turda yaptıkları. Tur nasıl biterse bitsin yazılır: "geri al" çalışır ve tur yeniden
  /// oynatılıp aynı iş iki kez yapılmaz.
  Future<void> _islemYaz(String islemId, String kanal, List<String> islemler) async {
    if (islemler.isEmpty) return;
    await ref.read(kocSohbetDeposuProvider).ekleYaDaGuncelle(
        id: islemId, rol: 'koc', metin: [for (final i in islemler) '• $i'].join('\n'), kaynak: kocIslemKaynagi, kanal: kanal);
  }

  /// Saklanan yarım turu bırakır; o turda yapılmış işler sohbette kalır.
  Future<void> _bekleyeniBirak() async {
    final depo = ref.read(kocBekleyenDeposuProvider);
    if (depo == null) return;
    final k = await depo.oku();
    if (k != null && k.devam.islemler.isNotEmpty && await ref.read(kocSohbetDeposuProvider).bul(k.mesajId) != null) {
      await _islemYaz(k.islemId, k.kanal, k.devam.islemler);
    }
    await depo.sil();
  }

  void _turaBasla(String kanal) {
    _bekleyen = null;
    _iptal = KocIptal();
    _diskeBakildi = true;
    _saat
      ..reset()
      ..start();
    state = state.copyWith(gonderiyor: true, kanal: kanal, akan: '', hata: () => null, yenidenDenenir: false, durduruluyor: false, adim: () => 'Düşünüyor…');
  }

  void _turuBitir() {
    state = state.copyWith(gonderiyor: false, akan: '', adim: () => null, gizlenen: const {}, durduruluyor: false);
    ref.read(kocArkaPlanProvider).bitir();
  }

  /// [kanal] genel sohbet mi: koçun bağlamı, kayıtları ve kuralları orada yoktur.
  Future<bool> _genelMi(String kanal) async => kanal != anaKanal && ((await ref.read(kocKanalDeposuProvider).bul(kanal))?.genel ?? false);

  Future<String> _genelBaglam(DateTime simdi, String mesaj, GizliKume gizli) async {
    final bilgi = ilgiliBilgiler(bilgiDerle(await ref.read(kocBilgiDeposuProvider).gorunur(gizli), simdi), mesaj, simdi, enCok: 0, ek: 8);
    if (bilgi.isNotEmpty) await ref.read(kocAraclariProvider(false)).gunlugeYaz('bilgi', turler: const ['bilgi'], adet: {'bilgi': bilgi.split('\n').length});
    final takvim = await ref.read(takvimDeposuProvider).hepsi();
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    return genelSuAn(
      simdi: simdi,
      takvim: takvim,
      saatler: calismaSaatleri(takvim, await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunMetni(gun)), gun),
      yapilacaklar: await ref.read(yapilacakDeposuProvider).hepsi(),
      bilgi: bilgi,
    );
  }

  /// [mesaj] için isteği kurar ve cevabı alır. [silinecek]: yeni cevap gelince silinen eski cevap.
  /// [guclu]: küçük model denenmez. [sesli]: cevap okunacak.
  Future<void> _cevapla(String k, KocMesaj mesaj, {String? ekBaglam, ({String kanal, String gecici})? adlanacak, Set<String> silinecek = const {}, bool guclu = false, bool sesli = false}) async {
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final sonKoc = (await sohbet.hepsi(kanal: k, son: 12)).where((m) => m.rol == 'koc' && m.kaynak != kocIslemKaynagi && m.kaynak != 'yerel').lastOrNull?.metin ?? '';
    if (silinecek.isEmpty && !guclu && ekBaglam == null && !await _genelMi(k) && await _telefonCevapla(k, mesaj, sonKoc)) return;
    if (await _kilitli(k, mesaj)) return;
    // Sınır dolduysa istek HİÇ gitmez: yerel mesaj.
    if (await _sinirDolu()) {
      await sohbet.ekle(rol: 'koc', metin: bugunlukYeterMetni, kaynak: 'yerel', kanal: k);
      return;
    }
    // Bağlamdan ÖNCE okunur: arada kapatılırsa istek sürdürülmez.
    final paylasim = (await ref.read(saglikDeposuProvider).ayarOku()).acik;
    final uykuIzni = paylasim.contains('uyku');
    final araclar = ref.read(kocAraclariProvider(uykuIzni));
    final dosyalar = await ref.read(kocDosyaDeposuProvider).hepsi();
    final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
    final gecmis = [for (final m in await _gorunurGecmis(k, uykuIzni: uykuIzni)) if (!silinecek.contains(m.id)) m];
    final kanal = k == anaKanal ? null : await ref.read(kocKanalDeposuProvider).bul(k);
    final genel = kanal?.genel ?? false;
    final projeId = genel ? null : kanal?.projeId;
    final proje = projeId == null ? null : await ref.read(kocProjeDeposuProvider).bul(projeId);
    final simdi = ref.read(clockProvider)();
    final onceki = _sonRehber[k];
    final secilen = gerekenler(mesaj.metin,
        sonKoc: sonKoc, ekler: mesaj.ekler, onceki: onceki != null && simdi.difference(onceki.zaman) < rehberSurer ? onceki.rehber : const {});
    // Keşif açıkken her söz ekrandaki sorunun üzerinedir.
    if (ref.read(kocKesifProvider)?.sec != null) secilen.rehber.add(KocRehberi.soru);
    final ayar = await ref.read(kocAyarDeposuProvider).oku();
    // Yeniden yazma ve devredilen mesaj güçlü modele gider.
    final sonSozler = [for (final m in gecmis.reversed.where((m) => m.rol == 'ogrenci' && m.id != mesaj.id).take(5)) if (simdi.difference(m.zaman) < agirSurer) m.metin];
    final kucuk = !guclu &&
        kucukModelMi(ayar.duzen, mesaj.metin,
            ekler: mesaj.ekler, oncekiler: sonSozler, sonKoc: genel ? '' : sonKoc, soruda: onceki != null && simdi.difference(onceki.zaman) < rehberSurer && onceki.rehber.contains(KocRehberi.soru));
    final devredilir = kucuk;
    // Güçlü model her mesajda çalışmıyorsa ona dar istek gider: tam çekirdek küçük modeldedir.
    final dar = !kucuk && !genel && ayar.duzen != KocDuzeni.guclu;
    final bilgisiz = dar && bilgisizMi(secilen);
    if (kucuk) secilen.rapor.addAll(kucukRaporlar);
    if (!genel) _sonRehber[k] = (rehber: secilen.rehber, zaman: simdi);
    final ({String yavas, String degisken}) baglam;
    if (genel) {
      baglam = (yavas: '', degisken: await _genelBaglam(simdi, mesaj.metin, gizli));
    } else {
      baglam = await _baglam(mesaj.metin, secilen: secilen, kanal: k, sohbetZamani: _zamanBaglami(gecmis, gizli, mesaj), gizli: gizli, bilgili: !bilgisiz);
    }
    final ogrenci = [for (final m in await sohbet.hepsi(kanal: null)) if (m.rol == 'ogrenci') m.zaman]..sort();
    final web = ayar.web;
    // Genel sohbetin başı küçüktür; hazır tutulmaz ve koçun kaydına dokunmaz.
    final sicakAnahtar = genel || kucuk || dar ? null : '$k|${proje?.id}|${(gizli.ids.toList()..sort()).join(',').hashCode}|${(paylasim.toList()..sort()).join(',')}';
    final duran = sicakAnahtar == null ? null : await _sicakOku(simdi, ayar);
    final sicak = duran?.anahtar == sicakAnahtar ? duran : null;
    final hazirTut = !genel && ayar.hazirTutulur && ref.read(kocBildirimAktifProvider) && (await ref.read(kocSicakDeposuProvider).durum()).calisir(simdi, kocumAppVersion);
    final hakkimda = await ref.read(kocHakkimdaDeposuProvider).hepsi();
    final ozetler = await ref.read(kocOzetDeposuProvider).oku(k);
    final yonerge = genel ? null : await ref.read(kocAyarDeposuProvider).yonergeOku();
    final gec = [ekBaglam ?? await _gecSaatBaglami(), if (sesli) sesliBaglam].nonNulls.join('\n\n');
    final sonAnlar = ogrenci.length > 40 ? ogrenci.sublist(ogrenci.length - 40) : ogrenci;
    final omur = hazirTut
        ? KocOnbellek.saat
        : dar
            ? (vedaMi(mesaj.metin) ? KocOnbellek.yok : KocOnbellek.bes)
            : onbellekSec(sonAnlar, mesaj: mesaj.metin);
    KocIstek kur(String? pencereIlk) => kocIstekKur(
      gecmis: gecmis,
      ozet: baglam.degisken,
      yavas: baglam.yavas,
      birSaat: sicak?.birSaat ?? omur == KocOnbellek.saat,
      onbelleksiz: sicak == null && omur == KocOnbellek.yok,
      web: web,
      hakkimda: hakkimda,
      gizli: gizli,
      ekBaglam: gec.isEmpty ? null : gec,
      dosyalar: dosyalar,
      ozetler: ozetler,
      proje: proje == null || proje.arsiv ? null : projeMetni(proje, dosyalar),
      yonerge: yonerge,
      kurallar: genel ? genelIstem : dar ? kocDarKurallari(yonerge, web) : null,
      kucuk: kucuk,
      devredilir: devredilir,
      pencere: bilgisiz ? darPencere : null,
      sohbetAraci: !genel,
      pencereIlk: pencereIlk,
    );
    var ham = kur(sicak?.pencereIlk);
    var yavas = kimlikleriKisalt(ham.yavas);
    final guncel = sicak == null ? null : yavasEk(sicak.yavas, yavas);
    if (guncel != null) {
      yavas = sicak!.yavas;
    } else if (sicak != null) {
      // Konuşma nasıl olsa baştan yazılacak: pencere de olması gereken yere gelir.
      ham = kur(null);
      yavas = kimlikleriKisalt(ham.yavas);
    }
    final temel = KocIstek(
      kurallar: ham.kurallar,
      proje: ham.proje,
      yavas: yavas,
      birSaat: ham.birSaat,
      degisken: kimlikleriKisalt([if (guncel != null && guncel.isNotEmpty) guncel, ham.degisken, if (devredilir) devretKurali(ayar.duzen, genel: genel)].join('\n\n')),
      mesajlar: ham.mesajlar,
      pencereIlk: ham.pencereIlk,
      onbelleksiz: ham.onbelleksiz,
      kucuk: kucuk,
      devredilir: devredilir,
    );
    // Bu turun yaptıkları tek bir defter oturumunda toplanır: "geri al" hepsini birden alır.
    final islemId = ref.read(idGeneratorProvider).next();
    final yurutucu = ref.read(kocAracYurutucuProvider)
        ..hazirOturum = null
        ..gosterilen = null;
    _bekleyen = _BekleyenTur(
      istek: _istek(temel, await _sonTuraEkleri(temel.mesajlar, dosyalar), yurutucu, islemId, mesaj.id, k, web: web, genel: genel),
      web: web,
      genel: genel,
      sesli: sesli,
      sicakAnahtar: sicakAnahtar,
      kanal: k,
      islemId: islemId,
      mesajId: mesaj.id,
      cevapId: ref.read(idGeneratorProvider).next(),
      zaman: ref.read(clockProvider)(),
      gizli: gizli.ids,
      paylasim: paylasim,
      yurutucu: yurutucu,
      araclar: araclar,
      silinecek: silinecek,
      adlanacak: adlanacak,
    );
    _hazirlik = _saat.elapsed;
    if (_iptal.istendi) {
      _bekleyen = null;
      return;
    }
    await _calistir();
  }

  /// Koça gidebilecek geçmiş: sağlıktan türeyen koç bildirimleri (uyku_kisa) ve ekran görüntüsünden
  /// okunan değerlerin satırları ayar kapalıyken Claude'a GİTMEZ.
  Future<List<KocMesaj>> _gorunurGecmis(String kanal, {bool uykuIzni = false}) async {
    final saglik = uykuIzni ? const <String>{} : await ref.read(kocBildirimDeposuProvider).saglikTurevliSohbetKimlikleri(saglikTurevSablonlari);
    return [
      for (final m in await ref.read(kocSohbetDeposuProvider).hepsi(kanal: kanal))
        if (!saglik.contains(m.id))
          if (uykuIzni ? m : _saglikIslemsiz(m) case final KocMesaj x) x,
    ];
  }

  static KocMesaj? _saglikIslemsiz(KocMesaj m) {
    if (m.kaynak != kocIslemKaynagi || !m.metin.contains(saglikIslemOneki)) return m;
    final metin = m.metin.split('\n').where((s) => !s.contains(saglikIslemOneki)).join('\n');
    return metin.isEmpty ? null : KocMesaj(id: m.id, rol: m.rol, metin: metin, zaman: m.zaman, kaynak: m.kaynak, model: m.model, kanal: m.kanal, ekler: m.ekler);
  }

  /// "Şu an" bölümünün sohbet satırları: önceki mesaj ne zamandı, bugün kaç mesaj yazıldı.
  String _zamanBaglami(List<KocMesaj> gecmis, GizliKume gizli, KocMesaj mesaj) {
    final simdi = ref.read(clockProvider)();
    final benden = [for (final m in uygunMesajlar(gecmis, gizli)) if (m.rol == 'ogrenci') m];
    final yer = benden.indexWhere((m) => m.id == mesaj.id);
    return sohbetZamani(
      simdi: simdi,
      oncekiMesaj: yer > 0 ? benden[yer - 1].zaman : null,
      ilkMesaj: benden.firstOrNull?.zaman,
      bugunkuMesaj: benden.where((m) => gunFarki(cihazSaati(m.zaman), cihazSaati(simdi)) == 0).length,
    );
  }

  /// Öğrenci cevabı durdurdu: o ana kadar yazılan kalır, sonrası gelmez.
  void durdur() {
    if (!state.gonderiyor || _iptal.istendi) return;
    state = state.copyWith(durduruluyor: true);
    _iptal.iste();
  }

  /// [mesajId] öğrenci mesajı ve ardındaki cevap (yeniden yazma ve düzenleme için). Bu turda koç
  /// uygulamada bir şey değiştirdiyse ya da mesaj son mesaj değilse null: tur yeniden oynatılamaz.
  static ({KocMesaj mesaj, Set<String> cevaplar, Set<String> ardi})? _sonTur(List<KocMesaj> hepsi, [String? mesajId]) {
    final yer = hepsi.lastIndexWhere((m) => m.rol == 'ogrenci');
    if (yer < 0 || (mesajId != null && hepsi[yer].id != mesajId)) return null;
    // Günün raporu araya düşmüş olabilir: tura ait değildir, silinmez.
    final sonra = [for (final m in hepsi.sublist(yer + 1)) if (m.kaynak != kocRaporKaynagi) m];
    if (sonra.any((m) => m.kaynak == kocIslemKaynagi || m.kaynak == 'bildirim')) return null;
    return (mesaj: hepsi[yer], cevaplar: {for (final m in sonra) if (m.rol == 'koc') m.id}, ardi: {for (final m in sonra) m.id});
  }

  /// Ekran için: son mesaj düzenlenebilir ve son cevap yeniden yazılabilir mi.
  static bool sonTurYenidenOlur(List<KocMesaj> mesajlar) => _sonTur(mesajlar) != null;

  Future<void> _turuSil(String kanal, String mesajId) async {
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final t = _sonTur(await sohbet.hepsi(kanal: kanal), mesajId);
    if (t != null) await sohbet.hepsiniSil({mesajId, ...t.ardi});
  }

  /// Son cevabı yeniden yazdırır. Eski cevap yenisi gelene kadar silinmez.
  Future<void> yenidenYaz() async {
    if (state.gonderiyor) return;
    final k = ref.read(kocAktifKanalProvider);
    _turaBasla(k);
    try {
      await _bekleyeniBirak();
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      final t = _sonTur(await ref.read(kocSohbetDeposuProvider).hepsi(kanal: k));
      if (t == null || gizli.gizliMi('koc_sohbet', t.mesaj.id)) return;
      state = state.copyWith(gizlenen: t.cevaplar);
      await _cevapla(k, t.mesaj, silinecek: t.cevaplar, guclu: true);
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      _turuBitir();
    }
  }

  /// Yarıda kalan son turu kaldığı döngüden sürdürür (yeni mesaj YAZMAZ, çalışmış araçlar
  /// yeniden çalışmaz).
  Future<void> yenidenDene() async {
    final b = _bekleyen;
    if (b == null || !b.yarim || state.gonderiyor) return;
    _saat
      ..reset()
      ..start();
    _hazirlik = Duration.zero;
    _iptal = KocIptal();
    state = state.copyWith(gonderiyor: true, kanal: b.kanal, akan: b.devam.yazilan, hata: () => null, yenidenDenenir: false, durduruluyor: false, gizlenen: b.silinecek);
    try {
      if (!await _sohbetAyni(kanal: b.kanal, mesajId: b.mesajId, cevapId: b.cevapId, gizli: b.gizli, paylasim: b.paylasim)) {
        _bekleyen = null;
        await ref.read(kocBekleyenDeposuProvider)?.sil();
        state = state.copyWith(hata: () => 'Bu arada sohbet, gizli kayıtlar ya da paylaşım ayarı değişti. Mesajını yeniden yaz.');
        return;
      }
      await _calistir();
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      _turuBitir();
    }
  }

  _BekleyenTur? _bekleyen;
  KocIptal _iptal = KocIptal();
  bool _diskeBakildi = false;
  final _saat = Stopwatch();
  Duration _hazirlik = Duration.zero;

  /// Öne her dönüşte en çok bu kadar kez kendiliğinden sürdürülür (sürekli hata token yakmasın).
  static const _enCokOtomatik = 3;

  /// Bu süreden eski yarım tur kendiliğinden gitmez; "Yeniden dene" ile sürer.
  static const _otomatikOmru = Duration(minutes: 30);
  static const _saklamaOmru = Duration(hours: 24);

  KocIstek _istek(KocIstek temel, List<KocTur> mesajlar, KocAracYurutucu yurutucu, String islemId, String mesajId, String kanal, {required bool web, required bool genel}) => KocIstek(
        kurallar: temel.kurallar,
        degisken: temel.degisken,
        yavas: temel.yavas,
        birSaat: temel.birSaat,
        pencereIlk: temel.pencereIlk,
        onbelleksiz: temel.onbelleksiz,
        kucuk: temel.kucuk,
        devredilir: temel.devredilir,
        mesajlar: mesajlar,
        proje: temel.proje,
        araclar: genel ? [...genelAraclar(web: web), if (temel.devredilir) kocDevretAraci] : kocAraclarListesi(),
        aracCalistir: (disAd, disGirdi) async {
          final (:ad, :girdi) = okumaCoz(disAd, disGirdi);
          if (disAd == kocOkuAraci.name) {
            if (ad == 'rehber' && girdi['ad'] == 'kayit') return KocAracCevabi(kayitSozdizimiSec(kocCekirdekKayitlar));
            if (ad == 'rehber') {
              final r = KocRehberi.coz(girdi['ad']);
              return r == null ? KocAracCevabi('Böyle bir rehber yok. Olanlar: ${[for (final x in KocRehberi.values) x.anahtar].join(', ')}', hata: true) : KocAracCevabi(r.metin);
            }
            if (ad == 'rapor') return _raporOku(girdi['ad'], kanal);
            final tanim = kocOkumaTanimi(ad) ?? kocKayitTanimi(ad);
            if (tanim == null) return KocAracCevabi('"$ad" okunamaz. Kurallardaki "Reading" listesinden seç.', hata: true);
            if (aracGirdiHatasi(tanim.inputSchema, girdi) case final sorun?) {
              final bicim = okumaSozdizimiSec({ad});
              return KocAracCevabi('Geçersiz girdi: $sorun. Düzeltip tekrar dene.${bicim.isEmpty ? '' : '\nBiçimi: ${bicim.replaceFirst('- ', '')}'}', hata: true);
            }
          }
          if (ad == kocWebAraci.name) return _webAra(girdi);
          if (genel && ad != 'dosya_ac') return const KocAracCevabi('Bu sohbette kayıt yok; bunu Ana kanal\'da koç yapar.', hata: true);
          // Web'e bakılan cevapta yazan bir iş araç gibi çağrılırsa da onaysız çalışmaz.
          if ((_bekleyen?.devam.webSorusu ?? 0) > 0 && kocKayitTanimi(ad) != null && !webSerbestKayitlar.contains(ad)) {
            return const KocAracCevabi('Web\'e baktığın cevapta bunu araçla yapma; yanıtının sonundaki <kayit> bölümüne yaz, telefon öğrenciye sorar.', hata: true);
          }
          return yurutucu.calistir(ad, girdi, oturum: kocIslemOturumu(islemId), mesajId: mesajId, kanal: kanal);
        },
      );

  /// Koçun web sorusu: ayrı, küçük bir istek. Hak istekten ÖNCE düşer; kopan arama da sayılır.
  Future<KocAracCevabi> _webAra(Map<String, Object?> girdi) async {
    final d = _bekleyen?.devam;
    final soru = '${girdi['soru'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (d == null || soru.isEmpty) return const KocAracCevabi('soru boş.', hata: true);
    if (soru.length > webSoruEnUzun) return const KocAracCevabi('Soru çok uzun; tek kısa soru yaz.', hata: true);
    final ayar = await ref.read(kocAyarDeposuProvider).oku();
    if (!ayar.web) return const KocAracCevabi('Öğrenci web aramasını kapattı.', hata: true);
    if (d.webSorusu >= webTurSiniri) return const KocAracCevabi('Bu cevap için arama hakkın bitti; bulduğunla yaz.', hata: true);
    if (webSorusuOzel(soru, await _webOzel())) {
      return const KocAracCevabi('Soruda öğrenciyi ya da çevresindekini tanıtan bir bilgi var (ad, okul, öğretmen, iletişim). Onsuz sor.', hata: true);
    }
    final depo = ref.read(kocWebDeposuProvider);
    final hak = await depo.ayir(webSoruSiniri, sinir: ayar.webSinir);
    if (hak == 0) return KocAracCevabi('Bugünkü web araması hakkı bitti (${ayar.webSinir} arama); yarın yenilenir. Bunu kısaca söyle, tahmin yürütme.', hata: true);
    d.webSorusu++;
    try {
      final c = await ref.read(kocTekIstekProvider).webAra(soru: soru, simdi: ref.read(clockProvider)(), enCok: hak, iptal: _iptal.olunca);
      await depo.kesinlestir(ayrilan: hak, kullanilan: c?.arama ?? 0);
      if (c != null) await ref.read(kocKullanimDeposuProvider).ekle(c.token, model: claudeHaikuModel, arama: c.arama, isi: KocIsi.web);
      await ref.read(kocAraclariProvider(false)).gunlugeYaz('web', turler: const ['web'], adet: {'arama': c?.arama ?? 0});
      if (c == null || c.metin.isEmpty) return KocAracCevabi('Web\'den cevap çıkmadı${c?.hata == null ? '' : ' (${c!.hata})'}. Bulamadığını söyle.', hata: true);
      for (final k in c.kaynaklar.take(webKaynakSiniri)) {
        if (!d.kaynaklar.contains(k)) d.kaynaklar.add(k);
      }
      return KocAracCevabi(webAracSonucu(c, kayitli: !(_bekleyen?.genel ?? false)));
    } on ClaudeIptalEdildi {
      return const KocAracCevabi('Durduruldu.', hata: true);
    } on ClaudeApiException catch (e) {
      // Claude'a hiç ulaşmayan ya da baştan reddedilen istek arama yapmamıştır.
      if (e.status != null || e.kod == 'baglanti') await depo.kesinlestir(ayrilan: hak, kullanilan: 0);
      return KocAracCevabi(
          e.kod == 'web-arama'
              ? 'Web araması bu Claude hesabında kapalı; Claude Console\'daki Capabilities sayfasından açılır. Öğrenciye bunu söyle.'
              : 'Web\'e şu an ulaşılamadı. Bakamadığını söyle, tahmin yürütme.',
          hata: true);
    }
  }

  /// Aramaya girmemesi gerekenler: kayıtlardaki adlar ve okul.
  Future<Set<String>> _webOzel() async {
    final bilgiler = await ref.read(kocBilgiDeposuProvider).hepsi();
    return webOzelSozler([
      for (final h in await ref.read(kocHakkimdaDeposuProvider).hepsi()) h.metin,
      for (final b in bilgiler)
        if (b.tur == BilgiTuru.okul || b.tur == BilgiTuru.ogretmen) '${b.konu} ${b.alan}: ${b.deger}',
    ], [
      for (final b in bilgiler)
        if (b.tur == BilgiTuru.ogretmen && RegExp(r'\b(ad|adı|isim|ismi)\b').hasMatch(b.alan.toLowerCase())) b.deger,
    ]);
  }

  /// Web'e bakılan cevaptan bekleyen kayıtlar: Evet hepsini yazar, Hayır siler. Claude'a istek gitmez.
  Future<void> webOnayCevapla(WebOnayi o, bool evet) async {
    final alinan = await ref.read(kocWebDeposuProvider).onayAl(o.id);
    if (alinan == null || !evet) return;
    final id = ref.read(idGeneratorProvider).next();
    final yurutucu = ref.read(kocAracYurutucuProvider);
    final islemler = <String>[], hatalar = <String>[];
    for (final k in alinan.kayitlar) {
      KocAracCevabi c;
      try {
        // Onay verildi: alarm ikinci kez sorulmaz.
        c = await yurutucu.calistir(k.ad, k.ad == 'alarm_kur' ? {...k.girdi, 'istendi': true} : k.girdi, oturum: kocIslemOturumu(id), mesajId: alinan.mesajId, kanal: alinan.kanal);
      } catch (_) {
        c = const KocAracCevabi('beklenmeyen hata', hata: true);
      }
      if (c.hata) hatalar.add('- ${k.ad}: ${c.metin}');
      islemler.add(c.hata ? 'Yazılamadı: ${kayitEtiketi(k)}' : c.ozet ?? kayitEtiketi(k));
    }
    if (hatalar.isNotEmpty) _kayitHatalari[alinan.kanal] = hatalar;
    await _islemYaz(id, alinan.kanal, islemler);
  }

  /// Uygulama arkaya gidiyor: cevap bekleniyorsa süreç kısa süre ayakta tutulur.
  void arkayaGidiyor() {
    if (state.gonderiyor) ref.read(kocArkaPlanProvider).basla();
  }

  /// Uygulama açıldı ya da öne geldi: yarıda kalan cevap KENDİLİĞİNDEN sürer. Öğrencinin mesajı
  /// yeniden yazılmaz, çalışmış araçlar yeniden çalışmaz.
  Future<void> oneGeldi() async {
    ref.read(kocArkaPlanProvider).bitir();
    if (state.gonderiyor) return; // sürüyor ya da kendi yeniden deniyor
    final b = _bekleyen;
    if (b != null) {
      if (!b.yarim || b.otomatik >= _enCokOtomatik) return;
      if (ref.read(clockProvider)().difference(b.zaman) >= _otomatikOmru) return;
      b.otomatik++;
      return yenidenDene();
    }
    await _disktenSurdur();
  }

  /// Saklanan istek yeniden gönderilebilir mi: mesaj silinmemiş, cevabı yazılmamış, ardından yeni
  /// mesaj gelmemiş, o günden beri HİÇBİR kayıt gizlenmemiş ve sağlık paylaşımı kapatılmamış olmalı
  /// (istek onları içerebilir).
  Future<bool> _sohbetAyni({required String kanal, required String mesajId, required String cevapId, required Set<String> gizli, required Set<String> paylasim}) async {
    if (!(await ref.read(saglikDeposuProvider).ayarOku()).acik.containsAll(paylasim)) return false;
    final simdiki = await ref.read(kocGizliDeposuProvider).hepsi();
    if (gizli.length != simdiki.length || !gizli.containsAll(simdiki.ids)) return false;
    final mesajlar = await ref.read(kocSohbetDeposuProvider).hepsi(kanal: kanal);
    final yer = mesajlar.indexWhere((m) => m.id == mesajId);
    return yer >= 0 && !mesajlar.skip(yer + 1).any((m) => m.id == cevapId || m.rol == 'ogrenci');
  }

  /// Uygulama cevap gelmeden kapandıysa (kaydırıldı, Android öldürdü) saklanan turu sürdürür.
  Future<void> _disktenSurdur() async {
    final depo = ref.read(kocBekleyenDeposuProvider);
    if (depo == null || _diskeBakildi) return;
    _diskeBakildi = true;
    try {
      final k = await depo.oku();
      if (k == null) return;
      final yas = ref.read(clockProvider)().difference(k.zaman);
      final ayar = await ref.read(kocAyarDeposuProvider).oku();
      final gecerli = k.surum == kocumAppVersion &&
          k.model == ayar.model.anahtar &&
          yas < _saklamaOmru &&
          await _sohbetAyni(kanal: k.kanal, mesajId: k.mesajId, cevapId: k.cevapId, gizli: k.gizli, paylasim: k.paylasim);
      if (!gecerli) {
        if (!state.gonderiyor) await _bekleyeniBirak();
        return;
      }
      final dosyalar = await ref.read(kocDosyaDeposuProvider).hepsi();
      final turlar = await _sonTuraEkleri(k.turlar, dosyalar, eksikYaz: false);
      final sinirDolu = await _sinirDolu();
      final genel = await _genelMi(k.kanal);
      if (state.gonderiyor || _bekleyen != null) return; // bu arada yeni mesaj yazıldı
      final yurutucu = ref.read(kocAracYurutucuProvider)
        ..hazirOturum = null
        ..gosterilen = null;
      _bekleyen = _BekleyenTur(
        istek: _istek(KocIstek(kurallar: k.kurallar, degisken: k.degisken, yavas: k.yavas, birSaat: k.birSaat, proje: k.proje, mesajlar: turlar, kucuk: k.kucuk, devredilir: k.devredilir), turlar, yurutucu, k.islemId, k.mesajId, k.kanal, web: k.web, genel: genel),
        web: k.web,
        genel: genel,
        kanal: k.kanal,
        islemId: k.islemId,
        mesajId: k.mesajId,
        cevapId: k.cevapId,
        zaman: k.zaman,
        gizli: k.gizli,
        paylasim: k.paylasim,
        yurutucu: yurutucu,
        araclar: ref.read(kocAraclariProvider(false)),
        devam: k.devam,
        silinecek: k.silinecek,
      )..yarim = true;
      if (yas < _otomatikOmru && !sinirDolu) {
        await _hazirOturumuYenile(k.devam, yurutucu);
        return await yenidenDene();
      }
      state = state.copyWith(kanal: k.kanal, hata: () => 'Son mesajının cevabı yarım kalmış.', yenidenDenenir: true);
    } catch (_) {
      // Saklanan tur sürdürülemedi: sohbet olduğu gibi kalır.
    }
  }

  /// "Oturumu hazırla" kartı yalnız bellektedir; kapanmadan önce hazırlandıysa yeniden kurulur
  /// (veri yazmaz).
  Future<void> _hazirOturumuYenile(KocDevam d, KocAracYurutucu yurutucu) async {
    for (final m in d.ek) {
      if (m.role != 'assistant' || m.content is! List) continue;
      for (final b in (m.content as List).whereType<Map<String, Object?>>()) {
        if (b['name'] == 'oturum_hazirla' && b['input'] is Map) {
          await yurutucu.calistir('oturum_hazirla', (b['input'] as Map).cast<String, Object?>(), oturum: 'yenile');
        }
      }
    }
  }

  Future<void> _sakla(_BekleyenTur b) async {
    final depo = ref.read(kocBekleyenDeposuProvider);
    if (depo == null) return;
    final model = (ref.read(kocAyarlarProvider).value ?? await ref.read(kocAyarDeposuProvider).oku()).model;
    await depo.yaz(KocBekleyen(
      surum: kocumAppVersion,
      model: model.anahtar,
      zaman: b.zaman,
      kanal: b.kanal,
      mesajId: b.mesajId,
      islemId: b.islemId,
      cevapId: b.cevapId,
      kurallar: b.istek.kurallar,
      degisken: b.istek.degisken,
      turlar: b.istek.mesajlar,
      gizli: b.gizli,
      devam: b.devam,
      proje: b.istek.proje,
      yavas: b.istek.yavas,
      birSaat: b.istek.birSaat,
      silinecek: b.silinecek,
      paylasim: b.paylasim,
      web: b.web,
      kucuk: b.istek.kucuk,
      devredilir: b.istek.devredilir,
    ));
  }

  Future<void> _calistir() async {
    final b = _bekleyen!;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    KocYanit yanit;
    Duration? ilkYazi;
    b.yarim = false;
    b.devam.kaydet = () => _sakla(b);
    await _sakla(b);
    Future<KocYanit> sor() => ref.read(coachModelProvider).yanitla(
            b.istek,
            devam: b.devam,
            iptal: _iptal,
            onText: (p) {
              ilkYazi ??= _saat.elapsed;
              state = state.copyWith(akan: state.akan + p);
            },
            onSifirla: (m) => state = state.copyWith(akan: m),
            onAdim: (a) => state = state.copyWith(adim: () => a),
          );
    try {
      yanit = await sor();
    } on KocYarimKaldi catch (e) {
      b.yarim = true;
      // Bu ana kadar yapılanlar görünür kalsın ("geri al" da çalışsın); bitince satır tamamlanır.
      await _islemYaz(b.islemId, b.kanal, e.devam.islemler);
      state = state.copyWith(yenidenDenenir: true);
      rethrow;
    } on KocDurduruldu catch (e) {
      await _durduruldu(b, e.devam);
      return;
    } catch (_) {
      await _islemYaz(b.islemId, b.kanal, b.devam.islemler);
      await ref.read(kocBekleyenDeposuProvider)?.sil();
      rethrow;
    }
    if (yanit.devret) {
      // Küçük model mesajı bıraktı: aynı mesaj baştan güçlü modele gider.
      await ref.read(kocKullanimDeposuProvider).ekle(yanit.token, model: yanit.model, birSaat: b.istek.birSaat, isi: b.genel ? KocIsi.genel : KocIsi.sohbet);
      _bekleyen = null;
      final m = await sohbet.bul(b.mesajId);
      state = state.copyWith(akan: '');
      if (m != null) await _cevapla(b.kanal, m, adlanacak: b.adlanacak, silinecek: b.silinecek, guclu: true, sesli: b.sesli);
      return;
    }
    // Kayıtlar cevap yazılmadan ÖNCE işlenir: uygulama burada kapanırsa saklanan tur kaldığı kayıttan
    // sürer (cevap yazılmışsa sürdürülmez).
    final duzeltmeydi = b.devam.duzeltme != null; // saklanan tur düzeltme isteğinden sürdü
    var sorunlar = await _kayitlariIsle(b, duzeltmeydi ? b.devam.metinler.skip(b.devam.duzeltme!).join('\n\n') : yanit.metin, duzeltme: duzeltmeydi);
    // Koç yazdığını denetler: öğrencinin göreceği bir kayıt olmadıysa aynı turda BİR kez düzeltir. Sessiz
    // kayıtlarınki sonraki mesajla gider; ayrı istek harcanmaz.
    if (sorunlar.any(_hemenDuzelt) && !await _sinirDolu() && b.devam.duzelt(kayitSorunuMetni(sorunlar))) {
      final ilk = yanit;
      state = state.copyWith(adim: () => 'Düzeltiyor…');
      await _sakla(b);
      try {
        yanit = await sor();
        sorunlar = await _kayitlariIsle(b, b.devam.metinler.skip(b.devam.duzeltme!).join('\n\n'), duzeltme: true);
      } catch (_) {
        // Düzeltme gitmediyse eldeki cevap yazılır; koç sorunu sonraki mesajda görür.
        yanit = ilk;
      }
    }
    _kayitHatalari[b.kanal] = sorunlar;
    _bekleyen = null;
    await ref.read(kocKullanimDeposuProvider).ekle(yanit.token, model: yanit.model, birSaat: b.istek.birSaat, isi: b.genel ? KocIsi.genel : KocIsi.sohbet);
    if (b.sicakAnahtar != null && !b.istek.onbelleksiz && yanit.kaynak == 'claude' && !yanit.reddedildi) await _sicakYaz(b);
    await b.araclar.gunlugeYaz('sohbet', turler: const ['sohbet', 'hakkimda'], adet: {'mesaj': b.istek.mesajlar.length});
    final ayiklanan = hakkimdaOnerileriniAyikla(yanit.metin);
    var govde = ayiklanan.metin;
    if (yanit.reddedildi && govde.isEmpty) {
      // Yeniden yazmada elde iyi bir cevap var: yerine ret yazılmaz.
      b.silinecek.isEmpty ? govde = 'Claude bu isteği yanıtlamadı.' : state = state.copyWith(hata: () => 'Yeni cevap gelmedi, eskisi duruyor.');
    }
    // Koç yalnız kayıt yazdıysa öğrenci cevapsız kalmasın.
    if (govde.isEmpty && !yanit.reddedildi && (b.devam.duzeltme != null || b.devam.aracSonuclari.keys.any((x) => x.startsWith('k')))) govde = 'Tamam.';
    if (yanit.kesildi && govde.isNotEmpty) govde = '$govde\n(yanıt uzunluk sınırında kesildi)';
    if (govde.isNotEmpty) govde = _kaynakli(govde, b.devam);
    if (govde.isNotEmpty) {
      // Yeniden yazma: eski cevap ancak yenisi elde olunca silinir.
      if (b.silinecek.isNotEmpty) await sohbet.hepsiniSil(b.silinecek);
      await sohbet.ekle(rol: 'koc', metin: govde, kaynak: yanit.kaynak, model: yanit.model, kanal: b.kanal, id: b.cevapId, yoksaEkle: true);
    }
    await _islemYaz(b.islemId, b.kanal, b.devam.islemler);
    await ref.read(kocBekleyenDeposuProvider)?.sil();
    state = state.copyWith(sure: (hazirlik: _hazirlik, ilkYazi: ilkYazi, toplam: _saat.elapsed, istek: yanit.istek));
    final hazir = b.yurutucu.hazirOturum;
    if (hazir != null) state = state.copyWith(hazirOturum: () => hazir, hazirKanal: () => b.kanal);
    if (b.yurutucu.gosterilen case final g?) {
      final acik = ref.read(kocKesifProvider) != null;
      ref.read(kocKesifProvider.notifier).goster(g);
      if (!acik) ref.read(kocKesifIstegiProvider.notifier).iste();
    }
    // Öneri yalnız listede bekler; depoya yazmak için oneriKabul gerekir.
    if (!b.genel) state = state.copyWith(oneriler: [...state.oneriler, ...ayiklanan.oneriler]);
    unawaited(_bakim(b, govde));
  }

  /// Hata satırı '- ad: neden' biçimindedir.
  static bool _hemenDuzelt(String hata) => !sessizKayitMi(hata.substring(2).split(':').first);

  /// Yanıtın `<kayit>` bölümünü telefonda çalıştırır: Claude'a istek gitmez. Biten kayıt saklanan tura
  /// işlenir; yeniden başlarsa ikinci kez yazılmaz. Çalışmayanı koç bir sonraki mesajda görür.
  /// [yarimda]: öğrenci durdurdu; yalnız tamamlanmış kayıtlar işlenir, sondaki yarım satır hata sayılmaz.
  /// Dönen: çalışmayanlar ve sonucu koçun sandığından farklı olanlar. [duzeltme]: bunlar düzeltme
  /// cevabının kayıtlarıdır. Web'e bakılan turda çoğu kayıt çalışmaz, öğrencinin onayını bekler.
  Future<List<String>> _kayitlariIsle(_BekleyenTur b, String yanit, {bool yarimda = false, bool duzeltme = false}) async {
    final hatalar = <String>[];
    final onay = <KocKayit>[];
    var kayitlar = kayitlariAyikla(yanit);
    if (yarimda) kayitlar = [for (final k in kayitlar) if (k.sorun == null) k];
    if (b.genel) kayitlar = b.devam.webSorusu > 0 ? const [] : [for (final k in kayitlar) if (k.sorun == null && genelKayitlar.contains(k.ad)) k];
    if (kayitlar.isNotEmpty) state = state.copyWith(adim: () => 'Kaydediyor…');
    for (final (i, k) in kayitlar.indexed) {
      final no = '${duzeltme ? 'd' : 'k'}$i';
      if (b.devam.aracSonuclari[no] case final Map<Object?, Object?> biten) {
        if (biten['hata'] case final String h) hatalar.add(h);
        if (biten['onay'] == true) onay.add(k);
        continue;
      }
      final tanim = kocKayitTanimi(k.ad);
      final girdi = sessizToparla(k.ad, k.girdi);
      final sorun = k.sorun ?? (k.ad.isEmpty ? '"a" alanı yok' : tanim == null ? 'böyle bir kayıt yok' : aracGirdiHatasi(tanim.inputSchema, girdi));
      if (sorun == null && b.devam.webSorusu > 0 && !webSerbestKayitlar.contains(k.ad)) {
        onay.add(k);
        b.devam.aracSonuclari[no] = {'tamam': true, 'onay': true};
        await b.devam.kaydet?.call();
        continue;
      }
      KocAracCevabi c;
      try {
        c = sorun != null
            ? KocAracCevabi(sorun, hata: true)
            : await b.yurutucu.calistir(k.ad, girdi, oturum: kocIslemOturumu(b.islemId), mesajId: b.mesajId, kanal: b.kanal);
      } catch (_) {
        c = const KocAracCevabi('beklenmeyen hata', hata: true);
      }
      // Biçimi bu mesajla gitmemiş bir kayıt olabilir: hatayla birlikte söylenir.
      final bicim = sorun == null || tanim == null ? '' : '\n  Biçimi: ${kayitSozdizimiSec({k.ad}).replaceFirst('- ', '')}';
      final hata = c.hata || c.bilsin ? '- ${k.ad.isEmpty ? '${i + 1}. satır' : k.ad}: ${c.metin}$bicim' : null;
      if (hata != null) hatalar.add(hata);
      if (!c.hata && c.ozet != null) b.devam.islemler.add(c.ozet!);
      b.devam.aracSonuclari[no] = {'tamam': !c.hata, 'hata': ?hata};
      await b.devam.kaydet?.call();
    }
    if (onay.isNotEmpty) await ref.read(kocWebDeposuProvider).onayEkle(WebOnayi(id: '${b.islemId}${duzeltme ? '-d' : ''}', kanal: b.kanal, mesajId: b.mesajId, kayitlar: onay));
    // Genel sohbette yazılamayan bilgi için ikinci istek gitmez.
    return b.genel ? const [] : hatalar;
  }

  /// Web'e bakıldıysa kaynaklar cevabın altına bağlantı olarak eklenir.
  static String _kaynakli(String govde, KocDevam d) => d.kaynaklar.isEmpty ? govde : '$govde\n\n${kaynakSatiri(d.kaynaklar)}';

  /// Durdurulan turun yazılanı ve yaptıkları kalır; yarıda kalan tur SÜRDÜRÜLMEZ. Yeniden yazma
  /// durdurulursa tamamlanmış eski cevap kalır, yarım yenisi atılır.
  Future<void> _durduruldu(_BekleyenTur b, KocDevam d) async {
    final sohbet = ref.read(kocSohbetDeposuProvider);
    _bekleyen = null;
    final govde = onerisizMetin(state.akan).trim();
    if (govde.isNotEmpty && b.silinecek.isEmpty) {
      // Yazısı kalan cevabın tamamlanmış kayıtları da kalır: "ekledim" deyip eklememiş olmasın.
      _kayitHatalari[b.kanal] = await _kayitlariIsle(b, state.akan, yarimda: true);
      await sohbet.ekle(rol: 'koc', metin: _kaynakli('$govde\n\n*(durduruldu)*', d), kaynak: 'claude', kanal: b.kanal, id: b.cevapId, yoksaEkle: true);
    }
    await _islemYaz(b.islemId, b.kanal, d.islemler);
    if (d.input + d.output + d.cacheRead + d.cacheCreation > 0) {
      await ref.read(kocKullanimDeposuProvider).ekle(d.token,
          model: b.istek.kucuk ? claudeHaikuModel : (await ref.read(kocAyarDeposuProvider).oku()).model.modelKimligi, birSaat: b.istek.birSaat, isi: b.genel ? KocIsi.genel : KocIsi.sohbet);
    }
    await ref.read(kocBekleyenDeposuProvider)?.sil();
  }

  /// Cevaptan sonra arkada: eski öbeklerin özeti, yeni sohbetin adı. Hata sohbeti etkilemez.
  Future<void> _bakim(_BekleyenTur b, String cevap) async {
    try {
      final bakim = ref.read(kocSohbetBakimiProvider);
      if (bakim == null || await _sinirDolu()) return;
      final kullanim = ref.read(kocKullanimDeposuProvider);
      final sohbet = ref.read(kocSohbetDeposuProvider);
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      if (b.adlanacak case final a? when cevap.isNotEmpty && !gizli.gizliMi('koc_sohbet', b.mesajId)) {
        final soru = (await sohbet.bul(b.mesajId))?.metin ?? '';
        final t = await bakim.adla(kanal: a.kanal, gecici: a.gecici, soru: soru, cevap: cevap);
        if (t != null) await kullanim.ekle(t, model: claudeHaikuModel, isi: KocIsi.ozet);
      }
      for (final t in await bakim.ozetle(kanal: b.kanal, gecmis: await _gorunurGecmis(b.kanal), gizli: gizli)) {
        await kullanim.ekle(t, model: claudeHaikuModel, isi: KocIsi.ozet);
      }
    } catch (_) {}
  }

  /// Onay: satırı "Hakkımda"ya ekler (kaynak koc).
  Future<void> oneriKabul(HakkimdaOneri o) async {
    await ref.read(kocHakkimdaDeposuProvider).ekle(o.metin, tur: o.tur, kaynak: 'koc');
    state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);
  }

  /// Reddet: hiçbir şey yazılmaz.
  void oneriGec(HakkimdaOneri o) => state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);

  /// "İkinci görüş iste": GEÇMİŞSİZ bağımsız istek (özet + öğrencinin son sorusu + gizli olmayan Hakkımda).
  /// Sonuç açık sohbete `rol=ikinci_gorus` olarak yazılır; geçmişe istek olarak girmez.
  Future<void> ikinciGorus() async {
    if (state.gonderiyor) return;
    final k = ref.read(kocAktifKanalProvider);
    if (yeniKanalMi(k) || await _genelMi(k) || state.gonderiyor) return;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    // Bayrak ilk await'ten önce: iki istek üst üste binmez.
    _iptal = KocIptal();
    state = state.copyWith(gonderiyor: true, kanal: k, akan: '', hata: () => null, yenidenDenenir: false, durduruluyor: false, adim: () => 'İkinci görüş alınıyor…');
    try {
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      final son = (await sohbet.hepsi(kanal: k)).reversed.where((m) => m.rol == 'ogrenci' && m.metin.trim().isNotEmpty && !gizli.gizliMi('koc_sohbet', m.id)).firstOrNull;
      if (son == null) {
        state = state.copyWith(hata: () => 'İkinci görüş için önce bir soru yaz.');
        return;
      }
      if (await _sinirDolu()) {
        await sohbet.ekle(rol: 'ikinci_gorus', metin: bugunlukYeterMetni, kaynak: 'yerel', kanal: k);
        return;
      }
      final araclar = ref.read(kocAraclariProvider(await _uykuIzni()));
      final istek = kocIkinciGorusIstekKur(
        soru: son.metin,
        ozet: await araclar.ozet(),
        hakkimda: await ref.read(kocHakkimdaDeposuProvider).hepsi(),
        gizli: gizli,
      );
      final yanit = await ref.read(ikinciGorusModelProvider).yanitla(istek, iptal: _iptal, onText: (p) => state = state.copyWith(akan: state.akan + p, adim: () => null));
      await ref.read(kocKullanimDeposuProvider).ekle(yanit.token, model: yanit.model, isi: KocIsi.ikinci);
      await araclar.gunlugeYaz('ikinci_gorus', turler: const ['ozet', 'hakkimda'], adet: {'mesaj': 1});
      final govde = yanit.metin.trim();
      if (govde.isNotEmpty) await sohbet.ekle(rol: 'ikinci_gorus', metin: govde, kaynak: yanit.kaynak, model: yanit.model, kanal: k);
    } on KocDurduruldu {
      // Durduruldu: yarım ikinci görüş saklanmaz.
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      _turuBitir();
    }
  }
}

class _BekleyenTur {
  _BekleyenTur({
    required this.istek,
    required this.kanal,
    required this.islemId,
    required this.mesajId,
    required this.cevapId,
    required this.zaman,
    required this.gizli,
    required this.paylasim,
    required this.yurutucu,
    required this.araclar,
    this.web = false,
    this.genel = false,
    this.sesli = false,
    this.sicakAnahtar,
    this.silinecek = const {},
    this.adlanacak,
    KocDevam? devam,
  }) : devam = devam ?? KocDevam();

  /// Cevap okunacak: küçük model devrederse de kısa kalır.
  final bool sesli;

  /// Yeni cevap gelince silinen eski cevap (yeniden yazma).
  final Set<String> silinecek;

  /// Bu turla açılan sohbet ve ilk mesajdan türeyen geçici adı.
  final ({String kanal, String gecici})? adlanacak;
  final KocIstek istek;
  final String kanal;
  final String islemId;
  final String mesajId;
  final String cevapId;
  final DateTime zaman;
  final Set<String> gizli;

  /// İstek kurulurken açık olan sağlık paylaşımları ([KocBekleyen.paylasim]).
  final Set<String> paylasim;
  final KocAracYurutucu yurutucu;
  final KocAraclari araclar;

  /// İsteğin araç listesinde web araması var mı.
  final bool web;

  /// Genel sohbetin turu: yalnız [genelKayitlar] işlenir, Hakkımda önerisi gösterilmez.
  final bool genel;

  /// [KocSicak.anahtar]; null: bu tur hazır tutulmaz (genel sohbet, diskten süren tur).
  final String? sicakAnahtar;
  final KocDevam devam;

  /// Koptu ve sürdürülebilir.
  bool yarim = false;

  /// Öne dönünce kendiliğinden kaç kez sürdürüldü.
  int otomatik = 0;
}

final kocSohbetDenetleyiciProvider = NotifierProvider<KocSohbetDenetleyici, KocSohbetDurumu>(KocSohbetDenetleyici.new);

/// Bir turun değişiklik defteri oturumu; işlem mesajının kimliğinden türer.
String kocIslemOturumu(String islemMesajId) => 'koc:$islemMesajId';
