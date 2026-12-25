import 'dart:io' show File;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/app_version.dart';
import '../../core/di/core_providers.dart';
import '../../core/media/media_storage.dart';
import '../claude_api/claude_providers.dart';
import '../claude_api/domain/claude_error.dart';
import '../settings/settings_providers.dart' show reminderServiceProvider;
import '../anlik/anlik_providers.dart';
import '../ekran/ekran_providers.dart';
import '../library/library_providers.dart';
import '../notes/notes_providers.dart';
import '../question_bank/question_bank_providers.dart';
import '../takvim/takvim_providers.dart';
import '../yapilacaklar/yapilacak_providers.dart';
import 'data/koc_arac_yurutucu.dart';
import 'data/koc_bekleyen_deposu.dart';
import 'data/koc_bilgi_deposu.dart';
import 'data/koc_cizelge_deposu.dart';
import 'data/koc_dosya_deposu.dart';
import 'data/koc_kanal_deposu.dart';
import 'data/koc_mesaj_cesitlendirici.dart';
import 'domain/koc_arac_tanimlari.dart';
import 'domain/koc_bilgi.dart';
import 'domain/koc_cizelge.dart';
import 'domain/koc_dosya.dart';
import 'domain/koc_hedef.dart';
import 'domain/koc_v10_baglam.dart';
import 'data/claude_coach_model.dart';
import 'data/koc_araclari.dart';
import 'data/koc_bildirim_deposu.dart';
import 'koc_arka_plan.dart';
import 'koc_bildirim_servisi.dart';
import 'data/koc_mesaj_girdi_okuyucu.dart';
import 'data/koc_ayar_deposu.dart';
import 'data/koc_gizli_deposu.dart';
import 'data/koc_hakkimda_deposu.dart';
import 'data/koc_kullanim_deposu.dart';
import 'data/koc_sohbet_deposu.dart';
import 'domain/coach_model.dart';
import 'domain/koc_ayarlar.dart';
import 'domain/koc_gizli.dart';
import 'domain/koc_hakkimda_oneri.dart';
import 'domain/koc_istek.dart';
import 'domain/koc_kullanim.dart';
import 'domain/koc_mesaj_ayarlari.dart';
import 'domain/koc_mesaj_kurallari.dart';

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

/// Koçun veriye tek kapısı, kanal 'uygulama'. Parametre: uyku verisi dahil mi
/// (`saglik.rapora_dahil` açıksa true).
final kocAraclariProvider = Provider.family<KocAraclari, bool>(
  (ref, uyku) => KocAraclari(ref.watch(appDatabaseProvider), kanal: 'uygulama', uyku: uyku, clock: ref.watch(clockProvider)),
);

final kocKanalDeposuProvider = Provider((ref) => KocKanalDeposu(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider)));
final kocKanallarProvider = StreamProvider<List<KocKanal>>((ref) => ref.watch(kocKanalDeposuProvider).izle());
final kocHedefDeposuProvider = Provider((ref) => KocHedefDeposu(ref.watch(appDatabaseProvider)));
final kocHedefProvider = StreamProvider<KocHedef>((ref) => ref.watch(kocHedefDeposuProvider).izle());

/// Koç ekranında açık kanal (ana kanal ya da bir sohbet).
class KocAktifKanal extends Notifier<String> {
  @override
  String build() => anaKanal;

  void sec(String kanal) => state = kanal;
}

final kocAktifKanalProvider = NotifierProvider<KocAktifKanal, String>(KocAktifKanal.new);

/// Açık kanalın mesajları.
final kocSohbetProvider = StreamProvider<List<KocMesaj>>(
  (ref) => ref.watch(kocSohbetDeposuProvider).izle(kanal: ref.watch(kocAktifKanalProvider)),
);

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
      medya: _medyaVarsa(ref),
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

final kocCizelgeDeposuProvider = Provider<KocCizelgeDeposu>((ref) => KocCizelgeDeposu(
      ref.watch(appDatabaseProvider),
      clock: ref.watch(clockProvider),
      ids: ref.watch(idGeneratorProvider),
    ));
final kocHakkimdaProvider = StreamProvider<List<HakkimdaSatiri>>((ref) => ref.watch(kocHakkimdaDeposuProvider).izle());
final kocGizliProvider = StreamProvider<GizliKume>((ref) => ref.watch(kocGizliDeposuProvider).izle());
final kocKullanimProvider = StreamProvider<KocKullanimGunu>((ref) => ref.watch(kocKullanimDeposuProvider).izle());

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
    cesitOku: () => ref.read(kocMesajCesitlendiriciProvider).oku(),
  );
});

