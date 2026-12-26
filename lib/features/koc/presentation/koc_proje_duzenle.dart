import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/koc_proje.dart';
import '../koc_providers.dart';
import 'koc_sohbet_listesi.dart' show kocProjeRengi, kocProjeRenkleri;

/// Proje oluşturma ve düzenleme sayfası. Kaydedilirse projenin kimliği döner.
Future<String?> kocProjeDuzenle(BuildContext context, WidgetRef ref, {KocProje? proje}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProjeFormu(proje),
    );

class _ProjeFormu extends ConsumerStatefulWidget {
  const _ProjeFormu(this.proje);
  final KocProje? proje;
  @override
  ConsumerState<_ProjeFormu> createState() => _ProjeFormuState();
}

class _ProjeFormuState extends ConsumerState<_ProjeFormu> {
  late final _ad = TextEditingController(text: widget.proje?.ad ?? '');
  late final _yonerge = TextEditingController(text: widget.proje?.yonerge ?? '');
  late int _renk = widget.proje?.renk ?? 0;
  bool _kaydediyor = false;

  @override
  void dispose() {
    _ad.dispose();
    _yonerge.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    if (_kaydediyor || _ad.text.trim().isEmpty) return;
    setState(() => _kaydediyor = true);
    final depo = ref.read(kocProjeDeposuProvider);
    final p = widget.proje;
    final String id;
    if (p == null) {
      id = await depo.ekle(ad: _ad.text, yonerge: _yonerge.text, renk: _renk);
    } else {
      id = p.id;
      await depo.guncelle(id, ad: _ad.text, yonerge: _yonerge.text, renk: _renk);
    }
    if (mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.proje == null ? 'Yeni proje' : 'Projeyi düzenle', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              key: const Key('koc-proje-ad'),
              controller: _ad,
              autofocus: widget.proje == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Ad', hintText: 'Örneğin AYT Fizik tekrarı'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('koc-proje-yonerge'),
              controller: _yonerge,
              minLines: 3,
              maxLines: 8,
              maxLength: projeYonergeSiniri,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Koç bu projede nasıl davransın?',
                hintText: 'Örneğin önce ipucu ver, çözümü ben isteyince yaz.',
                alignLabelWithHint: true,
              ),
            ),
            Wrap(spacing: 8, children: [
              for (var i = 0; i < kocProjeRenkleri.length; i++)
                IconButton(
                  key: Key('koc-proje-renk-$i'),
                  tooltip: 'Renk ${i + 1}',
                  onPressed: () => setState(() => _renk = i),
                  icon: Icon(_renk == i ? Icons.check_circle_rounded : Icons.circle, color: kocProjeRengi(i, theme.brightness), size: 30),
                ),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ListenableBuilder(
                listenable: _ad,
                builder: (_, _) => FilledButton(
                  key: const Key('koc-proje-kaydet'),
                  onPressed: _kaydediyor || _ad.text.trim().isEmpty ? null : _kaydet,
                  child: Text(widget.proje == null ? 'Oluştur' : 'Kaydet'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
