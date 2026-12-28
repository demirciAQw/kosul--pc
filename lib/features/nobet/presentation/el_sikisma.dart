import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../app/routes.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../domain/anlasma.dart';
import '../nobet_providers.dart';
import '../nobet_servisi.dart';

/// Ele basılı tutarak el sıkışma süresi.
const _basiliSure = Duration(milliseconds: 1500);

/// Anlaşma metni ve el sıkışma. Telefon sallandıkça ortadaki eller onunla sallanır ve telefon titrer;
/// yeterince sallanınca [kabul] bir kez çağrılır. Sallanamıyorsa ele basılı tutulur ya da düğmeye basılır.
class ElSikisma extends ConsumerStatefulWidget {
  const ElSikisma({super.key, required this.metin, required this.kabul});
  final String metin;
  final VoidCallback kabul;

  @override
  ConsumerState<ElSikisma> createState() => _ElSikismaState();
}

class _ElSikismaState extends ConsumerState<ElSikisma> with SingleTickerProviderStateMixin {
  late final NobetServisi _servis = ref.read(nobetServisiProvider);
  late final Ticker _saat = createTicker(_adim);

  /// Ellerin yeri (-1 yukarı, 1 aşağı) ve ilerleme: yalnız çizimi yeniler.
  final _yer = ValueNotifier<double>(0);
  final _oran = ValueNotifier<double>(0);
  double _hedef = 0;
  Duration _son = Duration.zero;
  bool _basili = false;
  bool _oldu = false;
  Duration _olduAn = Duration.zero;
  bool _titresimKapali = false;

  @override
  void initState() {
    super.initState();
    _bekle();
    _servis.titresimDurumu().then((d) {
      if (mounted && d == 'kapali') setState(() => _titresimKapali = true);
    });
  }

  Future<void> _bekle() async {
    if (await _servis.sallamaBekle(hareket: _hareket) == true) _kabul(titret: false);
  }

  void _hareket(double g, double oran) {
    if (!mounted || _oldu || _basili) return;
    _oran.value = oran;
    if (g.abs() > 0.15) _hedef = (g / 1.8).clamp(-1.0, 1.0);
    _uyan();
  }

  /// Saat yalnız bir şey kımıldarken çalışır.
  void _uyan() {
    if (_saat.isActive || (_hedef.abs() < 0.02 && !_basili && !_oldu)) return;
    _son = Duration.zero;
    _saat.start();
  }

  void _adim(Duration t) {
    final gecen = t - _son;
    _son = t;
    final ms = t.inMilliseconds;
    if (_oldu) {
      // Anlaşınca iki tam sallama, sonra durur.
      if (_olduAn == Duration.zero) _olduAn = t;
      final x = (t - _olduAn).inMilliseconds / 550;
      if (x >= 1) {
        _yer.value = 0;
        return _saat.stop();
      }
      _yer.value = math.sin(x * 4 * math.pi) * (1 - x);
      return;
    }
    if (_basili) {
      _oran.value = (_oran.value + gecen.inMicroseconds / _basiliSure.inMicroseconds).clamp(0.0, 1.0);
      _yer.value = math.sin(ms / 1000 * 2 * math.pi * 4) * 0.8;
      if (_oran.value >= 1) _kabul();
      return;
    }
    _yer.value += (_hedef - _yer.value) * 0.45;
    _hedef *= 0.86;
    if (_yer.value.abs() < 0.01 && _hedef.abs() < 0.01) {
      _yer.value = 0;
      _saat.stop();
    }
  }

  void _bas(bool v) {
    if (_oldu || _basili == v) return;
    _basili = v;
    if (!v) _oran.value = 0;
    unawaited(_servis.titret(acik: v));
    _uyan();
  }

  void _kabul({bool titret = true}) {
    if (_oldu || !mounted) return;
    _basili = false;
    if (titret) unawaited(_servis.titret(son: true));
    setState(() => _oldu = true);
    _oran.value = 1;
    if (!MediaQuery.disableAnimationsOf(context)) _uyan();
    widget.kabul();
  }

