import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/di/core_providers.dart';
import '../claude_api/claude_providers.dart';
import '../claude_api/domain/claude_error.dart';
import '../health/health_providers.dart';
import 'data/claude_coach_model.dart';
import 'data/koc_araclari.dart';
import 'data/koc_bildirim_deposu.dart';
import 'koc_bildirim_servisi.dart';
import 'data/koc_mesaj_girdi_okuyucu.dart';
import 'data/koc_ayar_deposu.dart';
import 'data/koc_gizli_deposu.dart';
import 'data/koc_hakkimda_deposu.dart';
import 'data/koc_kullanim_deposu.dart';
import 'data/koc_sohbet_deposu.dart';
import 'data/ollama_coach_model.dart';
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

final kocSohbetProvider = StreamProvider<List<KocMesaj>>((ref) => ref.watch(kocSohbetDeposuProvider).izle());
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
  );
});

/// Koç mesajlarını yeniden planlar (Android + hata yutulur: planlama uygulamayı bozmaz).
final kocYenidenPlanlaProvider = Provider<Future<void> Function()>((ref) => () async {
      if (!ref.read(kocBildirimAktifProvider)) return;
      try {
        await ref.read(kocBildirimServisiProvider).yenidenPlanla();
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
        '(SELECT COUNT(*) FROM koc_sohbet) AS koc_mesaj_degisim',
        readsFrom: {db.anlikNotes, db.studySessions, db.planTasks, db.studyPlans, db.kocSohbet},
      )
      .watchSingle()
      .map((r) => r.read<String>('koc_mesaj_degisim'));
});

ClaudeCoachModel _claude(Ref ref, KocModelSecimi m) => ClaudeCoachModel(
      client: ref.watch(claudeClientProvider),
      anahtar: ref.watch(claudeAnahtarOkuyucuProvider),
      model: m,
    );

/// Ana sohbet modeli (ayardaki Claude kademesi).
final coachModelProvider = Provider<CoachModel>((ref) {
  final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
  return _claude(ref, a.model);
});

/// İkinci görüş modeli: farklı Claude kademesi ya da yerel ağdaki Ollama.
final ikinciGorusModelProvider = Provider<CoachModel>((ref) {
  final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
  if (a.ikinciGorus == IkinciGorusKaynagi.ollama) return OllamaCoachModel(adres: a.ollamaAdres, model: a.ollamaModel);
  return _claude(ref, ikinciGorusKademesi(a.model));
});

class KocSohbetDurumu {
  const KocSohbetDurumu({this.gonderiyor = false, this.akan = '', this.hata, this.oneriler = const []});
  final bool gonderiyor;

  /// Akıtılan yanıtın şimdiye kadarki metni (bitince boşalır, mesaj depoya yazılır).
  final String akan;
  final String? hata;

  /// Koçun önerdiği "Hakkımda" satırları: Ahmet onaylayana kadar YAZILMAZ.
  final List<HakkimdaOneri> oneriler;

  KocSohbetDurumu copyWith({bool? gonderiyor, String? akan, String? Function()? hata, List<HakkimdaOneri>? oneriler}) => KocSohbetDurumu(
        gonderiyor: gonderiyor ?? this.gonderiyor,
        akan: akan ?? this.akan,
        hata: hata != null ? hata() : this.hata,
        oneriler: oneriler ?? this.oneriler,
      );
}

String _hataMetni(Object e) => switch (e) {
      ClaudeApiException x => x.message,
      OllamaHatasi x => x.mesaj,
      _ => 'Beklenmeyen bir hata oldu.',
    };

class KocSohbetDenetleyici extends Notifier<KocSohbetDurumu> {
  @override
  KocSohbetDurumu build() => const KocSohbetDurumu();

  Future<bool> _uykuIzni() => ref.read(healthRepositoryProvider).includeInReport();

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

