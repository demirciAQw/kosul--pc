import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/platform.dart';
import '../domain/koc_markdown.dart';
import '../koc_arka_plan.dart' show baglantiAc;

/// Koç cevabını biçimiyle çizer. Aynı metin yeniden ayrıştırılmaz.
class KocMarkdown extends StatefulWidget {
  const KocMarkdown(this.metin, {super.key, this.akan = false});
  final String metin;

  /// Yazı hâlâ geliyor: sonuna imleç konur.
  final bool akan;

  @override
  State<KocMarkdown> createState() => _KocMarkdownState();
}

class _KocMarkdownState extends State<KocMarkdown> {
  late List<MdBlok> _bloklar = mdCoz(widget.metin);
  final _dokunmalar = <String, TapGestureRecognizer>{};

  @override
  void didUpdateWidget(KocMarkdown old) {
    super.didUpdateWidget(old);
    if (old.metin != widget.metin) _bloklar = mdCoz(widget.metin);
  }

  @override
  void dispose() {
    for (final d in _dokunmalar.values) {
      d.dispose();
    }
    super.dispose();
  }

  /// Bağlantı kendiliğinden AÇILMAZ: adres gösterilir, öğrenci açar ya da kopyalar.
  void _baglanti(String adres) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Bağlantı'),
          content: SelectableText(adres),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Kapat')),
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: adres));
                Navigator.pop(c);
              },
              child: const Text('Kopyala'),
            ),
            if (isAndroid)
              FilledButton(
                onPressed: () {
                  Navigator.pop(c);
                  baglantiAc(adres);
                },
                child: const Text('Aç'),
              ),
          ],
        ),
      );

  /// Yazılmakta olan metnin ucu. Yazı değil şekildir: her telefonun yazı tipinde bulunmayabilir.
  static WidgetSpan _imlec(ColorScheme cs) => WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Container(margin: const EdgeInsets.only(left: 4), width: 10, height: 10, decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle)),
      );

  TextSpan _span(List<MdParca> l, TextStyle stil, {bool imlec = false}) {
    final cs = Theme.of(context).colorScheme;
    return TextSpan(style: stil, children: [
      for (final p in l)
        TextSpan(
          text: p.metin,
          recognizer: p.baglanti == null ? null : _dokunmalar.putIfAbsent(p.baglanti!, () => TapGestureRecognizer()..onTap = () => _baglanti(p.baglanti!)),
          style: TextStyle(
            fontWeight: p.kalin ? FontWeight.w700 : null,
            fontStyle: p.italik ? FontStyle.italic : null,
            fontFamily: p.kod ? 'monospace' : null,
            backgroundColor: p.kod ? cs.surfaceContainerHighest : null,
            color: p.baglanti == null ? null : cs.primary,
            decoration: p.cizili ? TextDecoration.lineThrough : (p.baglanti == null ? null : TextDecoration.underline),
          ),
        ),
      if (imlec) _imlec(cs),
    ]);
  }

  Widget _blok(MdBlok b, {required bool sonuncu}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final govde = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(height: 1.45);
    final imlec = widget.akan && sonuncu;
    switch (b) {
      case MdParagraf(:final parcalar):
        return Text.rich(_span(parcalar, govde, imlec: imlec));
      case MdBaslik(:final seviye, :final parcalar):
        final t = seviye <= 1 ? theme.textTheme.titleLarge : seviye == 2 ? theme.textTheme.titleMedium?.copyWith(fontSize: 18) : theme.textTheme.titleMedium;
        return Text.rich(_span(parcalar, (t ?? govde).copyWith(fontWeight: FontWeight.w700), imlec: imlec));
      case MdMadde(:final girinti, :final isaret, :final parcalar):
        return Padding(
          padding: EdgeInsets.only(left: 4 + girinti * 16.0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ConstrainedBox(constraints: const BoxConstraints(minWidth: 20), child: Text(isaret, style: govde.copyWith(color: cs.onSurfaceVariant))),
            const SizedBox(width: 4),
            Expanded(child: Text.rich(_span(parcalar, govde, imlec: imlec))),
          ]),
        );
      case MdAlinti(:final parcalar):
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: cs.outlineVariant, width: 3))),
          child: Text.rich(_span(parcalar, govde.copyWith(color: cs.onSurfaceVariant), imlec: imlec)),
        );
      case MdCizgi():
        return const Divider(height: 8);
      case MdKod(:final metin, :final dil):
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(12), border: Border.all(color: cs.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(children: [
                Expanded(child: Text(dil.isEmpty ? 'kod' : dil, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant))),
                IconButton(
                  tooltip: 'Kodu kopyala',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => Clipboard.setData(ClipboardData(text: metin)),
                ),
              ]),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text.rich(TextSpan(text: metin, children: [if (imlec) _imlec(cs)]), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace', height: 1.4)),
            ),
          ]),
        );
      case MdTablo(:final basliklar, :final satirlar):
        final s = theme.textTheme.bodyMedium ?? const TextStyle();
        Widget hucre(List<MdParca> p, TextStyle st) =>
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text.rich(_span(p, st))));
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: cs.outlineVariant, borderRadius: BorderRadius.circular(8)),
            children: [
              TableRow(
                decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
                children: [for (final h in basliklar) hucre(h, s.copyWith(fontWeight: FontWeight.w700))],
              ),
              for (final r in satirlar) TableRow(children: [for (final h in r) hucre(h, s)]),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bloklar.isEmpty) return Text.rich(TextSpan(children: [if (widget.akan) _imlec(Theme.of(context).colorScheme)]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      for (final (i, b) in _bloklar.indexed) ...[
        if (i > 0) SizedBox(height: b is MdMadde && _bloklar[i - 1] is MdMadde ? 4 : (b is MdBaslik ? 14 : 10)),
        _blok(b, sonuncu: i == _bloklar.length - 1),
      ],
    ]);
  }
}