  @override
  void dispose() {
    _saat.dispose();
    _yer.dispose();
    _oran.dispose();
    if (_basili) unawaited(_servis.titret());
    _servis.sallamaBirak();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final renk = theme.colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: 'El sıkışan iki el. Basılı tutarak da anlaşabilirsin.',
        child: Listener(
          onPointerDown: (_) => _bas(true),
          onPointerUp: (_) => _bas(false),
          onPointerCancel: (_) => _bas(false),
          child: RepaintBoundary(
            child: CustomPaint(
              key: const Key('el-sikisma-cizim'),
              size: const Size(240, 170),
              painter: ElSikismaCizimi(yer: _yer, oran: _oran, yol: renk.surfaceContainerHighest, dolu: renk.primary),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(widget.metin, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
      const SizedBox(height: 16),
      Text(_oldu ? 'Anlaştık.' : 'El sıkışmak için telefonu salla.', key: const Key('el-sikisma-durum'), style: theme.textTheme.titleMedium),
      if (!_oldu) ...[
        const SizedBox(height: 4),
        Text(
          _titresimKapali ? 'Telefonunun titreşimi ayarlardan kapalı görünüyor. El sıkışma yine de çalışır.' : 'Sallayamıyorsan ellere basılı tut.',
          key: const Key('el-sikisma-ipucu'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        TextButton(key: const Key('el-sikisma-dokun'), onPressed: _kabul, child: const Text('Dokunarak onayla')),
      ],
    ]);
  }
}

/// Koçum'un el sıkışması: koçun mavi, öğrencinin sarı kolu ortada buluşur; [yer] ile birlikte aşağı yukarı
/// sallanır. Altta ilerleme çizgisi.
class ElSikismaCizimi extends CustomPainter {
  ElSikismaCizimi({required this.yer, required this.oran, required this.yol, required this.dolu}) : super(repaint: Listenable.merge([yer, oran]));
  final ValueListenable<double> yer;
  final ValueListenable<double> oran;
  final Color yol;
  final Color dolu;

  static const _mavi = Color(0xFF1A73E8);
  static const _lacivert = Color(0xFF174EA6);
  static const _sari = Color(0xFFFBBC04);
  static const _koyuSari = Color(0xFFE39600);

  @override
  void paint(Canvas canvas, Size size) {
    final olcek = size.width / 240;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(olcek);
    void kalin(Offset a, Offset b, double en, Color c) => canvas.drawLine(
        a,
        b,
        Paint()
          ..color = c
          ..strokeWidth = en
          ..strokeCap = StrokeCap.round);
    final orta = Offset(120, 76 + yer.value * 24);
    void kol(Offset dirsek, Color kumas, Color ten) {
      Offset p(double t) => Offset.lerp(dirsek, orta, t)!;
      final yon = orta - dirsek;
      final dik = Offset(-yon.dy, yon.dx) / yon.distance * 19;
      kalin(dirsek, p(.52), 44, kumas);
      kalin(p(.7), orta, 32, ten);
      kalin(p(.6) + dik, p(.6) - dik, 10, Colors.white);
    }

    kol(const Offset(14, 132), _lacivert, _mavi);
    kol(const Offset(226, 132), _koyuSari, _sari);
    // Öğrencinin parmakları koçun elini sarar, koçun başparmağı üstte kalır.
    for (var i = 0; i < 4; i++) {
      final y = orta.dy - 12 + i * 9;
      final a = Offset(orta.dx + 12, y), b = Offset(orta.dx - 17 + i * 2.5, y + 2);
      kalin(a + const Offset(0, 1), b + const Offset(0, 1), 9.4, _koyuSari);
      kalin(a, b, 7.6, _sari);
    }
    final a = orta + const Offset(-16, -13), b = orta + const Offset(9, -21);
    kalin(a, b, 12.5, _lacivert);
    kalin(a, b, 10, _mavi);
    // İlerleme.
    kalin(const Offset(70, 164), const Offset(170, 164), 5, yol);
    if (oran.value > 0) kalin(const Offset(70, 164), Offset(70 + 100 * oran.value.clamp(0.0, 1.0), 164), 5, dolu);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ElSikismaCizimi o) => o.yol != yol || o.dolu != dolu;
}

/// Koçun teklif ettiği anlaşma için alttan açılan pencere.
Future<void> elSikismaAc(BuildContext context, WidgetRef ref, Anlasma a) {
  final depo = ref.read(anlasmaDeposuProvider);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: ElSikisma(
          metin: a.metin,
          kabul: () async {
            await depo.elSikis(a.id);
            await Future<void>.delayed(const Duration(milliseconds: 900));
            if (c.mounted) sayfayiKapat(c);
          },
        ),
      ),
    ),
  );
}

/// Koç sekmesinde, sohbetin üstünde: el bekleyen teklif.
class AnlasmaSeridi extends ConsumerWidget {
  const AnlasmaSeridi({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = (ref.watch(anlasmalarProvider).value ?? const <Anlasma>[]).where((a) => a.durum == AnlasmaDurumu.teklif).firstOrNull;
    if (a == null) return const SizedBox.shrink();
    return Card(
      key: const Key('anlasma-seridi'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(children: [
          Expanded(child: Text('Anlaşma: ${a.metin}', maxLines: 4, overflow: TextOverflow.ellipsis)),
          TextButton(key: const Key('anlasma-el'), onPressed: () => elSikismaAc(context, ref, a), child: const Text('El sıkış')),
          IconButton(tooltip: 'Kabul etme', onPressed: () => ref.read(anlasmaDeposuProvider).reddet(a.id), icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
      ),
    );
  }
}

/// İlk anlaşma sayfası: hoş geldin ekranının sonu ve eski yedekten sonra tek başına.
class IlkAnlasmaSayfasi extends ConsumerWidget {
  const IlkAnlasmaSayfasi({super.key, this.sonra});

  /// Cevaptan sonra.
  final VoidCallback? sonra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    Future<void> cevap(bool kabul) async {
      final anlasma = ref.read(ilkAnlasmaProvider.notifier);
      // Nöbetin izinlerini yalnız öğrenci verebilir: eksikse o sayfa açılır.
      final izinler = kabul && ref.read(nobetAktifProvider) ? (servis: ref.read(nobetServisiProvider), router: ref.read(routerProvider)) : null;
      if (kabul) await Future<void>.delayed(const Duration(milliseconds: 900));
      await anlasma.cevapla(kabul);
      sonra?.call();
      if (izinler == null) return;
      final d = await izinler.servis.durum();
      if (!d.kullanim || !d.ustte) unawaited(izinler.router.push(AppRoutes.nobet));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 16),
      child: Column(children: [
        Text('Koçunla anlaş', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        ElSikisma(metin: ilkAnlasmaMetni, kabul: () => cevap(true)),
        TextButton(key: const Key('anlasma-hayir'), onPressed: () => cevap(false), child: const Text('Şimdi değil')),
        Text('Ayarlar > Odak modu ve telefon nöbeti bölümünden değiştirirsin.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}