  /// Ahmet bir mesaj yazdı. [ekBaglam] (G4: geç saat) sistemin değişen bloğuna girer.
  Future<void> gonder(String metin, {String? ekBaglam}) async {
    final t = metin.trim();
    if (t.isEmpty || state.gonderiyor) return;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    // Çift gönderim: bayrak İLK await'ten önce kurulur.
    state = state.copyWith(gonderiyor: true, akan: '', hata: () => null);
    try {
      await sohbet.ekle(rol: 'ahmet', metin: t);
      // Koç mesajına cevap: bugünkü cevapsız bildirimler `cevaplandi` olur (yerel, istek yok).
      await kocCevapIsle(ref.read(kocBildirimDeposuProvider), ref.read(clockProvider)());
      // Sınır dolduysa istek HİÇ gitmez: yerel mesaj.
      if (await _sinirDolu()) {
        await sohbet.ekle(rol: 'koc', metin: bugunlukYeterMetni, kaynak: 'yerel');
        return;
      }
      final uykuIzni = await _uykuIzni();
      final araclar = ref.read(kocAraclariProvider(uykuIzni));
      final ozet = await araclar.ozet();
      // Sağlıktan türeyen koç bildirimleri (uyku_kisa) ayar kapalıyken Claude'a GİTMEZ.
      final saglikMesajlari = uykuIzni ? const <String>{} : await ref.read(kocBildirimDeposuProvider).saglikTurevliSohbetKimlikleri(saglikTurevSablonlari);
      final istek = kocIstekKur(
        gecmis: [for (final m in await sohbet.hepsi()) if (!saglikMesajlari.contains(m.id)) m],
        ozet: ozet,
        hakkimda: await ref.read(kocHakkimdaDeposuProvider).hepsi(),
        gizli: await ref.read(kocGizliDeposuProvider).hepsi(),
        ekBaglam: ekBaglam ?? await _gecSaatBaglami(),
      );
      final yanit = await ref.read(coachModelProvider).yanitla(istek, onText: (p) => state = state.copyWith(akan: state.akan + p));
      await ref.read(kocKullanimDeposuProvider).ekle(yanit.token);
      await araclar.gunlugeYaz('sohbet', turler: const ['sohbet', 'hakkimda'], adet: {'mesaj': istek.mesajlar.length});
      final ayiklanan = hakkimdaOnerileriniAyikla(yanit.metin);
      var govde = ayiklanan.metin;
      if (yanit.reddedildi && govde.isEmpty) govde = 'Claude bu isteği yanıtlamadı.';
      if (yanit.kesildi) govde = '$govde\n(yanıt uzunluk sınırında kesildi)';
      if (govde.isNotEmpty) {
        await sohbet.ekle(rol: 'koc', metin: govde, kaynak: yanit.kaynak, model: yanit.model);
      }
      // Öneri yalnız listede bekler; depoya yazmak için oneriKabul gerekir.
      state = state.copyWith(oneriler: [...state.oneriler, ...ayiklanan.oneriler]);
    } catch (e) {
      state = state.copyWith(hata: () => _hataMetni(e));
    } finally {
      state = state.copyWith(gonderiyor: false, akan: '');
    }
  }

  /// Onay: satırı "Hakkımda"ya ekler (kaynak koc).
  Future<void> oneriKabul(HakkimdaOneri o) async {
    await ref.read(kocHakkimdaDeposuProvider).ekle(o.metin, tur: o.tur, kaynak: 'koc');
    state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);
  }

  /// Reddet: hiçbir şey yazılmaz.
  void oneriGec(HakkimdaOneri o) => state = state.copyWith(oneriler: [for (final x in state.oneriler) if (x != o) x]);

  /// "İkinci görüş iste": GEÇMİŞSİZ bağımsız istek (özet + Ahmet'in son sorusu + gizli olmayan Hakkımda).
  /// Sonuç `rol=ikinci_gorus` olarak yazılır; ana sohbet geçmişine istek olarak girmez.
  Future<void> ikinciGorus() async {
    if (state.gonderiyor) return;
    final sohbet = ref.read(kocSohbetDeposuProvider);
    final gizli = await ref.read(kocGizliDeposuProvider).hepsi();
    final son = (await sohbet.hepsi()).reversed.where((m) => m.rol == 'ahmet' && !gizli.gizliMi('koc_sohbet', m.id)).firstOrNull;
    if (son == null) {
      state = state.copyWith(hata: () => 'İkinci görüş için önce bir soru yaz.');
      return;
    }
    state = state.copyWith(gonderiyor: true, akan: '', hata: () => null);
    try {
      final ayar = ref.read(kocAyarlarProvider).value ?? await ref.read(kocAyarDeposuProvider).oku();
      final claudeMu = ayar.ikinciGorus == IkinciGorusKaynagi.claude;
      if (claudeMu && await _sinirDolu()) {
        await sohbet.ekle(rol: 'ikinci_gorus', metin: bugunlukYeterMetni, kaynak: 'yerel');
        return;
      }
      // Ayar yalnız Claude'a giden veriyi kapsar: Ollama'ya uyku verisi HİÇ gitmez.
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
    }
  }
}

final kocSohbetDenetleyiciProvider = NotifierProvider<KocSohbetDenetleyici, KocSohbetDurumu>(KocSohbetDenetleyici.new);
