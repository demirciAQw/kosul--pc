import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/di/core_providers.dart';
import '../core/notifications/reminder_service.dart' show gitOnEki;
import '../features/alarm/alarm_providers.dart';
import '../features/ekran/ekran_providers.dart';
import '../features/saglik/saglik_providers.dart';
import '../features/koc/koc_bildirim_servisi.dart';
import '../features/koc/koc_kontrol_koprusu.dart';
import '../features/koc/koc_kontrol_servisi.dart';
import '../features/koc/kitap_okuma_servisi.dart';
import '../features/koc/koc_providers.dart';
import '../features/koc/presentation/koc_soruyor.dart' show kocSorusuPenceresi;
import '../features/nobet/nobet_providers.dart';
import 'routes.dart';
import '../features/question_bank/question_bank_providers.dart';
import '../features/notes/notes_providers.dart';
import '../features/ocr/ocr_providers.dart';
import '../features/settings/domain/settings.dart';
import '../features/settings/settings_providers.dart';
import '../features/study_session/domain/study_session.dart';
import '../features/study_session/study_session_providers.dart';
import '../features/welcome/welcome_providers.dart';
import '../features/welcome/welcome_screen.dart';
import '../core/startup_trace.dart';
import 'router.dart';
import 'theme.dart';

class KocumApp extends ConsumerStatefulWidget {
  const KocumApp({super.key});

  @override
  ConsumerState<KocumApp> createState() => _KocumAppState();
}

class _KocumAppState extends ConsumerState<KocumApp> {
  /// Uygulama öne gelince ve arka plana geçince koç bildirimleri yeniden planlanır.
  late final AppLifecycleListener _lifecycle;

  Timer? _kocTimer;
  final _kocYukSuzgeci = KocYukSuzgeci();
  StreamSubscription<String>? _kocDokunma;

