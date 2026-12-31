import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../domain/koc_istek.dart';
import '../domain/koc_sorular.dart';
import '../koc_providers.dart';
import 'koc_form.dart';

/// Koçun sorusu ve cevap kutusu: Bugün'de kart, işaretlenen işte alttan açılan pencere. Cevap ana
/// sohbete senin mesajın olarak gider; koç oradan okur ve değerlendirir. Günlük sorularda "Cevapla"
/// formu açar ([KocFormu]). "Şimdi değil" konuyu kapatır.
class KocSoruyor extends ConsumerStatefulWidget {
  const KocSoruyor({super.key, required this.soru, this.kapat});
  final KocSoru soru;

  /// Alttan pencerede: pencereyi kapatır.
  final VoidCallback? kapat;

  @override
  ConsumerState<KocSoruyor> createState() => _KocSoruyorState();
}

class _KocSoruyorState extends ConsumerState<KocSoruyor> {
  final _yazi = TextEditingController();

  @override
  void dispose() {
    _yazi.dispose();
    super.dispose();
  }

  void _gonder(String metin) {
    final t = metin.trim();
    if (t.isEmpty || ref.read(kocSohbetDenetleyiciProvider).gonderiyor) return;
    final router = GoRouter.of(context);
    ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t, kanal: anaKanal);
    widget.kapat?.call();
    router.go(AppRoutes.koc);
  }

  /// Yanlış sorusuna cevap: soru kapanır, istenen sayfa açılır.
  Future<void> _yanlis(void Function(GoRouter router)? sonra) async {
    final router = sonra == null ? null : GoRouter.of(context);
    await ref.read(kocSoruServisiProvider).cevapla(widget.soru.id);
    widget.kapat?.call();
    if (router != null) sonra!(router);
  }

  Future<void> _kanitCek() async {
    final servis = ref.read(kocSoruServisiProvider);
    final id = widget.soru.id;
    final kapat = widget.kapat;
    final mesajci = ScaffoldMessenger.maybeOf(context);
    try {
      final yol = await ref.read(kanitCekProvider)();
      if (yol == null) return;
      await servis.cevapla(id, sonuc: 'foto:$yol');
      kapat?.call();
      await servis.guncelle();
    } catch (_) {
      mesajci?.showSnackBar(const SnackBar(content: Text('Fotoğraf kaydedilemedi, bir daha dene.')));
    }
  }

  Future<void> _kanitYaz(String sonuc) async {
    final servis = ref.read(kocSoruServisiProvider);
    await servis.cevapla(widget.soru.id, sonuc: sonuc);
    widget.kapat?.call();
    await servis.guncelle();
  }

  Future<void> _gec() async {
    await ref.read(kocSoruServisiProvider).gec(widget.soru.id);
    widget.kapat?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = widget.soru.olay.form;
    final hizli = form ? const <String>[] : hizliCevaplar(widget.soru);
    final gonderiyor = ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.gonderiyor));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Koç soruyor', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary))),
        if (!(widget.soru.olay.kilitler && (ref.watch(kocAyarlarProvider).value?.kilit ?? true)))
          TextButton(key: const Key('koc-soru-gec'), onPressed: _gec, child: const Text('Şimdi değil')),
      ]),
      Text(widget.soru.metin, key: const Key('koc-soru-metni'), style: theme.textTheme.bodyLarge),
      if (hizli.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, children: [for (final h in hizli) ActionChip(label: Text(h), onPressed: gonderiyor ? null : () => _gonder(h))]),
        ),
      const SizedBox(height: 8),
      if (widget.soru.olay == SoruOlayi.yanlis)
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.icon(
            key: const Key('yanlis-foto'),
            onPressed: () => _yanlis((r) => r.push(AppRoutes.newQuestion)),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Fotoğraf çek'),
          ),
          OutlinedButton(
            key: const Key('yanlis-koc'),
            onPressed: () {
              ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
              _yanlis((r) => r.go(AppRoutes.koc));
            },
            child: const Text('Koça sor'),
          ),
          TextButton(key: const Key('yanlis-yok'), onPressed: () => _yanlis(null), child: const Text('Çıkmadı')),
        ])
      else if (widget.soru.olay == SoruOlayi.kanit)
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.icon(key: const Key('kanit-foto'), onPressed: _kanitCek, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Fotoğraf çek')),
          TextButton(key: const Key('kanit-yok'), onPressed: () => _kanitYaz('yok'), child: const Text('Kanıtım yok')),
        ])
      else if (form)
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            key: const Key('koc-soru-form'),
            onPressed: () {
              final kok = Navigator.of(context, rootNavigator: true).context;
              widget.kapat?.call();
              kocFormuAc(kok, widget.soru);
            },
            child: const Text('Cevapla'),
          ),
        )
      else
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('koc-soru-cevap'),
            controller: _yazi,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            onSubmitted: _gonder,
            decoration: const InputDecoration(hintText: 'Kısaca anlat', isDense: true, border: OutlineInputBorder()),
          ),
        ),
        IconButton(tooltip: 'Fotoğrafla cevapla', onPressed: () {
          widget.kapat?.call();
          ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
          GoRouter.of(context).go(AppRoutes.koc);
        }, icon: const Icon(Icons.add_a_photo_outlined)),
        IconButton.filled(tooltip: 'Cevabı gönder', onPressed: gonderiyor ? null : () => _gonder(_yazi.text), icon: const Icon(Icons.send_rounded)),
      ]),
    ]);
  }
}

/// Bugün'deki kart: cevap bekleyen soru varsa.
class KocSoruyorKarti extends ConsumerWidget {
  const KocSoruyorKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(kocBekleyenSoruProvider).value;
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(key: const Key('koc-soruyor'), child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 12), child: KocSoruyor(key: ValueKey(s.id), soru: s))),
    );
  }
}

/// Koç sekmesinde sohbetin üstünde: formla cevaplanan soru sohbete düşmediği için burada durur.
class KocSoruSeridi extends ConsumerWidget {
  const KocSoruSeridi({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(kocBekleyenSoruProvider).value;
    if (s == null || !s.olay.kilitler) return const SizedBox.shrink();
    return Card(
      key: const Key('koc-soru-seridi'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(children: [
          Expanded(child: Text(s.metin, maxLines: 3, overflow: TextOverflow.ellipsis)),
          TextButton(key: const Key('koc-serit-cevapla'), onPressed: () => kocSorusuPenceresi(context, s), child: const Text('Cevapla')),
          IconButton(tooltip: 'Şimdi değil', onPressed: () => ref.read(kocSoruServisiProvider).gec(s.id), icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
      ),
    );
  }
}

/// Soruyu hemen alttan açar ([sor] null dönerse, yani daha önce sorulduysa, açılmaz).
Future<void> kocSoruyuAc(BuildContext context, KocSoru soru) async {
  final s = await ProviderScope.containerOf(context, listen: false).read(kocSoruServisiProvider).sor(soru);
  if (s == null || !context.mounted) return;
  await _soruPenceresi(context, s);
}

Future<void> _soruPenceresi(BuildContext context, KocSoru s) => kocPenceresi(
      context,
      s,
      (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 12, 16 + altBosluk(c)),
        child: KocSoruyor(soru: s, kapat: () => sayfayiKapat(c)),
      ),
    );

/// Sorulmuş bir sorunun penceresi: formu varsa formu, yoksa kartı.
Future<void> kocSorusuPenceresi(BuildContext context, KocSoru s) => s.olay.form ? kocFormuAc(context, s) : _soruPenceresi(context, s);