/// Bildirim metinlerini günde iki kez Haiku ile çeşitlendirir (anahtar yoksa şablon gider).
final kocMesajCesitlendiriciProvider = Provider((ref) => KocMesajCesitlendirici(
      db: ref.watch(appDatabaseProvider),
      haiku: ClaudeHaikuIstemcisi(client: ref.watch(claudeClientProvider), anahtar: ref.watch(claudeAnahtarOkuyucuProvider)),
      clock: ref.watch(clockProvider),
    ));

/// Koç mesajlarını yeniden planlar (Android + hata yutulur: planlama uygulamayı bozmaz).
final kocYenidenPlanlaProvider = Provider<Future<void> Function()>((ref) => () async {
      if (!ref.read(kocBildirimAktifProvider)) return;
      final servis = ref.read(kocBildirimServisiProvider);
      try {
        await servis.yenidenPlanla();
      } catch (_) {}
      // Yapılacakların hatırlatmaları (koç mesaj ayarından bağımsız; öğrenci ya da koç kurdu).
      try {
        await ref.read(reminderServiceProvider).yapilacaklariKur([
          for (final y in await ref.read(yapilacakDeposuProvider).hepsi())
            if (y.acik && y.hatirlat != null) (y.hatirlat!, y.baslik),
        ]);
      } catch (_) {}
      // Günde iki kez metinler çeşitlenir; günlük sınır doluysa istek gitmez.
      try {
        final ayar = await ref.read(kocAyarDeposuProvider).oku();
        if (sinirDoldu(await ref.read(kocKullanimDeposuProvider).bugun(), ayar.gunlukSinir)) return;
        final g = await servis.cesitGirdisi();
        final token = await ref.read(kocMesajCesitlendiriciProvider).gerekirseUret(metinler: g.plan, sonGonderilenler: g.gonderilen);
        if (token != null) {
          await ref.read(kocKullanimDeposuProvider).ekle(token);
          await servis.yenidenPlanla();
        }
      } catch (_) {}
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
        '(SELECT COUNT(*) || \':\' || COALESCE(SUM(sorulacak), 0) FROM koc_takipler WHERE durum = \'acik\') || \'/\' || '
        '(SELECT COUNT(*) FROM mock_exams) || \'/\' || (SELECT COUNT(*) FROM question_cards WHERE mock_exam_id IS NOT NULL) AS koc_mesaj_degisim',
        readsFrom: {db.anlikNotes, db.studySessions, db.planTasks, db.studyPlans, db.kocSohbet, db.yapilacaklar, db.takvimKalemleri, db.kocTakipler, db.mockExams, db.questionCards},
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
  const KocSohbetDurumu({this.gonderiyor = false, this.akan = '', this.hata, this.oneriler = const [], this.hazirOturum, this.hazirKanal, this.adim, this.yenidenDenenir = false, this.sure});
  final bool gonderiyor;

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
  }) =>
      KocSohbetDurumu(
        adim: adim != null ? adim() : this.adim,
        sure: sure ?? this.sure,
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

  /// Saat (Huawei) verisi bu sürümde yok; uyku yalnız elle tutulan kayıttan gelir.
  Future<bool> _uykuIzni() async => false;

  /// Uyku saati geçmişse koça "kısa kes, yatmasını söyle" bağlamı (yatma saati ayarlıysa).
  Future<String?> _gecSaatBaglami() async {
    final a = ref.read(kocMesajAyarlariProvider).value ??
        await ref.read(kocAyarDeposuProvider).mesajOku(varsayilanAcik: ref.read(kocMesajVarsayilanAcikProvider));
    return gecSaatBaglami(ref.read(clockProvider)(), a.yatma, a.sessizBit);
  }

  Future<bool> _sinirDolu() async {
    final ayar = ref.read(kocAyarlarProvider).value ?? await ref.read(kocAyarDeposuProvider).oku();
    return sinirDoldu(await ref.read(kocKullanimDeposuProvider).bugun(), ayar.gunlukSinir);
  }

  /// Bilgi deposunun bu isteğe giren kısmı. [mesaj]: öğrencinin yazdığı; ilgili bilgiler öne geçer.
  Future<String> _bilgiBaglami(String mesaj, GizliKume gizli, DateTime simdi, {required bool takvimBos}) async {
    final gozlemler = await ref.read(kocBilgiDeposuProvider).gorunur(gizli);
    final alanlar = bilgiDerle(gozlemler, simdi);
    final islenen = islenenDosyalar(gozlemler);
    // Son 3 günde "Dosya seç" ile gelen, koçun okuyabildiği ama henüz işlemediği dosyalar.
    final gorunurEkler = {
      for (final m in await ref.read(kocSohbetDeposuProvider).hepsi(kanal: null))
        if (m.ekler.isNotEmpty && !gizli.gizliMi('koc_sohbet', m.id)) ...m.ekler,
    };
    final islenmemis = [
      for (final d in (await ref.read(kocDosyaDeposuProvider).hepsi()).values)
        if (d.tur.okunur && gorunurEkler.contains(d.yol) && !islenen.containsKey(d.yol) && simdi.difference(d.zaman).inDays < 3) d,
    ]..sort((a, b) => b.zaman.compareTo(a.zaman));
    if (alanlar.isNotEmpty) await ref.read(kocAraclariProvider(false)).gunlugeYaz('bilgi', turler: const ['bilgi'], adet: {'bilgi': alanlar.length});
    return bilgiOzeti(
      alanlar: alanlar,
      simdi: simdi,
      mesaj: mesaj,
      dosyalar: islenen,
      islenmemis: {for (final d in islenmemis.take(5)) d.yol: d.ad},
      takvimBos: takvimBos,
    );
  }

  /// Koçum 10 bağlamı: şu an, hedef, takvim, yapılacaklar, kitaplar, bilgi deposu.
  Future<String> _v10Baglam(String mesaj) async {
    final kitaplar = await ref.read(libraryRepositoryProvider).watchLibrary().first;
    final simdi = ref.read(clockProvider)();
    final cizelgeDeposu = ref.read(kocCizelgeDeposuProvider);
    final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
    // Oturumlar ve ekran süresi çizelgeye kendiliğinden girer (tekrar okununca kopya olmaz).
    await cizelgeDeposu.kayitlardanDoldur(bas: simdi.subtract(const Duration(hours: 48)));
    final takvim = await ref.read(takvimDeposuProvider).hepsi();
    return kocV10Baglami(
      simdi: simdi,
      takvim: takvim,
      bilgi: await _bilgiBaglami(mesaj, gizli, simdi, takvimBos: takvim.isEmpty),
      yapilacaklar: await ref.read(yapilacakDeposuProvider).hepsi(),
      kitaplar: [
        for (final k in kitaplar) KocKitapSatiri(id: k.id, ad: k.title, ders: '${k.examType} ${k.subject}', sayfa: k.pageCount),
      ],
      hedef: await ref.read(kocHedefDeposuProvider).oku(),
      ekranSuresi: await kocEkranOzeti(ref),
      cizelge: cizelgeOzeti(await cizelgeDeposu.cizelge(simdi.subtract(const Duration(hours: 24)), simdi), simdi),
      okul: okulOzeti([
        // Gizli ders notunun varlığı da koça söylenmez.
        for (final o in await cizelgeDeposu.okul(bas: simdi.subtract(const Duration(days: 21))))
          o.notId != null && gizli.gizliMi('study_notes', o.notId!) ? OkulKaydi(id: o.id, tarih: o.tarih, ders: o.ders, konu: o.konu) : o,
      ], simdi),
      takipler: takipOzeti(await cizelgeDeposu.acikTakipler(), simdi),
    );
  }

  /// Son kullanıcı turunun eklerini bloğa çevirir: fotoğraf, PDF ve düz metin içeriğiyle gider;
  /// öbür türler yalnız saklıdır (koç adını ve türünü metinde görür). Yalnız bu tur: eskiler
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
        final b = await kocEkYukle(medya.resolve(e), yol: e, ad: dosyalar[e]?.ad, eksik: eksik);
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
  /// [kanal] verilmezse açık kanal.
  Future<void> gonder(String metin, {String? ekBaglam, String? kanal, List<String> ekler = const []}) async {
    final t = metin.trim();
    if ((t.isEmpty && ekler.isEmpty) || state.gonderiyor) return;
    final String? aktif = ref.read(kocAktifKanalProvider);
    final String k = kanal ?? aktif ?? anaKanal;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    // Çift gönderim: bayrak İLK await'ten önce kurulur. Yeni mesaj, yarıda kalan turu bırakır.
    _bekleyen = null;
    _diskeBakildi = true;
    _saat
      ..reset()
      ..start();
    state = state.copyWith(gonderiyor: true, akan: '', hata: () => null, yenidenDenenir: false, adim: () => 'Düşünüyor…');
    try {
      await ref.read(kocBekleyenDeposuProvider)?.sil();
      final mesaj = await sohbet.ekle(rol: 'ogrenci', metin: t, kanal: k, ekler: ekler);
      if (k != anaKanal) await ref.read(kocKanalDeposuProvider).dokun(k);
      // Koç mesajına cevap: bugünkü cevapsız bildirimler `cevaplandi` olur (yerel, istek yok).
      await kocCevapIsle(ref.read(kocBildirimDeposuProvider), ref.read(clockProvider)());
      // Sınır dolduysa istek HİÇ gitmez: yerel mesaj.
      if (await _sinirDolu()) {
        await sohbet.ekle(rol: 'koc', metin: bugunlukYeterMetni, kaynak: 'yerel', kanal: k);
        return;
      }
      final uykuIzni = await _uykuIzni();
      final araclar = ref.read(kocAraclariProvider(uykuIzni));
      final ozet = await araclar.ozet();
      // Sağlıktan türeyen koç bildirimleri (uyku_kisa) ayar kapalıyken Claude'a GİTMEZ.
      final saglikMesajlari = uykuIzni ? const <String>{} : await ref.read(kocBildirimDeposuProvider).saglikTurevliSohbetKimlikleri(saglikTurevSablonlari);
      final dosyalar = await ref.read(kocDosyaDeposuProvider).hepsi();
      final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
      final temel = kocIstekKur(
        gecmis: [for (final m in await sohbet.hepsi(kanal: k)) if (!saglikMesajlari.contains(m.id)) m],
        ozet: '$ozet\n\n${await _v10Baglam(t)}',
        hakkimda: await ref.read(kocHakkimdaDeposuProvider).hepsi(),
        gizli: gizli,
        ekBaglam: ekBaglam ?? await _gecSaatBaglami(),
        dosyalar: dosyalar,
      );
      // Bu turun yaptıkları tek bir defter oturumunda toplanır: "geri al" hepsini birden alır.
      final islemId = ref.read(idGeneratorProvider).next();
      final yurutucu = ref.read(kocAracYurutucuProvider)..hazirOturum = null;
      _bekleyen = _BekleyenTur(
        istek: _istek(temel.kurallar, temel.degisken, await _sonTuraEkleri(temel.mesajlar, dosyalar), yurutucu, islemId, mesaj.id),
        kanal: k,
        islemId: islemId,
        mesajId: mesaj.id,
        cevapId: ref.read(idGeneratorProvider).next(),
        zaman: ref.read(clockProvider)(),
        gizli: gizli.ids,
        yurutucu: yurutucu,
        araclar: araclar,
      );
      _hazirlik = _saat.elapsed;
      await _calistir();
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      state = state.copyWith(gonderiyor: false, akan: '', adim: () => null);
      ref.read(kocArkaPlanProvider).bitir();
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
    state = state.copyWith(gonderiyor: true, akan: b.devam.yazilan, hata: () => null, yenidenDenenir: false);
    try {
      if (!await _sohbetAyni(kanal: b.kanal, mesajId: b.mesajId, cevapId: b.cevapId, gizli: b.gizli)) {
        _bekleyen = null;
        await ref.read(kocBekleyenDeposuProvider)?.sil();
        state = state.copyWith(hata: () => 'Bu arada sohbet ya da gizli kayıtlar değişti. Mesajını yeniden yaz.');
        return;
      }
      await _calistir();
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      state = state.copyWith(gonderiyor: false, akan: '', adim: () => null);
      ref.read(kocArkaPlanProvider).bitir();
    }
  }

  _BekleyenTur? _bekleyen;
  bool _diskeBakildi = false;
  final _saat = Stopwatch();
  Duration _hazirlik = Duration.zero;

  /// Öne her dönüşte en çok bu kadar kez kendiliğinden sürdürülür (sürekli hata token yakmasın).
  static const _enCokOtomatik = 3;

  /// Bu süreden eski yarım tur kendiliğinden gitmez; "Yeniden dene" ile sürer.
  static const _otomatikOmru = Duration(minutes: 30);
  static const _saklamaOmru = Duration(hours: 24);

  KocIstek _istek(String kurallar, String degisken, List<KocTur> mesajlar, KocAracYurutucu yurutucu, String islemId, String mesajId) => KocIstek(
        kurallar: kurallar,
        degisken: degisken,
        mesajlar: mesajlar,
        araclar: kocAracTanimlari,
        aracCalistir: (ad, girdi) => yurutucu.calistir(ad, girdi, oturum: kocIslemOturumu(islemId), mesajId: mesajId),
      );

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
  /// mesaj gelmemiş ve o günden beri HİÇBİR kayıt gizlenmemiş olmalı (istek gizleneni içerebilir).
  Future<bool> _sohbetAyni({required String kanal, required String mesajId, required String cevapId, required Set<String> gizli}) async {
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
          await _sohbetAyni(kanal: k.kanal, mesajId: k.mesajId, cevapId: k.cevapId, gizli: k.gizli);
      if (!gecerli) {
        if (!state.gonderiyor) await depo.sil();
        return;
      }
      final dosyalar = await ref.read(kocDosyaDeposuProvider).hepsi();
      final turlar = await _sonTuraEkleri(k.turlar, dosyalar, eksikYaz: false);
      final sinirDolu = await _sinirDolu();
      if (state.gonderiyor || _bekleyen != null) return; // bu arada yeni mesaj yazıldı
      final yurutucu = ref.read(kocAracYurutucuProvider)..hazirOturum = null;
      _bekleyen = _BekleyenTur(
        istek: _istek(k.kurallar, k.degisken, turlar, yurutucu, k.islemId, k.mesajId),
        kanal: k.kanal,
        islemId: k.islemId,
        mesajId: k.mesajId,
        cevapId: k.cevapId,
        zaman: k.zaman,
        gizli: k.gizli,
        yurutucu: yurutucu,
        araclar: ref.read(kocAraclariProvider(false)),
        devam: k.devam,
      )..yarim = true;
      if (yas < _otomatikOmru && !sinirDolu) {
        await _hazirOturumuYenile(k.devam, yurutucu);
        return await yenidenDene();
      }
      state = state.copyWith(hata: () => 'Son mesajının cevabı yarım kalmış.', yenidenDenenir: true);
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
    ));
  }

  Future<void> _calistir() async {
    final b = _bekleyen!;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final KocYanit yanit;
    Duration? ilkYazi;
    b.yarim = false;
    b.devam.kaydet = () => _sakla(b);
    await _sakla(b);
    try {
      yanit = await ref.read(coachModelProvider).yanitla(
            b.istek,
            devam: b.devam,
            onText: (p) {
              ilkYazi ??= _saat.elapsed;
              state = state.copyWith(akan: state.akan + p);
            },
            onSifirla: (m) => state = state.copyWith(akan: m),
            onAdim: (a) => state = state.copyWith(adim: () => a),
          );
    } on KocYarimKaldi catch (e) {
      b.yarim = true;
      // Bu ana kadar yapılanlar görünür kalsın ("geri al" da çalışsın); bitince satır tamamlanır.
      if (e.devam.islemler.isNotEmpty) {
        await sohbet.ekleYaDaGuncelle(
            id: b.islemId, rol: 'koc', metin: [for (final i in e.devam.islemler) '• $i'].join('\n'), kaynak: kocIslemKaynagi, kanal: b.kanal);
      }
      state = state.copyWith(yenidenDenenir: true);
      rethrow;
    } catch (_) {
      await ref.read(kocBekleyenDeposuProvider)?.sil();
      rethrow;
    }
    _bekleyen = null;
    await ref.read(kocKullanimDeposuProvider).ekle(yanit.token);
    await b.araclar.gunlugeYaz('sohbet', turler: const ['sohbet', 'hakkimda'], adet: {'mesaj': b.istek.mesajlar.length});
    final ayiklanan = hakkimdaOnerileriniAyikla(yanit.metin);
    var govde = ayiklanan.metin;
    if (yanit.reddedildi && govde.isEmpty) govde = 'Claude bu isteği yanıtlamadı.';
    if (yanit.kesildi) govde = '$govde\n(yanıt uzunluk sınırında kesildi)';
    if (govde.isNotEmpty) {
      await sohbet.ekle(rol: 'koc', metin: govde, kaynak: yanit.kaynak, model: yanit.model, kanal: b.kanal, id: b.cevapId, yoksaEkle: true);
    }
    if (yanit.islemler.isNotEmpty) {
      await sohbet.ekleYaDaGuncelle(
          id: b.islemId, rol: 'koc', metin: [for (final i in yanit.islemler) '• $i'].join('\n'), kaynak: kocIslemKaynagi, kanal: b.kanal);
    }
    await ref.read(kocBekleyenDeposuProvider)?.sil();
    state = state.copyWith(sure: (hazirlik: _hazirlik, ilkYazi: ilkYazi, toplam: _saat.elapsed, istek: yanit.istek));
    final hazir = b.yurutucu.hazirOturum;
    if (hazir != null) state = state.copyWith(hazirOturum: () => hazir, hazirKanal: () => b.kanal);
    // Öneri yalnız listede bekler; depoya yazmak için oneriKabul gerekir.
    state = state.copyWith(oneriler: [...state.oneriler, ...ayiklanan.oneriler]);
  }

  /// Onay: satırı "Hakkımda"ya ekler (kaynak koc).
  Future<void> oneriKabul(HakkimdaOneri o) async {
    await ref.read(kocHakkimdaDeposuProvider).ekle(o.metin, tur: o.tur, kaynak: 'koc');
    state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);
  }

  /// Reddet: hiçbir şey yazılmaz.
  void oneriGec(HakkimdaOneri o) => state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);

  /// "İkinci görüş iste": GEÇMİŞSİZ bağımsız istek (özet + öğrencinin son sorusu + gizli olmayan Hakkımda).
  /// Sonuç `rol=ikinci_gorus` olarak yazılır; ana sohbet geçmişine istek olarak girmez.
  Future<void> ikinciGorus() async {
    if (state.gonderiyor) return;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
    final son = (await sohbet.hepsi()).reversed.where((m) => m.rol == 'ogrenci' && !gizli.gizliMi('koc_sohbet', m.id)).firstOrNull;
    if (son == null) {
      state = state.copyWith(hata: () => 'İkinci görüş için önce bir soru yaz.');
      return;
    }
    state = state.copyWith(gonderiyor: true, akan: '', hata: () => null);
    try {
      const claudeMu = true;
      if (claudeMu && await _sinirDolu()) {
        await sohbet.ekle(rol: 'ikinci_gorus', metin: bugunlukYeterMetni, kaynak: 'yerel');
        return;
      }
      final araclar = ref.read(kocAraclariProvider(claudeMu && await _uykuIzni()));
      final istek = kocIkinciGorusIstekKur(
        soru: son.metin,
        ozet: await araclar.ozet(),
        hakkimda: await ref.read(kocHakkimdaDeposuProvider).hepsi(),
        gizli: gizli,
      );
      final yanit = await ref.read(ikinciGorusModelProvider).yanitla(istek, onText: (p) => state = state.copyWith(akan: state.akan + p));
      if (claudeMu) await ref.read(kocKullanimDeposuProvider).ekle(yanit.token);
      await araclar.gunlugeYaz('ikinci_gorus', turler: const ['ozet', 'hakkimda'], adet: {'mesaj': 1});
      final govde = yanit.metin.trim();
      if (govde.isNotEmpty) await sohbet.ekle(rol: 'ikinci_gorus', metin: govde, kaynak: yanit.kaynak, model: yanit.model);
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      state = state.copyWith(gonderiyor: false, akan: '');
      ref.read(kocArkaPlanProvider).bitir();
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
    required this.yurutucu,
    required this.araclar,
    KocDevam? devam,
  }) : devam = devam ?? KocDevam();
  final KocIstek istek;
  final String kanal;
  final String islemId;
  final String mesajId;
  final String cevapId;
  final DateTime zaman;
  final Set<String> gizli;
  final KocAracYurutucu yurutucu;
  final KocAraclari araclar;
  final KocDevam devam;

  /// Koptu ve sürdürülebilir.
  bool yarim = false;

  /// Öne dönünce kendiliğinden kaç kez sürdürüldü.
  int otomatik = 0;
}

final kocSohbetDenetleyiciProvider = NotifierProvider<KocSohbetDenetleyici, KocSohbetDurumu>(KocSohbetDenetleyici.new);

/// Koçun bir turda yaptıklarını gösteren mesajın kaynağı (`koc_sohbet.kaynak`).
const kocIslemKaynagi = 'islem';

/// Bir turun değişiklik defteri oturumu; işlem mesajının kimliğinden türer.
String kocIslemOturumu(String islemMesajId) => 'koc:$islemMesajId';