  @override
  void dispose() {
    _backgroundTimer?.cancel();
    if (_kontrolBagli) KontrolKoprusu.kanal.setMethodCallHandler(null);
    _kocTimer?.cancel();
    _kocDokunma?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(bugunProvider);
        _kocYenidenPlanla();
        unawaited(_cikisPenceresi());
        unawaited(ref.read(kocSohbetDenetleyiciProvider.notifier).oneGeldi());
        unawaited(ref.read(ekranSuresiniOlcProvider)());
        unawaited(ref.read(saglikEsitleProvider)());
        unawaited(ref.read(kitapOkuyucuProvider.notifier).topla());
      },
      // Hâlâ görünürken (onPause): Android servis başlatmaya burada izin verir.
      onInactive: () => ref.read(kocSohbetDenetleyiciProvider.notifier).arkayaGidiyor(),
      onHide: () => _kocYenidenPlanla(hemen: true),
    );
    // Bildirim, veritabanındaki gerçeğin yansımasıdır (tek doğruluk kaynağı).
    // Telefon yeniden başlayıp bildirim kaybolsa bile uygulama açılınca geri gelir.
    ref.listenManual<AsyncValue<StudySession?>>(
      runningSessionProvider,
      (previous, next) {
        if (!next.hasValue) return;
        // Oturum sürerken çalışma alarmı çalmaz.
        if (ref.read(alarmAktifProvider)) unawaited(ref.read(alarmServisiProvider).oturum(next.value?.startedAt));
        final chronometer = ref.read(sessionChronometerProvider);
        final session = next.value;
        if (session == null) {
          chronometer.hide();
        } else if (previous?.value?.id != session.id) {
          chronometer.show(startedAt: session.startedAt, itemCount: session.items.length);
        }
      },
      fireImmediately: true,
    );

    // Hatırlatıcılar: uygulama açılınca ve bekleyen tekrar sayısı değişince
    // yeniden kurulur; bildirim metni güncel sayıyı söyler.
    void refreshReminders() {
      final s = ref.read(settingsProvider).value;
      if (s == null || !(s.reviewReminder || s.studyReminder)) return;
      unawaited(applyReminders(
        ref.read(reminderServiceProvider),
        s,
        due: ref.read(dueCountProvider).value ?? 0,
      ).catchError((_) {}));
    }

    ref.listenManual<AsyncValue<AppSettings>>(settingsProvider, (previous, next) {
      if (previous?.hasValue != true && next.hasValue) refreshReminders();
    }, fireImmediately: true);

    // Ağır arka plan işleri (tüm soruları/notları okuyan OCR eşitleme, Gemini
    // Nano, kamera ısıtma) ilk ekran çizilip açılış sorguları bittikten sonra başlar.
    _backgroundTimer = Timer(backgroundStartDelay, _startBackgroundWork);
    ref.listenManual<AsyncValue<int>>(dueCountProvider, (previous, next) {
      if (next.hasValue) StartupTrace.instance.mark('ana-sayfa-ilk-veri');
      if (next.hasValue && previous?.value != next.value) refreshReminders();
    });
    _kocMesajlariKur();
    // Cevap gelmeden kapandıysa koç kaldığı yerden sürer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(kocSohbetDenetleyiciProvider.notifier).oneGeldi());
    });
  }

  bool _kontrolBagli = false;

  /// Koç mesajları (G4). Yalnız Android'de; uygulama açılınca, öne gelince, arka plana giderken ve
  /// veri/ayar değişince (2 sn erteleme) yeniden planlanır. Kontrol vakti gelince uygulama bellekteyse
  /// iş burada yapılır (kapalıysa başsız motorda: koc_kontrol_girisi.dart).
  void _kocMesajlariKur() {
    if (!ref.read(kocBildirimAktifProvider)) return;
    _kontrolBagli = true;
    KontrolKoprusu.kanal.setMethodCallHandler((c) async {
      if (c.method != 'kontrol' || !mounted) return null;
      final (:ne, :planla) = await ref.read(kocVakitProvider)(onde: WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
      await ref.read(kocVakitSonrasiProvider)(planla: planla);
      return ne;
    });
    ref.listenManual(kocMesajVeriDegisimiProvider, (previous, next) {
      if (previous == null) return;
      _kocYenidenPlanla();
      // Ödev işaretlenince uyarı beklemeden durur.
      unawaited(ref.read(nobetiKurProvider)().catchError((_) {}));
    });
    ref.listenManual(kocBekleyenSoruProvider, (_, next) {
      if (next.value?.olay.cikis ?? false) unawaited(_cikisPenceresi());
    }, fireImmediately: true);
    // Ayar değişimi `kocMesajAyarlariProvider.guncelle` içinde zaten yeniden planlar.
    final servis = ref.read(kocBildirimServisiProvider);
    _kocDokunma = servis.dokunmalar.listen(_kocYuku);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        _kocYuku(await servis.acilisYuku());
      } catch (_) {}
    });
    _kocYenidenPlanla();
    unawaited(ref.read(ekranSuresiniOlcProvider)());
    unawaited(ref.read(saglikEsitleProvider)());
    // Claude'un okuduğu MEB kitap sayfalarının cevabı (yolda istek yoksa ağa çıkmaz).
    unawaited(ref.read(kitapOkuyucuProvider.notifier).topla());
    // Bildirim izni ilk açılışta BİR KEZ istenir: koçun soruları açık gelir ama izin yalnız bir
    // anahtar çevrilince isteniyordu, bu yüzden hiçbiri gelmiyordu.
    ref.listenManual(welcomeSeenProvider, (_, next) {
      if (next.value == true) unawaited(ref.read(bildirimIzniniIsteProvider)());
    }, fireImmediately: true);
  }

  /// Okuldan, DYK'dan ya da etütten çıkınca sorulan soru: uygulama öndeyken penceresi bir kez kendiliğinden
  /// açılır. Öğrenci yazarken, çalışırken ya da başka sayfadayken açılmaz; soru kartta bekler.
  Future<void> _cikisPenceresi() async {
    try {
      if (!mounted || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
      final s = await ref.read(kocSoruServisiProvider).acilacakSoru();
      if (s == null || !mounted || ref.read(runningSessionProvider).value != null) return;
      final c = ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
      final yol = ref.read(routerProvider).routerDelegate.currentConfiguration.uri.path;
      if (c == null || !c.mounted || (yol != AppRoutes.home && yol != AppRoutes.koc) || View.of(c).viewInsets.bottom > 0) return;
      // Üstte başka bir pencere varsa beklenir.
      var bos = true;
      Navigator.of(c, rootNavigator: true).popUntil((r) {
        bos = r is! PopupRoute && r is! MaterialPageRoute;
        return true;
      });
      if (!bos) return;
      await ref.read(kocSoruServisiProvider).acildiYaz(s);
      if (c.mounted) await kocSorusuPenceresi(c, s);
    } catch (_) {}
  }

  void _kocYenidenPlanla({bool hemen = false}) {
    if (!ref.read(kocBildirimAktifProvider)) return;
    _kocTimer?.cancel();
    void yap() => unawaited(ref.read(kocYenidenPlanlaProvider)(sor: !hemen));
    if (hemen) {
      yap();
    } else {
      _kocTimer = Timer(const Duration(seconds: 2), yap);
    }
  }

  /// `koc:<id>` yükü: Koç sohbetini açar. `git:<yol>`: o sayfayı.
  void _kocYuku(String? yuk) {
    if (yuk != null && yuk.startsWith(gitOnEki)) {
      final yol = yuk.substring(gitOnEki.length);
      if (mounted) yol == AppRoutes.home ? ref.read(routerProvider).go(yol) : altSayfaAc(ref.read(routerProvider), yol);
      return;
    }
    final id = _kocYukSuzgeci.yeniKimlik(yuk);
    if (id == null || !mounted) return;
    ref.read(routerProvider).go('${AppRoutes.koc}?bildirim=${Uri.encodeQueryComponent(id)}');
  }

  /// İlk kareden sonra gecikmeli başlar; widget kapandıysa hiçbir şey yapmaz.
  static const backgroundStartDelay = Duration(milliseconds: 1500);
  Timer? _backgroundTimer;

  void _startBackgroundWork() {
    if (!mounted) return;
    StartupTrace.instance.mark('arka-plan-isleri');
    // Alıcı (v9.24): uygulama açılışında kendiliğinden BAŞLAMAZ. Yalnızca kullanıcı "Eşitlemeyi bekle /
    // Eşleştirme kodu göster" ekranında açınca dinler; eşitleme bitince ya da boşta kalınca kapanır.
    // Fotoğraflardaki metin: sorular, notlar ya da kayıtlar değişince eksikler
    // arka plan kuyruğuna alınır (yeni soru eklenince kendiliğinden başlar).
    void syncOcr() {
      final cards = ref.read(allQuestionsProvider).value;
      final notes = ref.read(notesProvider).value;
      final records = ref.read(ocrRecordsProvider).value;
      if (cards == null || notes == null || records == null) return;
      unawaited(ref.read(ocrQueueProvider).sync(ocrJobsFor(cards, notes), records).catchError((_) {}));
    }

    ref.listenManual(allQuestionsProvider, (previous, next) => syncOcr());
    ref.listenManual(notesProvider, (previous, next) => syncOcr());
    ref.listenManual(ocrRecordsProvider, (previous, next) => syncOcr(), fireImmediately: true);
    ref.listenManual<AsyncValue<AppSettings>>(settingsProvider, (previous, next) {
      final settings = next.value;
      if (settings != null) ref.read(ocrQueueProvider).enabled = settings.ocrEnabled;
    }, fireImmediately: true);

    // Hızlı fotoğraf modu: fotoğraf servisi ayarı izler.
    ref.listenManual<AsyncValue<AppSettings>>(settingsProvider, (previous, next) {
      final settings = next.value;
      if (settings == null) return;
      ref.read(photoCaptureProvider).fast = settings.fastPhotos;
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Koçum',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(settingsProvider).value?.themeMode ?? ThemeMode.system,
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => WelcomeGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
