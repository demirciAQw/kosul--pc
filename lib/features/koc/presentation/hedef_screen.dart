import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/koc_hedef.dart';
import '../koc_providers.dart';

/// Hedef ve hedef netler. Koç bunları okur; gerçekçi bir ara hedef önerebilir ama yazmaz.
class HedefScreen extends ConsumerStatefulWidget {
  const HedefScreen({super.key});

  @override
  ConsumerState<HedefScreen> createState() => _HedefScreenState();
}

class _HedefScreenState extends ConsumerState<HedefScreen> {
  final _hedef = TextEditingController();
  final _tyt = TextEditingController();
  final _ayt = TextEditingController();
  final _yakin = TextEditingController();
  final _yakinTyt = TextEditingController();
  final _yakinAyt = TextEditingController();
  bool _yuklendi = false;

  @override
  void dispose() {
    for (final c in [_hedef, _tyt, _ayt, _yakin, _yakinTyt, _yakinAyt]) {
      c.dispose();
    }
    super.dispose();
  }

  String _n(double? x) => x == null ? '' : (x == x.roundToDouble() ? '${x.toInt()}' : '$x');
  double? _oku(TextEditingController c) {
    final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
    return v == null || v < 0 || v > 120 ? null : v;
  }

  void _doldur(KocHedef h) {
    if (_yuklendi) return;
    _yuklendi = true;
    _hedef.text = h.hedef;
    _tyt.text = _n(h.tytNet);
    _ayt.text = _n(h.aytNet);
    _yakin.text = h.yakinHedef;
    _yakinTyt.text = _n(h.yakinTytNet);
    _yakinAyt.text = _n(h.yakinAytNet);
  }

  Future<void> _kaydet() async {
    await ref.read(kocHedefDeposuProvider).yaz(KocHedef(
          hedef: _hedef.text.trim(),
          tytNet: _oku(_tyt),
          aytNet: _oku(_ayt),
          yakinHedef: _yakin.text.trim(),
          yakinTytNet: _oku(_yakinTyt),
          yakinAytNet: _oku(_yakinAyt),
        ));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hedef kaydedildi.')));
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(kocHedefProvider);
    if (async.hasValue) _doldur(async.value!);
    final theme = Theme.of(context);
    Widget net(TextEditingController c, String etiket) => Expanded(
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: etiket),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Hedef'), actions: [TextButton(onPressed: _kaydet, child: const Text('Kaydet'))]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Asıl hedef', style: theme.textTheme.titleMedium),
        TextField(controller: _hedef, decoration: const InputDecoration(labelText: 'Üniversite ve bölüm', hintText: 'Örn. İTÜ Elektrik Mühendisliği')),
        Row(children: [net(_tyt, 'Hedef TYT neti'), const SizedBox(width: 12), net(_ayt, 'Hedef AYT neti')]),
        const SizedBox(height: 24),
        Text('Yakın hedef', style: theme.textTheme.titleMedium),
        Text('Asıl hedefe uzaksan önce buna bak: bir sonraki deneme ya da bu ayın sonu için.', style: theme.textTheme.bodySmall),
        TextField(controller: _yakin, decoration: const InputDecoration(labelText: 'Ne zamana kadar?', hintText: 'Örn. Şubat denemeleri')),
        Row(children: [net(_yakinTyt, 'TYT neti'), const SizedBox(width: 12), net(_yakinAyt, 'AYT neti')]),
        const SizedBox(height: 24),
        FilledButton(onPressed: _kaydet, child: const Text('Kaydet')),
      ]),
    );
  }
}
